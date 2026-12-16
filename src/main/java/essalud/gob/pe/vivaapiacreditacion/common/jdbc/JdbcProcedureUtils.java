package essalud.gob.pe.vivaapiacreditacion.common.jdbc;

import essalud.gob.pe.vivaapiacreditacion.common.exception.NegocioException;
import essalud.gob.pe.vivaapiacreditacion.common.exception.ProcedureException;
import oracle.jdbc.OracleTypes;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.dao.DataAccessException;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.RowMapper;
import org.springframework.jdbc.core.namedparam.MapSqlParameterSource;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.core.simple.SimpleJdbcCall;

import javax.sql.DataSource;
import java.net.InetAddress;
import java.sql.SQLException;
import java.util.List;
import java.util.Map;

/**
 * Evolución de JdbcTemplateUtils (apidatosmaestros). En vez de tres copias (una por base de datos)
 * hay UNA clase y una instancia por DataSource (ver config/OclDb*Config).
 * <p>
 * Diferencias con la original:
 * - no abre una conexión extra para cerrarla en el finally (el pool ya devuelve la conexión);
 * - no guarda el SimpleJdbcCall en un campo (era compartido entre hilos);
 * - no traga las excepciones: las traduce a NegocioException (ORA-20000..20999) o ProcedureException;
 * - la llamada es posicional (sin consultar el metadata de Oracle en cada ejecución);
 * - el SQL directo usa JdbcClient (API fluida de Spring 6.1+) en vez de NamedParameterJdbcTemplate.
 * Procedures y SQL comparten el mismo DataSource, así que ambos entran en la transacción (@TxUsrcsa / @TxNeti) de su base.
 */
public class JdbcProcedureUtils {
    private static final Logger log = LoggerFactory.getLogger(JdbcProcedureUtils.class);

    private final String dbName;
    private final String appName;
    private final JdbcTemplate jdbcTemplate;
    private final JdbcClient jdbcClient;

    public JdbcProcedureUtils(String dbName, DataSource dataSource, String appName) {
        this.dbName = dbName;
        this.appName = appName;
        this.jdbcTemplate = new JdbcTemplate(dataSource);
        this.jdbcClient = JdbcClient.create(this.jdbcTemplate);   // mismo DataSource => participa de la transacción de su base
    }

    // ------------------------------------------------------------------ PROCEDURES

    /**
     * Ejecuta {catalog}.{procedure}(...) donde catalog es el package (puede ser null para un procedure suelto).
     */
    public ProcedureResult callStoreProcedure(String catalog, String procedure, List<ParamProcedure> parameters) {
        String nombreCompleto = (catalog == null || catalog.isBlank()) ? procedure : catalog + "." + procedure;
        try {
            SimpleJdbcCall call = new SimpleJdbcCall(jdbcTemplate)
                    .withProcedureName(procedure)
                    .withoutProcedureColumnMetaDataAccess();
            if (catalog != null && !catalog.isBlank()) {
                call.withCatalogName(catalog);
            }

            MapSqlParameterSource in = new MapSqlParameterSource();
            for (ParamProcedure p : parameters) {
                call.addDeclaredParameter(p.toSqlParameter());
                if (p.isIn()) {
                    in.addValue(p.getNombre(), p.getValor(), p.getTipo());
                }
            }

            log.debug("[{}] Ejecutando {}", dbName, nombreCompleto);
            return new ProcedureResult(call.execute(in));
        } catch (DataAccessException e) {
            throw traducir(nombreCompleto, e);
        }
    }

    // ------------------------------------------------------------------ FUNCIONES

    /**
     * Ejecuta una función almacenada. Aquí SÍ se usa el metadata de Oracle, por eso los nombres de los
     * parámetros IN deben coincidir con los de la firma de la función.
     */
    public <T> T callStoredFunction(String catalog, String function, List<ParamProcedure> parameters, Class<T> returnType) {
        String nombreCompleto = (catalog == null || catalog.isBlank()) ? function : catalog + "." + function;
        try {
            SimpleJdbcCall call = new SimpleJdbcCall(jdbcTemplate).withFunctionName(function);
            if (catalog != null && !catalog.isBlank()) {
                call.withCatalogName(catalog);
            }
            MapSqlParameterSource in = new MapSqlParameterSource();
            if (parameters != null) {
                for (ParamProcedure p : parameters) {
                    if (p.isIn()) in.addValue(p.getNombre(), p.getValor(), p.getTipo());
                }
            }
            return call.executeFunction(returnType, in);
        } catch (DataAccessException e) {
            throw traducir(nombreCompleto, e);
        }
    }

