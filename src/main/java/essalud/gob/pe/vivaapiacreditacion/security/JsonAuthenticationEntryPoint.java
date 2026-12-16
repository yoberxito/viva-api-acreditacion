package essalud.gob.pe.vivaapiacreditacion.security;

import essalud.gob.pe.vivaapiacreditacion.common.logging.Enmascarar;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.AuthenticationException;
import org.springframework.security.web.AuthenticationEntryPoint;
import org.springframework.stereotype.Component;

import java.io.IOException;

/** 401: no hay token, está mal formado, la firma no coincide o está vencido. */
@Component
public class JsonAuthenticationEntryPoint implements AuthenticationEntryPoint {
    private static final Logger log = LoggerFactory.getLogger(JsonAuthenticationEntryPoint.class);

    @Override
    public void commence(HttpServletRequest req, HttpServletResponse res, AuthenticationException ex) throws IOException {
        log.warn("401 {} {}: {}", req.getMethod(), Enmascarar.ruta(req.getRequestURI()), ex.getMessage());
        res.setHeader("WWW-Authenticate", "Bearer");
        RespuestaJson.error(res, HttpStatus.UNAUTHORIZED.value(), "Token ausente, inválido o vencido");
    }
}
