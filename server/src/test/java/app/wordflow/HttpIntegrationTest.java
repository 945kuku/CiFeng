package app.wordflow;

import java.net.URI;
import java.net.http.*;
import java.util.*;
import java.util.concurrent.*;
import java.util.stream.IntStream;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.jdbc.core.JdbcTemplate;
import tools.jackson.core.type.TypeReference;
import tools.jackson.databind.ObjectMapper;

import static org.junit.jupiter.api.Assertions.*;

@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT, properties={
    "spring.datasource.url=jdbc:h2:mem:wordflow;MODE=MySQL;DATABASE_TO_LOWER=TRUE;DB_CLOSE_DELAY=-1",
    "spring.datasource.username=sa","spring.datasource.password=test-only","server.address=127.0.0.1"
})
class HttpIntegrationTest {
    @LocalServerPort int port;
    @Autowired ObjectMapper json;
    @Autowired JdbcTemplate db;
    final HttpClient http = HttpClient.newHttpClient();
    final String device = UUID.randomUUID().toString();

    Map<String,Object> send(String path, Object body, String ticket, int expected) throws Exception {
        var request=HttpRequest.newBuilder(URI.create("http://127.0.0.1:"+port+"/api/"+path))
            .header("Content-Type","application/json");
        if(ticket!=null)request.header("Authorization","Bearer "+ticket);
        var result=http.send(request.POST(HttpRequest.BodyPublishers.ofString(json.writeValueAsString(body))).build(),
            HttpResponse.BodyHandlers.ofString());
        assertEquals(expected,result.statusCode(),path+" "+result.statusCode());
        return result.body().isBlank()?Map.of():json.readValue(result.body(),new TypeReference<>(){});
    }
    Map<String,Object> sync(String owner, int cursor,List<?> ops){
        return Map.of("owner",owner,"cursor",cursor,"device",device,"operations",ops,"clientTime",System.currentTimeMillis());
    }
    Map<String,Object> word(String owner,int n){
        long time=System.currentTimeMillis();
        return Map.of("owner",owner,"id",UUID.randomUUID().toString(),"device",device,
            "kind","word","key","example"+n,"at",time,"effective",time,"data",Map.of("word","test"+n));
    }
    Map<String,String> credentials(String username){return Map.of("username",username,"password","offline-only-test");}

    @Test void loginLogoutPasswordAndIsolation() throws Exception {
        send("auth/register", Map.of("username","x","password","1"),null,400);
        var a=send("auth/register",credentials("test-a"),null,200);
        var b=send("auth/register",credentials("test-b"),null,200);
        send("auth/register",credentials("Test-A"),null,409);
        send("auth/login",Map.of("username","test-a","password","wrong-password"),null,401);
        var again=send("auth/login",credentials("test-a"),null,200);
        assertEquals(a.get("userId"),again.get("userId"));
        String id=(String)a.get("userId"), token=(String)a.get("token"), other=(String)b.get("userId");
        assertNotEquals(token,again.get("token"));
        assertTrue(db.queryForObject("select password_hash from wf_user where id=?",String.class,id).startsWith("$2"));
        assertEquals(0,db.queryForObject("select count(*) from wf_token where digest=?",Integer.class,token));
        send("sync",sync(id,0,List.of()),null,401);
        send("sync",sync(other,0,List.of()),token,403);
        send("sync",sync(id,0,List.of(word(id,1),word(other,2))),token,403);
        assertEquals(0,send("sync",sync(id,0,List.of()),token,200).get("cursor"));
        send("sync",sync(id,0,List.of(word(id,1))),token,200);
        assertEquals(List.of(),send("sync",sync(other,0,List.of()),(String)b.get("token"),200).get("changes"));
        send("auth/logout",Map.of(),token,204);
        send("sync",sync(id,0,List.of()),token,401);
        send("sync",sync(id,0,List.of()),(String)again.get("token"),200);
    }

