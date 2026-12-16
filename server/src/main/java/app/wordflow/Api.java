package app.wordflow;

import java.util.Map;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@RequestMapping("/api")
class Api {
    private final Accounts accounts;
    private final Journal journal;
    Api(Accounts accounts, Journal journal){this.accounts=accounts;this.journal=journal;}

    @GetMapping("/health")
    Map<String,Object> health(){return Map.of("protocol",1,"serverTime",System.currentTimeMillis());}

    @PostMapping("/auth/register")
    Accounts.Session register(@RequestBody Accounts.Credentials input,HttpServletRequest request){
        return accounts.issue(input,true,request.getRemoteAddr());
    }

    @PostMapping("/auth/login")
    Accounts.Session login(@RequestBody Accounts.Credentials input,HttpServletRequest request){
        return accounts.issue(input,false,request.getRemoteAddr());
    }

    @PostMapping("/auth/logout")
    ResponseEntity<Void> logout(Authentication auth){
        accounts.logout(auth.getName(),auth.getCredentials().toString());
        return ResponseEntity.noContent().build();
    }

    @PostMapping("/sync")
    Journal.Reply sync(Authentication auth,@RequestBody Journal.Request request){
        return journal.exchange(auth.getName(),request);
    }

    @ExceptionHandler(ResponseStatusException.class)
    ResponseEntity<Map<String,String>> explain(ResponseStatusException ex){
        return ResponseEntity.status(ex.getStatusCode()).body(Map.of("message",
            ex.getReason()==null?"请求未通过验证":ex.getReason()));
    }
}
