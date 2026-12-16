package app.wordflow;

import java.nio.charset.StandardCharsets;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.*;
import java.util.regex.Pattern;

import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;
import tools.jackson.core.type.TypeReference;
import tools.jackson.databind.ObjectMapper;

@Service
class Journal {
    record Op(String owner, String id, String device, String kind, String key, Long at,
              Long effective, Map<String,Object> data) {}
    record Request(String owner, String device, Long cursor, Long clientTime, List<Op> operations) {}
    record Reply(long cursor, long serverTime, boolean more, List<Op> ack, List<Op> changes) {}

    private final JdbcTemplate db;
    private final ObjectMapper json;
    private static final Set<String> KINDS = Set.of("word","personal","book","member","grade","undo",
        "skip","session","close","manual","settings","article","filter","time");
    private static final Set<String> EVENTS = Set.of("grade","undo","skip","manual","close","time");
    private static final Pattern ID = Pattern.compile("[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}");
    private static final Pattern KEY = Pattern.compile("[A-Za-z0-9_-]{1,100}");
    private static final TypeReference<Map<String,Object>> PAYLOAD = new TypeReference<>() {};
    private static final String COLUMNS = "SELECT owner_id,op_id,device_id,kind,entity_key,source_ms,effective_ms,payload FROM wf_operation ";
    Journal(JdbcTemplate db, ObjectMapper json) { this.db = db; this.json = json; }

    private Op read(ResultSet r,int i) throws SQLException {
        return new Op(r.getString(1),r.getString(2),r.getString(3),r.getString(4),r.getString(5),
            r.getLong(6), r.getLong(7), json.readValue(r.getString(8), PAYLOAD));
    }

    private static void require(boolean ok) {
        if (!ok) throw new ResponseStatusException(HttpStatus.BAD_REQUEST,"同步参数或数据格式不正确");
    }
    private static void owner(String actual, String claimed) {
        if (!actual.equals(claimed)) throw new ResponseStatusException(HttpStatus.FORBIDDEN,"账号不匹配");
    }
    private static boolean id(String value) { return value != null && ID.matcher(value).matches(); }
    private static boolean key(Object value) { return value instanceof String s && KEY.matcher(s).matches(); }
    private static boolean integer(Object value,long min,long max) {
        return (value instanceof Long || value instanceof Integer) && ((Number)value).longValue() >= min &&
            ((Number)value).longValue() <= max;
    }
    private static boolean validTime(Object n) { return integer(n, 946684800000L, 7258118400000L); }
    private static void validateSetting(String name,Object value) {
        switch(name) {
            case "zone" -> require(value instanceof String zone && ZoneId.getAvailableZoneIds().contains(zone));
            case "goal","newMin","testMin","readMin","reviewMin" -> require(integer(value,0,999));
            case "gestures","single","autoSound" -> require(value instanceof Boolean);
            case "algo" -> require("fixed".equals(value) || "fsrs".equals(value));
            case "book" -> require("".equals(value) || key(value));
            case "theme" -> require(value != null && Set.of("dark","light","system").contains(value));
            case "voice" -> require("en-US".equals(value) || "en-GB".equals(value));
            case "rate" -> require(value instanceof Number r && r.doubleValue() >= 0.5 && r.doubleValue() <= 1.5);
            case "retention" -> require(value instanceof Number r && r.doubleValue() >= 0.7 && r.doubleValue() <= 0.97);
            case "steps" -> {
                require(value instanceof List<?>);
                var steps = (List<?>)value;
                require(new HashSet<>(steps).size()==steps.size() && !steps.isEmpty() && "recall".equals(steps.getLast()) && steps.size() <= 5 &&
                    steps.stream().allMatch(t -> t != null && Set.of("sound","meaning","phrase","sample","recall").contains(t)));
            }
            case "days" -> {
                require(value instanceof List<?>);
                var days=(List<?>)value;
                require(days.size()>=2 && days.size()<=40 && integer(days.getFirst(),1,1));
                int last=0;
                for(Object n:days){require(integer(n,last+1,3650));last=((Number)n).intValue();}
            }
            default -> require(false);
        }
    }

    // 限制传入字段类型，避免不兼容的个人标注或筛选条件阻塞其他设备的拉取。
    private static boolean date(Object value) {
        if ("".equals(value)) return true;
        if (!(value instanceof String s) || !s.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}")) return false;
        try { return LocalDate.parse(s).getYear() >= 1000; }
        catch (RuntimeException ex) { return false; }
    }

    private static boolean textList(Object v) {
        return v instanceof List<?> values && values.stream().allMatch(String.class::isInstance);
    }

    private static void personal(Map<String,Object> fields) {
        fields.forEach((key,v) -> require(switch(key) {
            case "tags" -> textList(v);
            case "first","due" -> date(v);
            case "star","hard","vocab","learned" -> v instanceof Boolean;
            default -> v instanceof String;
        }));
    }

    private static void filter(Object query) {
        require(query instanceof Map);
        ((Map<?,?>)query).forEach((k,v) -> require(switch(k.toString()) {
            case "ids" -> v instanceof List<?> ids && ids.stream().allMatch(Journal::key);
            case "start","end" -> date(v);
            case "range","basis","book","chapter","tag","state","sort" -> v instanceof String;
            case "star","due" -> v instanceof Boolean;
            case "rating" -> integer(v,0,4);
            case "count","forgot" -> integer(v,0,Long.MAX_VALUE);
            default -> false;
        }));
    }

