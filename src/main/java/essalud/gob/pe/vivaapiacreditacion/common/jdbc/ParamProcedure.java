package essalud.gob.pe.vivaapiacreditacion.common.jdbc;

import oracle.jdbc.OracleTypes;
import org.springframework.jdbc.core.RowMapper;
import org.springframework.jdbc.core.SqlOutParameter;
import org.springframework.jdbc.core.SqlParameter;

/**
 * Parámetro de un procedure. El ORDEN en que se agregan a la lista debe ser el mismo de la firma
 * del procedure en Oracle (la llamada es posicional); el nombre solo sirve para leer el resultado.
 */
public class ParamProcedure {
    private final String nombre;
    private final Object valor;
    private final int tipo;
    private final boolean in;
    private final RowMapper<?> rowMapper;

    /** Constructor compatible con apidatosmaestros: new ParamProcedure("X", valor, OracleTypes.VARCHAR, TipoInOut.IN). */
    public ParamProcedure(String nombre, Object valor, int tipo, boolean inOut) {
        this(nombre, valor, tipo, inOut, null);
    }

    private ParamProcedure(String nombre, Object valor, int tipo, boolean in, RowMapper<?> rowMapper) {
        this.nombre = nombre.trim();
        this.valor = valor;
        this.tipo = tipo;
        this.in = in;
        this.rowMapper = rowMapper;
    }

    public static ParamProcedure in(String nombre, Object valor, int tipo) {
        return new ParamProcedure(nombre, valor, tipo, true, null);
    }

    public static ParamProcedure out(String nombre, int tipo) {
        return new ParamProcedure(nombre, null, tipo, false, null);
    }

    /** OUT SYS_REFCURSOR devuelto como List&lt;Map&gt; (clave = nombre de columna en mayúsculas). */
    public static ParamProcedure outCursor(String nombre) {
        return new ParamProcedure(nombre, null, OracleTypes.CURSOR, false, null);
    }

    /** OUT SYS_REFCURSOR devuelto ya mapeado, como List&lt;T&gt;. */
    public static ParamProcedure outCursor(String nombre, RowMapper<?> rowMapper) {
        return new ParamProcedure(nombre, null, OracleTypes.CURSOR, false, rowMapper);
    }

    SqlParameter toSqlParameter() {
        if (in) return new SqlParameter(nombre, tipo);
        if (rowMapper != null) return new SqlOutParameter(nombre, tipo, rowMapper);
        return new SqlOutParameter(nombre, tipo);
    }

    public String getNombre() { return nombre; }
    public Object getValor() { return valor; }
    public int getTipo() { return tipo; }
    public boolean isIn() { return in; }
}
