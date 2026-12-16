package app.wordflow;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.SecureRandom;
import java.time.Duration;
import java.util.Base64;
import java.util.HexFormat;
import java.util.Locale;
import java.util.Optional;
import java.util.UUID;
import java.util.HashMap;
import java.util.Map;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

@Service
class Accounts {
    private final JdbcTemplate db;
    private final PasswordEncoder encoder;
    private final boolean registration;
    private final long tokenLifetime;
    private final SecureRandom random = new SecureRandom();
    private final String dummyHash;
    private final Map<String, Integer> attempts = new HashMap<>();
    private long minute;

    Accounts(JdbcTemplate db, PasswordEncoder encoder,
             @Value("${wordflow.registration}") boolean registration,
             @Value("${wordflow.token-days}") int days) {
        this.db = db;
        this.encoder = encoder;
        this.registration = registration;
        tokenLifetime = Duration.ofDays(Math.clamp(days, 1, 365)).toMillis();
        dummyHash = encoder.encode(UUID.randomUUID().toString());
    }

    static String digest(String raw) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(raw.getBytes(StandardCharsets.UTF_8)));
        } catch (NoSuchAlgorithmException impossible) {
            throw new IllegalStateException(impossible);
        }
    }

    Optional<String> owner(String hash) {
        return db.queryForList("SELECT user_id FROM wf_token WHERE digest=? AND expires_ms>?",
            String.class, hash, System.currentTimeMillis()).stream().findFirst();
    }

    void logout(String id, String digest) {
        db.update("DELETE FROM wf_token WHERE user_id=? AND digest=?", id, digest);
    }

    private synchronized void limit(String ip) {
        long current = System.currentTimeMillis() / 60_000;
        if (minute != current) { attempts.clear(); minute = current; }
        if (attempts.size() > 4096 || attempts.merge(ip, 1, Integer::sum) > 25)
            throw new ResponseStatusException(HttpStatus.TOO_MANY_REQUESTS);
    }

    record Credentials(String username, String password) {}
    record Session(String userId, String username, String token, long expires) {}
    private record User(String id, String hash) {}

    @Transactional
    public Session issue(Credentials input, boolean register, String ip) {
        limit(ip);
        if (input == null || input.username() == null || input.password() == null)
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        String name = input.username().trim().toLowerCase(Locale.ROOT);
        String pass = input.password();
        if (!name.matches("[a-z0-9_-]{3,32}") || pass.length() < 10 || pass.isBlank() ||
                pass.getBytes(StandardCharsets.UTF_8).length > 72)
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "请检查用户名和密码长度（密码最多 72 字节）");
        long now = System.currentTimeMillis();
        String uid;
        if (register) {
            if (!registration) throw new ResponseStatusException(HttpStatus.FORBIDDEN, "管理员已关闭注册");
            uid = UUID.randomUUID().toString();
            try {
                db.update("INSERT INTO wf_user(id,username,password_hash,created_ms) VALUES(?,?,?,?)",
                    uid, name, encoder.encode(pass), now);
            } catch (DuplicateKeyException ex) {
                throw new ResponseStatusException(HttpStatus.CONFLICT, "用户名已使用");
            }
        } else {
            var found = db.query("SELECT id,password_hash FROM wf_user WHERE username=?",
                (r,i) -> new User(r.getString(1),r.getString(2)), name);
            String hash = found.isEmpty() ? dummyHash : found.getFirst().hash();
            if (!encoder.matches(pass, hash) || found.isEmpty())
                throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
            uid = found.getFirst().id();
        }
        byte[] bytes = new byte[32];
        random.nextBytes(bytes);
        String token = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
        db.update("DELETE FROM wf_token WHERE expires_ms<=?", now);
        db.update("INSERT INTO wf_token(digest,user_id,expires_ms) VALUES(?,?,?)", digest(token), uid, now+tokenLifetime);
        return new Session(uid, name, token, now+tokenLifetime);
    }
}
