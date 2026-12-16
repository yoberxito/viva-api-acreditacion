package essalud.gob.pe.vivaapiacreditacion.common.logging;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.slf4j.MDC;
import org.springframework.core.Ordered;
import org.springframework.core.annotation.Order;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

import java.io.IOException;
import java.util.UUID;
import java.util.regex.Pattern;

/**
 * Primer filtro de la cadena (antes de Spring Security):
 * 1) asigna un X-Request-Id (el que manda el cliente si es válido, si no uno nuevo), lo pone en el MDC de los logs
 *    y lo devuelve en la respuesta, para seguir un request de punta a punta (Angular -> API -> logs);
 * 2) al terminar escribe una línea de AUDITORÍA: quién (sub del token), qué ruta, resultado y duración.
 * El usuario lo completa JwtAuthenticationFilter en el MDC. Las rutas se enmascaran (sin DNI/RUC completos).
 */
@Component
@Order(Ordered.HIGHEST_PRECEDENCE)
public class TrazabilidadFilter extends OncePerRequestFilter {

    public static final String HEADER_REQUEST_ID = "X-Request-Id";
    public static final String MDC_REQUEST_ID = "requestId";
    public static final String MDC_USUARIO = "usuario";

    private static final Logger AUDITORIA = LoggerFactory.getLogger("AUDITORIA");
    private static final Pattern ID_VALIDO = Pattern.compile("^[A-Za-z0-9_-]{8,64}$");   // evita inyectar texto en los logs

    @Override
    protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response, FilterChain chain)
            throws ServletException, IOException {

        String id = request.getHeader(HEADER_REQUEST_ID);
        if (id == null || !ID_VALIDO.matcher(id).matches()) {
            id = UUID.randomUUID().toString();
        }
        MDC.put(MDC_REQUEST_ID, id);
        response.setHeader(HEADER_REQUEST_ID, id);

        long inicio = System.nanoTime();
        try {
            chain.doFilter(request, response);
        } finally {
            String uri = request.getRequestURI();
            if (!"OPTIONS".equalsIgnoreCase(request.getMethod()) && !uri.startsWith("/actuator")) {
                String usuario = MDC.get(MDC_USUARIO);
                AUDITORIA.info("usuario={} {} {} -> {} ({} ms) ip={}",
                        usuario == null ? "-" : usuario,
                        request.getMethod(),
                        Enmascarar.ruta(uri),
                        response.getStatus(),
                        (System.nanoTime() - inicio) / 1_000_000,
                        request.getRemoteAddr());
            }
            MDC.remove(MDC_REQUEST_ID);
            MDC.remove(MDC_USUARIO);
        }
    }
}
