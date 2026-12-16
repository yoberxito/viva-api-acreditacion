package essalud.gob.pe.vivaapiacreditacion.security;

import essalud.gob.pe.vivaapiacreditacion.common.logging.TrazabilidadFilter;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.slf4j.MDC;
import org.springframework.http.HttpHeaders;
import org.springframework.security.authentication.BadCredentialsException;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.GrantedAuthority;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContext;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.oauth2.jwt.BadJwtException;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.security.web.AuthenticationEntryPoint;
import org.springframework.security.web.authentication.WebAuthenticationDetailsSource;
import org.springframework.web.filter.OncePerRequestFilter;

import java.io.IOException;
import java.util.Arrays;
import java.util.Collection;
import java.util.List;

/**
 * Lee "Authorization: Bearer xxx", valida el JWT y deja la autenticación en el SecurityContext.
 * - Sin header Bearer: sigue la cadena (si la ruta exige autenticación, Spring responde 401 por el entry point).
 * - Token presente pero inválido/vencido: responde 401 de inmediato.
 * El token crudo queda en credentials para que BearerTokenInterceptor lo reenvíe a otras APIs.
 * NO es un @Component: lo crea SecurityConfiguration, así Spring Boot no lo registra además como filtro del servlet.
 */
public class JwtAuthenticationFilter extends OncePerRequestFilter {

    private static final String PREFIJO = "Bearer ";

    private final JwtService jwtService;
    private final AuthenticationEntryPoint entryPoint;

    public JwtAuthenticationFilter(JwtService jwtService, AuthenticationEntryPoint entryPoint) {
        this.jwtService = jwtService;
        this.entryPoint = entryPoint;
    }

    @Override
    protected boolean shouldNotFilter(HttpServletRequest request) {
        return "OPTIONS".equalsIgnoreCase(request.getMethod());     // preflight CORS sin token
    }

    @Override
    protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response, FilterChain chain)
            throws ServletException, IOException {

        String header = request.getHeader(HttpHeaders.AUTHORIZATION);
        if (header == null || !header.regionMatches(true, 0, PREFIJO, 0, PREFIJO.length())) {
            chain.doFilter(request, response);
            return;
        }

        String token = header.substring(PREFIJO.length()).trim();
        try {
            Jwt jwt = jwtService.validar(token);
            String usuario = jwt.getSubject();
            if (usuario == null || usuario.isBlank()) {
                throw new BadJwtException("El token no trae el claim sub");
            }

            UsernamePasswordAuthenticationToken auth =
                    UsernamePasswordAuthenticationToken.authenticated(usuario, token, authorities(jwt));
            auth.setDetails(new WebAuthenticationDetailsSource().buildDetails(request));

            SecurityContext context = SecurityContextHolder.createEmptyContext();
            context.setAuthentication(auth);
            SecurityContextHolder.setContext(context);
            MDC.put(TrazabilidadFilter.MDC_USUARIO, usuario);      // sale en cada línea de log y en la auditoría
        } catch (JwtException | IllegalArgumentException e) {
            SecurityContextHolder.clearContext();
            entryPoint.commence(request, response, new BadCredentialsException("Token inválido: " + e.getMessage(), e));
            return;
        }

        chain.doFilter(request, response);
    }

    /** Roles desde el claim "roles" (lista o texto separado por coma/espacio); sin claim => sin autoridades. */
    private static List<GrantedAuthority> authorities(Jwt jwt) {
        Object roles = jwt.getClaims().get("roles");
        if (roles instanceof Collection<?> coleccion) {
            return coleccion.stream().map(Object::toString).<GrantedAuthority>map(SimpleGrantedAuthority::new).toList();
        }
        if (roles instanceof String texto && !texto.isBlank()) {
            return Arrays.stream(texto.trim().split("[\\s,]+")).<GrantedAuthority>map(SimpleGrantedAuthority::new).toList();
        }
        return List.of();
    }
}
