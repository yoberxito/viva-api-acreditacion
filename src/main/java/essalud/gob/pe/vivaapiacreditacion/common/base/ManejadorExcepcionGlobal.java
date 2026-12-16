package essalud.gob.pe.vivaapiacreditacion.common.base;

import essalud.gob.pe.vivaapiacreditacion.common.exception.NegocioException;
import essalud.gob.pe.vivaapiacreditacion.common.exception.ProcedureException;
import essalud.gob.pe.vivaapiacreditacion.dto.ResponseDto;
import jakarta.validation.ConstraintViolationException;
import lombok.extern.slf4j.Slf4j;
import org.springframework.http.HttpStatus;
import org.springframework.http.HttpStatusCode;
import org.springframework.http.ResponseEntity;
import org.springframework.http.converter.HttpMessageNotReadableException;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.core.AuthenticationException;
import org.springframework.web.ErrorResponse;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.web.bind.MissingServletRequestParameterException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.method.annotation.MethodArgumentTypeMismatchException;

/**
 * Criterio tomado de viva-api: los errores de validación responden HTTP 200 con
 * codResult = VALIDATION; los errores técnicos responden HTTP 500 con codResult = ERROR.
 * <p>
 * Spring elige el @ExceptionHandler cuyo tipo de excepción esté MÁS CERCA de la excepción lanzada
 * (por eso Exception.class es solo el último recurso). Solo atrapa lo que ocurre dentro del controller;
 * los 401/403 del filtro de seguridad se responden en security/Json*.
 */
@Slf4j
@RestControllerAdvice
public class ManejadorExcepcionGlobal {

    @ExceptionHandler(NegocioException.class)
    public ResponseEntity<ResponseDto<Object>> negocio(NegocioException ex) {
        return ResponseEntity.ok(ResponseDto.validation(ex.getMessage()));
    }

    @ExceptionHandler(MethodArgumentNotValidException.class)
    public ResponseEntity<ResponseDto<Object>> beanValidation(MethodArgumentNotValidException ex) {
        String msg = ex.getBindingResult().getAllErrors().get(0).getDefaultMessage();
        return ResponseEntity.ok(ResponseDto.validation(msg));
    }

    @ExceptionHandler(ConstraintViolationException.class)
    public ResponseEntity<ResponseDto<Object>> constraint(ConstraintViolationException ex) {
        String msg = ex.getConstraintViolations().iterator().next().getMessage();
        return ResponseEntity.ok(ResponseDto.validation(msg));
    }

    @ExceptionHandler(MissingServletRequestParameterException.class)
    public ResponseEntity<ResponseDto<Object>> parametroFaltante(MissingServletRequestParameterException ex) {
        return ResponseEntity.ok(ResponseDto.validation("Falta el parámetro: " + ex.getParameterName()));
    }

    @ExceptionHandler(MethodArgumentTypeMismatchException.class)
    public ResponseEntity<ResponseDto<Object>> tipoInvalido(MethodArgumentTypeMismatchException ex) {
        return ResponseEntity.ok(ResponseDto.validation("Parámetro inválido: " + ex.getName()));
    }

    @ExceptionHandler(HttpMessageNotReadableException.class)
    public ResponseEntity<ResponseDto<Object>> cuerpoInvalido(HttpMessageNotReadableException ex) {
        return ResponseEntity.ok(ResponseDto.validation("El cuerpo de la solicitud no es válido"));
    }

    // Seguridad por método (@PreAuthorize) lanza estas DENTRO del controller: sin estos handlers
    // caerían en Exception.class y saldrían como 500.
    @ExceptionHandler(AccessDeniedException.class)
    public ResponseEntity<ResponseDto<Object>> accesoDenegado(AccessDeniedException ex) {
        return ResponseEntity.status(HttpStatus.FORBIDDEN).body(ResponseDto.error("No tiene permisos para este recurso"));
    }

    @ExceptionHandler(AuthenticationException.class)
    public ResponseEntity<ResponseDto<Object>> noAutenticado(AuthenticationException ex) {
        return ResponseEntity.status(HttpStatus.UNAUTHORIZED).body(ResponseDto.error("Token ausente, inválido o vencido"));
    }

    @ExceptionHandler(ProcedureException.class)
    public ResponseEntity<ResponseDto<Object>> procedure(ProcedureException ex) {
        log.error("Error en procedimiento {} (código {}): {}", ex.getProcedimiento(), ex.getCodigo(), ex.getMessage(), ex);
        return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                .body(ResponseDto.error("Error al ejecutar la operación en base de datos"));
    }

    @ExceptionHandler(Exception.class)
    public ResponseEntity<ResponseDto<Object>> desconocido(Exception ex) {
        // 404 / 405 / 415 etc. de Spring MVC implementan ErrorResponse: se respeta su status en vez de volverlo 500
        if (ex instanceof ErrorResponse er) {
            HttpStatusCode status = er.getStatusCode();
            HttpStatus http = HttpStatus.resolve(status.value());
            return ResponseEntity.status(status)
                    .body(ResponseDto.error(http != null ? http.getReasonPhrase() : "Solicitud no válida"));
        }
        log.error("Error no controlado", ex);
        return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                .body(ResponseDto.error("Error interno del servidor"));
    }
}