    @Test void duplicatesRollbackPaginationAndClock() throws Exception {
        var user=send("auth/register",credentials("batch"),null,200);
        String id=(String)user.get("userId"), token=(String)user.get("token");
        var ops=IntStream.range(0,80).mapToObj(i->word(id,i)).toList();
        var first=send("sync",sync(id,0,ops),token,200);
        assertEquals(80,first.get("cursor"));
        assertEquals(first.get("ack"),send("sync",sync(id,0,ops),token,200).get("ack"));
        var edited=new HashMap<>(ops.getFirst());edited.put("key","updated");
        send("sync",sync(id,80,List.of(word(id,81),edited)),token,409);
        assertEquals(80,send("sync",sync(id,80,List.of()),token,200).get("cursor"));
        var page=send("sync",sync(id,0,IntStream.range(80,135).mapToObj(i->word(id,i)).toList()),token,200);
        assertEquals(100,page.get("cursor"));assertEquals(true,page.get("more"));
        assertEquals(35,((List<?>)send("sync",sync(id,100,List.of()),token,200).get("changes")).size());
        var bad=new HashMap<>(word(id,136));bad.put("kind","grade");
        send("sync",sync(id,135,List.of(bad)),token,400);
        long future=System.currentTimeMillis()+6*3600000;
        var skewed=new HashMap<>(word(id,140));skewed.put("at",future);skewed.put("effective",future);
        var body=new HashMap<>(sync(id,135,List.of(skewed)));body.put("clientTime",future);
        var ack=(Map<?,?>)((List<?>)send("sync",body,token,200).get("ack")).getFirst();
        assertEquals(future,ack.get("at"));
        assertTrue(Math.abs((Long)ack.get("effective")-System.currentTimeMillis())<10_000L);
    }

    @Test void invalidContentNeverEntersOtherDevices() throws Exception {
        var user=send("auth/register",credentials("validation"),null,200);
        String id=(String)user.get("userId"),token=(String)user.get("token");
        for(var entry:List.of(
            Map.entry("settings",Map.of("value",List.of(1,1))),
            Map.entry("personal",Map.of("first","2025-02-29")),
            Map.entry("personal",Map.of("star","yes")),
            Map.entry("personal",Map.of("tags",List.of(45))),
            Map.entry("word",Map.of("word","ok","owner",id)),
            Map.entry("filter",Map.of("name","bad","query",Map.of("star","no"))),
            Map.entry("filter",Map.of("name","bad","query",Map.of("ids",List.of("?")))),
            Map.entry("grade",Map.of("_deleted",true)),
            Map.entry("time",Map.of("ms",0)),
            Map.entry("article",Map.of("body","ok","title","...","translation","...",
                "created",System.currentTimeMillis(),"targets",List.of(42)))
        )){
            var invalid=new HashMap<>(word(id,1));
            invalid.put("kind",entry.getKey());
            invalid.put("key","days");
            invalid.put("data",entry.getValue());
            send("sync",sync(id,0,List.of(word(id,1),invalid)),token,400);
        }
        assertEquals(0,send("sync",sync(id,0,List.of()),token,200).get("cursor"));
        var valid=new HashMap<>(word(id,1));
        valid.put("kind","filter");
        valid.put("data",Map.of("name","test","query",Map.of("range","近 7 天","rating",2,"due",false)));
        send("sync",sync(id,0,List.of(valid)),token,200);
    }

    @Test void parallelBatchesHaveContiguousCursors() throws Exception {
        var user=send("auth/register",credentials("parallel"),null,200);
        String id=(String)user.get("userId"),token=(String)user.get("token");
        try(var pool=Executors.newFixedThreadPool(4)){
            var calls=IntStream.range(0,12).mapToObj(i->pool.submit(() ->
                send("sync",sync(id,0,List.of(word(id,i))),token,200))).toList();
            for(var call:calls)call.get(30,TimeUnit.SECONDS);
        }
        var page=send("sync",sync(id,0,List.of()),token,200);
        assertEquals(12,page.get("cursor"));assertEquals(12,((List<?>)page.get("changes")).size());
    }
}
