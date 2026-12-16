package essalud.gob.pe.vivaapiacreditacion.security;

import lombok.RequiredArgsConstructor;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.HttpMethod;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.annotation.web.configuration.EnableWebSecurity;
import org.springframework.security.config.annotation.web.configurers.AbstractHttpConfigurer;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.web.SecurityFilterChain;
import org.springframework.security.web.authentication.UsernamePasswordAuthenticationFilter;
import org.springframework.web.cors.CorsConfiguration;
import org.springframework.web.cors.CorsConfigurationSource;
import org.springframework.web.cors.UrlBasedCorsConfigurationSource;

import java.util.Arrays;
import java.util.List;

/**
 * API stateless: cada request debe traer un JWT válido (JwtAuthenticationFilter).
 * Los 401/403 se generan dentro de la cadena de filtros, antes del DispatcherServlet,
 * por eso no pasan por ManejadorExcepcionGlobal: los responden JsonAuthenticationEntryPoint / JsonAccessDeniedHandler.
 */
@Configuration
@EnableWebSecurity
@RequiredArgsConstructor
public class SecurityConfiguration {

    private final JwtService jwtService;
    private final JsonAuthenticationEntryPoint entryPoint;
    private final JsonAccessDeniedHandler accessDeniedHandler;

    @Value("${app.cors.allowed-origins:}")
    private String[] allowedOrigins;

    @Value("${app.security.public-paths:}")
    private String[] publicPaths;

    @Bean
    public SecurityFilterChain securityFilterChain(HttpSecurity http) throws Exception {
        String[] rutasPublicas = Arrays.stream(publicPaths).map(String::trim).filter(p -> !p.isEmpty()).toArray(String[]::new);

        http
            .cors(cors -> cors.configurationSource(corsConfigurationSource()))
            .csrf(AbstractHttpConfigurer::disable)                         // API REST con Bearer: no hay cookie de sesión
            .sessionManagement(s -> s.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
            .authorizeHttpRequests(a -> a
                .requestMatchers(HttpMethod.OPTIONS, "/**").permitAll()    // preflight del navegador
                .requestMatchers(rutasPublicas).permitAll()                // actuator/health, swagger
                .anyRequest().authenticated())
            .exceptionHandling(e -> e
                .authenticationEntryPoint(entryPoint)                      // sin autenticar -> 401 (no 403)
                .accessDeniedHandler(accessDeniedHandler))                 // autenticado sin permiso -> 403
            .addFilterBefore(new JwtAuthenticationFilter(jwtService, entryPoint), UsernamePasswordAuthenticationFilter.class);

        return http.build();
    }

    /** Orígenes EXACTOS (no "*"): el token viaja en el header Authorization, no hacen falta cookies/credenciales. */
    @Bean
    public CorsConfigurationSource corsConfigurationSource() {
        UrlBasedCorsConfigurationSource source = new UrlBasedCorsConfigurationSource();
        List<String> origenes = Arrays.stream(allowedOrigins).map(String::trim).filter(o -> !o.isEmpty()).toList();
        if (!origenes.isEmpty()) {                                         // vacío = sin CORS (lo maneja el gateway)
            CorsConfiguration config = new CorsConfiguration();
            config.setAllowedOrigins(origenes);
            config.setAllowedMethods(List.of("GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS", "HEAD"));
            config.setAllowedHeaders(List.of("Authorization", "Content-Type", "Accept", "X-Request-Id"));
            config.setExposedHeaders(List.of("Content-Disposition", "X-Total-Count", "X-Request-Id"));
            config.setMaxAge(3600L);
            source.registerCorsConfiguration("/**", config);
        }
        return source;
    }
}
