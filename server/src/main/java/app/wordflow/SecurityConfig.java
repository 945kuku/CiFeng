package app.wordflow;

import java.io.IOException;
import java.util.List;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.web.SecurityFilterChain;
import org.springframework.security.web.authentication.UsernamePasswordAuthenticationFilter;
import org.springframework.web.filter.OncePerRequestFilter;

@Configuration
class SecurityConfig {
    @Bean
    PasswordEncoder encoder() {
        return new BCryptPasswordEncoder(12);
    }

    @Bean
    SecurityFilterChain security(HttpSecurity http, Accounts accounts) {
        // 仅接受 Authorization 中的随机令牌，不使用浏览器自动附带的 Cookie。
        return http.csrf(csrf -> csrf.disable())
            .sessionManagement(sm -> sm.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
            .requestCache(rc -> rc.disable())
            .authorizeHttpRequests(a -> a
                .requestMatchers("/api/health", "/api/auth/register", "/api/auth/login", "/error").permitAll()
                .anyRequest().authenticated())
            .exceptionHandling(e -> e.authenticationEntryPoint((req, res, ex) -> res.setStatus(401)))
            .addFilterBefore(new OncePerRequestFilter() {
                @Override
                protected void doFilterInternal(HttpServletRequest req, HttpServletResponse res, FilterChain chain)
                    throws ServletException, IOException {
                    // 同步请求使用已知长度的 JSON，拒绝未限定大小的上传。
                    if ("POST".equals(req.getMethod()) && (req.getContentLengthLong() < 0 ||
                            req.getContentLengthLong() > 1_500_000)) {
                        res.setStatus(413);
                        return;
                    }
                    String header = req.getHeader("Authorization");
                    if (header != null && header.startsWith("Bearer ") && header.length() == 50) {
                        String digest = Accounts.digest(header.substring(7));
                        accounts.owner(digest).ifPresent(id -> {
                            var principal = new UsernamePasswordAuthenticationToken(id, digest, List.of());
                            SecurityContextHolder.getContext().setAuthentication(principal);
                        });
                    }
                    chain.doFilter(req, res);
                }
            }, UsernamePasswordAuthenticationFilter.class)
            .build();
    }
}
