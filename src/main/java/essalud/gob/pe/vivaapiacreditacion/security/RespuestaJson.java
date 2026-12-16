package essalud.gob.pe.vivaapiacreditacion.security;

import essalud.gob.pe.vivaapiacreditacion.common.constants.ResponseType;
import jakarta.servlet.http.HttpServletResponse;
import org.springframework.http.MediaType;

import java.io.IOException;

/**
 * Escribe el mismo envoltorio ResponseDto desde los filtros de seguridad (fuera del controller).
 * El JSON se arma a mano con mensajes fijos: no depende de la versión de Jackson (Boot 4 usa Jackson 3).
 */
final class RespuestaJson {
    private RespuestaJson() {}

    /** Los mensajes son constantes sin comillas ni saltos de línea. */
    static void error(HttpServletResponse res, int httpStatus, String mensaje) throws IOException {
        res.setStatus(httpStatus);
        res.setContentType(MediaType.APPLICATION_JSON_VALUE);
        res.setCharacterEncoding("UTF-8");
        res.getWriter().write("{\"message\":\"" + mensaje + "\",\"data\":null,\"codResult\":" + ResponseType.ERROR + "}");
    }
}
