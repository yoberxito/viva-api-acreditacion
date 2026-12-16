package essalud.gob.pe.vivaapiacreditacion.common.jdbc;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;

/** Resultado de un procedure: acceso por nombre de parámetro OUT, sin distinguir mayúsculas. */
public class ProcedureResult {
    private final Map<String, Object> data = new TreeMap<>(String.CASE_INSENSITIVE_ORDER);

    public ProcedureResult(Map<String, Object> raw) {
        if (raw != null) data.putAll(raw);
    }

    public Object get(String nombre) {
        return data.get(nombre);
    }

    public String getString(String nombre) {
        Object v = data.get(nombre);
        return v == null ? null : v.toString();
    }

    public Integer getInt(String nombre) {
        Object v = data.get(nombre);
        if (v == null) return null;
        if (v instanceof Number n) return n.intValue();
        return Integer.valueOf(v.toString().trim());
    }

    /** Cursor OUT: List&lt;Map&gt; si se declaró sin RowMapper, o List&lt;T&gt; si se declaró con RowMapper. */
    @SuppressWarnings("unchecked")
    public <T> List<T> getList(String nombre) {
        Object v = data.get(nombre);
        return v == null ? new ArrayList<>() : (List<T>) v;
    }

    public Map<String, Object> asMap() {
        return data;
    }
}