    // ------------------------------------------------------------------ SQL DIRECTO

    public <T> List<T> query(String sql, Map<String, Object> params, RowMapper<T> mapper) {
        try {
            return jdbcClient.sql(sql).params(params == null ? Map.of() : params).query(mapper).list();
        } catch (DataAccessException e) {
            throw traducir("query", e);
        }
    }

    public List<Map<String, Object>> executeQuery(String sql, Map<String, Object> params) {
        try {
            return jdbcClient.sql(sql).params(params == null ? Map.of() : params).query().listOfRows();
        } catch (DataAccessException e) {
            throw traducir("executeQuery", e);
        }
    }

    public Map<String, Object> executeSingleResultQuery(String sql, Map<String, Object> params) {
        List<Map<String, Object>> rows = executeQuery(sql, params);
        return rows.isEmpty() ? null : rows.get(0);
    }

    public int executeUpdate(String sql, Map<String, Object> params) {
        try {
            return jdbcClient.sql(sql).params(params == null ? Map.of() : params).update();
        } catch (DataAccessException e) {
            throw traducir("executeUpdate", e);
        }
    }

    // ------------------------------------------------------------------ LOG DE ERRORES (opcional)

    /**
     * Equivale a callRegisterError: usa PKG_LOGERROR.SP_REGISTRAR_ERROR, que debe existir en ESTA base.
     * No se invoca automáticamente y nunca lanza excepción.
     */
    public void registrarError(Number codigo, String descripcion) {
        try {
            String host = InetAddress.getLocalHost().getHostName();
            callStoreProcedure("PKG_LOGERROR", "SP_REGISTRAR_ERROR", List.of(
                    ParamProcedure.out("S_ID", OracleTypes.NUMBER),
                    ParamProcedure.in("S_PROVIDER", "JAVA", OracleTypes.VARCHAR),
                    ParamProcedure.in("S_MESSAGEID", codigo, OracleTypes.NUMBER),
                    ParamProcedure.in("S_CREATEUSERID", appName, OracleTypes.VARCHAR),
                    ParamProcedure.in("S_MESSAGEEVENTO", descripcion, OracleTypes.VARCHAR),
                    ParamProcedure.in("S_ID_HARDWARE", host, OracleTypes.VARCHAR),
                    ParamProcedure.in("S_APP_NAME", appName, OracleTypes.VARCHAR),
                    ParamProcedure.in("S_DES_REGISTRO", "", OracleTypes.VARCHAR)));
        } catch (Exception e) {
            log.error("[{}] No se pudo registrar el error en PKG_LOGERROR", dbName, e);
        }
    }

    public JdbcTemplate getJdbcTemplate() { return jdbcTemplate; }
    public JdbcClient getJdbcClient() { return jdbcClient; }

    // ------------------------------------------------------------------ interno

    private RuntimeException traducir(String nombre, DataAccessException e) {
        SQLException sql = buscarSqlException(e);
        int codigo = sql != null ? sql.getErrorCode() : -1;
        String mensaje = sql != null ? sql.getMessage() : e.getMessage();

        // raise_application_error(-20xxx, '...') es un mensaje pensado para el usuario
        if (codigo >= 20000 && codigo <= 20999) {
            return new NegocioException(limpiarMensajeOra(mensaje));
        }
        log.error("[{}] Error ejecutando {}: {}", dbName, nombre, mensaje);
        return new ProcedureException(nombre, String.valueOf(codigo), mensaje, e);
    }

    private SQLException buscarSqlException(Throwable e) {
        Throwable t = e;
        while (t != null) {
            if (t instanceof SQLException s) return s;
            t = t.getCause();
        }
        return null;
    }

    /** "ORA-20001: Mensaje\nORA-06512: en ..." -> "Mensaje" */
    private String limpiarMensajeOra(String mensaje) {
        if (mensaje == null) return null;
        String primera = mensaje.split("\n")[0];
        return primera.replaceFirst("^ORA-\\d{5}:\\s*", "").trim();
    }
}
