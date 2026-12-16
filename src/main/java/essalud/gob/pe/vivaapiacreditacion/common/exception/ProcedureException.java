package essalud.gob.pe.vivaapiacreditacion.common.exception;

/** Falla técnica al ejecutar un procedure/función (el detalle va al log, no al cliente). */
public class ProcedureException extends RuntimeException {
    private final String procedimiento;
    private final String codigo;

    public ProcedureException(String procedimiento, String codigo, String message, Throwable cause) {
        super(message, cause);
        this.procedimiento = procedimiento;
        this.codigo = codigo;
    }

    public ProcedureException(String procedimiento, String codigo, String message) {
        this(procedimiento, codigo, message, null);
    }

    public String getProcedimiento() { return procedimiento; }
    public String getCodigo() { return codigo; }
}