    private void validate(String uid, Op op) {
        require(op!=null);
        owner(uid,op.owner());
        require(id(op.id()) && id(op.device()) && key(op.key()) && op.kind()!=null &&
            KINDS.contains(op.kind()) && validTime(op.at()) && validTime(op.effective()));
        var d=op.data();
        require(d!=null && !d.containsKey("owner") && !d.containsKey("userId") &&
            json.writeValueAsString(d).getBytes(StandardCharsets.UTF_8).length <= 262144);
        if(Boolean.TRUE.equals(d.get("_deleted"))){
            require(!EVENTS.contains(op.kind()) && !op.kind().equals("session") && d.size()==1);
            return;
        }
        switch(op.kind()){
            case "settings" -> validateSetting(op.key(),d.get("value"));
            case "word" -> require(d.get("word") instanceof String word && !word.isBlank() && word.length()<=180 &&
                d.values().stream().allMatch(String.class::isInstance));
            case "personal" -> personal(d);
            case "book" -> require(d.get("name") instanceof String name && !name.isBlank());
            case "member" -> require(key(d.get("book")) && key(d.get("word")) && d.get("chapter") instanceof String);
            case "session" -> require(d.get("ids") instanceof List<?> ids && !ids.isEmpty() && ids.size()<=3000 &&
                ids.stream().allMatch(Journal::key) && new HashSet<>(ids).size()==ids.size() &&
                d.get("practice") instanceof Boolean && d.get("title") instanceof String &&
                d.get("mode") instanceof String && integer(d.get("minutes"),0,100000));
            case "grade" -> {
                require(integer(d.get("rating"),1,4) && key(d.get("session")) && d.get("practice") instanceof Boolean &&
                    validTime(d.get("shown")) && validTime(d.get("revealed")) && integer(d.get("recall"),0,86400000) &&
                    ("fixed-1".equals(d.get("engine")) || "fsrs-2.0.1".equals(d.get("engine"))));
                for(String k:List.of("days","zone","retention"))validateSetting(k,d.get(k));
            }
            case "skip" -> require(key(d.get("session")));
            case "undo" -> require(id(op.key()) && key(d.get("session")));
            case "manual" -> require(d.get("action") instanceof String action &&
                Set.of("pause","resume","master","due").contains(action) &&
                (!action.equals("due")||integer(d.get("due"),0,7258118400000L)));
            case "time" -> require(integer(d.get("ms"),1,86400000));
            case "article" -> require(d.get("title") instanceof String && d.get("body") instanceof String &&
                d.get("translation") instanceof String && textList(d.get("targets")) && validTime(d.get("created")));
            case "filter" -> {
                require(d.get("name") instanceof String);
                filter(d.get("query"));
            }
            default -> { }
        }
    }

    // 整个批次锁定账号行。只用自增主键做游标时，较晚提交的小编号会被漏拉。
    @Transactional
    public Reply exchange(String uid,Request request){
        require(request!=null);
        owner(uid,request.owner());
        require(id(request.device()) && request.cursor()!=null && request.cursor()>=0 &&
            validTime(request.clientTime()) && request.operations()!=null && request.operations().size()<=80);
        for(Op op:request.operations())validate(uid,op);
        long high=db.queryForObject("SELECT high_seq FROM wf_user WHERE id=? FOR UPDATE",Long.class,uid);
        require(request.cursor()<=high);
        long now=System.currentTimeMillis();
        long correction=now-request.clientTime();
        if(Math.abs(correction)<=30000)correction=0;
        List<Op> ack=new ArrayList<>();
        for(Op op:request.operations()){
            var known=db.query(COLUMNS+"WHERE owner_id=? AND op_id=?",this::read,uid,op.id());
            if(!known.isEmpty()){
                var old=known.getFirst();
                if(!old.kind().equals(op.kind())||!old.key().equals(op.key())||!old.at().equals(op.at())||
                        !old.device().equals(op.device())||!old.data().equals(op.data()))
                    throw new ResponseStatusException(HttpStatus.CONFLICT,"已使用的操作编号不得重写内容");
                ack.add(old);
                continue;
            }
            // 保留原始时间和已校准时间。其他设备合并恢复的事件不套用当前设备偏差。
            long adjusted=op.effective()+(op.device().equals(request.device()) && op.at().equals(op.effective())?correction:0);
            long stamp=Math.clamp(adjusted,946684800000L,now+30000);
            db.update("INSERT INTO wf_operation(owner_id,seq_no,op_id,kind,entity_key,device_id,source_ms,effective_ms,payload) VALUES(?,?,?,?,?,?,?,?,?)",
                uid,++high,op.id(),op.kind(),op.key(),op.device(),op.at(),stamp,json.writeValueAsString(op.data()));
            ack.add(new Op(uid,op.id(),op.device(),op.kind(),op.key(),op.at(),stamp,op.data()));
        }
        if(!ack.isEmpty())db.update("UPDATE wf_user SET high_seq=? WHERE id=?",high,uid);
        var rows=db.query(COLUMNS+"WHERE owner_id=? AND seq_no>? ORDER BY seq_no LIMIT 100",this::read,uid,request.cursor());
        long cursor=request.cursor()+rows.size();
        return new Reply(cursor,now,cursor<high,ack,rows);
    }
}
