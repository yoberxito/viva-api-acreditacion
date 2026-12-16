package essalud.gob.pe.vivaapiacreditacion.common.exception;

/**
 * Error de validación / regla de negocio. El handler global lo devuelve con HTTP 200
 * y codResult = VALIDATION (mismo criterio que viva-api). Reemplaza al ServiceException de Hibernate.
 */
public class NegocioException extends RuntimeException {
    public NegocioException(String message) {
        super(message);
    }
}
