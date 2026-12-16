package essalud.gob.pe.vivaapiacreditacion.dao.impl;

import essalud.gob.pe.vivaapiacreditacion.common.constants.DbBeans;
import essalud.gob.pe.vivaapiacreditacion.common.constants.ProcCodigo;
import essalud.gob.pe.vivaapiacreditacion.common.exception.NegocioException;
import essalud.gob.pe.vivaapiacreditacion.common.exception.ProcedureException;
import essalud.gob.pe.vivaapiacreditacion.common.jdbc.JdbcProcedureUtils;
import essalud.gob.pe.vivaapiacreditacion.common.jdbc.ParamProcedure;
import essalud.gob.pe.vivaapiacreditacion.common.jdbc.ProcedureResult;
import essalud.gob.pe.vivaapiacreditacion.common.tx.TxNeti;
import essalud.gob.pe.vivaapiacreditacion.common.tx.TxUsrcsa;
import essalud.gob.pe.vivaapiacreditacion.dao.AseguradoDao;
import essalud.gob.pe.vivaapiacreditacion.dto.ListaEmpresasDto;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.stereotype.Repository;

import java.sql.Types;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Asegurado - convención PA_VIVA_FASE1 (base USRCSA), igual que EmpleadorDaoImpl:
 *   PA_VIVA_FASE1.XXX(parámetros IN..., VR_DATA OUT cursor, VCODRESULTADO OUT, VMSGRESULTADO OUT)
 * Los cursores se devuelven como List&lt;Map&gt; (clave = nombre de columna). Cuando se conozcan las columnas
 * conviene reemplazar el Map por un DTO con un RowMapper, como en EmpleadorDaoImpl.
 */
@Repository
public class AseguradoDaoImpl implements AseguradoDao {

    private static final String PAQUETE = "PA_VIVA_FASE1";
    private static final String PAQUETE_OSPE = "PKG_VIVA_OSPE";

    private final JdbcProcedureUtils usrcsa;
    private final JdbcProcedureUtils neti;

    public AseguradoDaoImpl(@Qualifier(DbBeans.USRCSA_PROC) JdbcProcedureUtils usrcsa,
                            @Qualifier(DbBeans.NETI_PROC) JdbcProcedureUtils neti) {
        this.usrcsa = usrcsa;
        this.neti = neti;
    }

    @Override
    @TxUsrcsa
    public List<Map<String, Object>> buscar(String tipoDocumento, String nroDocumento) {
        return consultar("ASEGURADO_BUSQUEDAGENERAL", List.of(
                ParamProcedure.in("VS_TIPODOCUME", tipoDocumento, Types.VARCHAR),
                ParamProcedure.in("VS_NRODOCUMEN", nroDocumento, Types.VARCHAR)));
    }

    @Override
    @TxUsrcsa
    public List<Map<String, Object>> buscarTitular(String nroDocumento) {
        return consultar("ASEGURADO_BUSQUEDATITULAR", List.of(
                ParamProcedure.in("VS_NRODOCUMEN", nroDocumento, Types.VARCHAR)));
    }

    @Override
    @TxUsrcsa
    public List<Map<String, Object>> tipoSeguro(String tipoDocumento, String nroDocumento) {
        return consultar("ASEGURADO_TIPOSEGURO", List.of(
                ParamProcedure.in("VS_TIPODOCUME", tipoDocumento, Types.VARCHAR),
                ParamProcedure.in("VS_NRODOCUMEN", nroDocumento, Types.VARCHAR)));
    }

    @Override
    @TxUsrcsa
    public List<Map<String, Object>> derechoHabientes(String tipoDocumento, String nroDocumento) {
        return consultar("ASEGURADO_DERECHOHABIENTES", List.of(
                ParamProcedure.in("VS_TIPODOCUME", tipoDocumento, Types.VARCHAR),
                ParamProcedure.in("VS_NRODOCUMEN", nroDocumento, Types.VARCHAR)));
    }

    @Override
    @TxUsrcsa
    public List<Map<String, Object>> empleadores(String tipoDocumento, String nroDocumento, String fechaPeriodo) {
        return consultar("ASEGURADO_EMPLEADORES", List.of(
                ParamProcedure.in("VS_TIPODOCUME", tipoDocumento, Types.VARCHAR),
                ParamProcedure.in("VS_NRODOCUMEN", nroDocumento, Types.VARCHAR),
                ParamProcedure.in("VS_FECHA_PERIODO", fechaPeriodo, Types.VARCHAR)));
    }

    @Override
    @TxUsrcsa
    public List<Map<String, Object>> titulares(String tipoDocumento, String nroDocumento) {
        // CORREGIDO: antes se enviaba el número de documento también en VS_TIPODOCUME.
        return consultar("GET_DATA_TITULARES", List.of(
                ParamProcedure.in("VS_TIPODOCUME", tipoDocumento, Types.VARCHAR),
                ParamProcedure.in("VS_NRODOCUMEN", nroDocumento, Types.VARCHAR)));
    }

    /** Firma distinta: dos cursores y parámetros POV_*. GET_LIST_ENTIDADES_CS_EPS(VS_NRODOCUMEN, POV_LISTA_EMPRESAS, POV_LISTA_EMPRESAS_EPS, POV_COD_RESULTADO, POV_MENSAJE) */
    @Override
    @TxUsrcsa
    public ListaEmpresasDto empresasCsEps(String nroDocumento) {
        final String procedure = "GET_LIST_ENTIDADES_CS_EPS";
        ProcedureResult r = usrcsa.callStoreProcedure(PAQUETE, procedure, List.of(
                ParamProcedure.in("VS_NRODOCUMEN", nroDocumento, Types.VARCHAR),
                ParamProcedure.outCursor("POV_LISTA_EMPRESAS"),
                ParamProcedure.outCursor("POV_LISTA_EMPRESAS_EPS"),
                ParamProcedure.out("POV_COD_RESULTADO", Types.VARCHAR),
                ParamProcedure.out("POV_MENSAJE", Types.VARCHAR)));

        String codigo = r.getString("POV_COD_RESULTADO");
        if (ProcCodigo.SIN_REGISTROS.equals(codigo)) {
            return new ListaEmpresasDto(List.of(), List.of());
        }
        if (!ProcCodigo.OK.equals(codigo)) {
            throw new ProcedureException(PAQUETE + "." + procedure, codigo, r.getString("POV_MENSAJE"));
        }
        return new ListaEmpresasDto(r.getList("POV_LISTA_EMPRESAS"), r.getList("POV_LISTA_EMPRESAS_EPS"));
    }

    /**
     * PKG_VIVA_OSPE.SP46_SEGCIUDADANO_FIND(S_ID_TIPO_DOCUMENTO, S_NUMERO_DOCUMENTO, S_RESPONSE, S_CODRESULTADO, S_MSGRESULTADO)
     * SUPUESTO: vive en la base NETI (antes usaba jdbcUtils2, distinto del de PA_VIVA_FASE1). Si está en USRCSA,
     * cambiar "neti" por "usrcsa" y @TxNeti por @TxUsrcsa.
     * CORREGIDO: el código anterior leía VCODRESULTADO (inexistente en este procedure) y lanzaba NullPointerException.
     */
    @Override
    @TxNeti
    public List<Map<String, Object>> segCiudadano(Integer idTipoDocumento, String numeroDocumento) {
        final String procedure = "SP46_SEGCIUDADANO_FIND";
        ProcedureResult r = neti.callStoreProcedure(PAQUETE_OSPE, procedure, List.of(
                ParamProcedure.in("S_ID_TIPO_DOCUMENTO", idTipoDocumento, Types.NUMERIC),
                ParamProcedure.in("S_NUMERO_DOCUMENTO", numeroDocumento, Types.VARCHAR),
                ParamProcedure.outCursor("S_RESPONSE"),
                ParamProcedure.out("S_CODRESULTADO", Types.VARCHAR),
                ParamProcedure.out("S_MSGRESULTADO", Types.VARCHAR)));
        return resultado(PAQUETE_OSPE + "." + procedure, r.getString("S_CODRESULTADO"),
                r.getString("S_MSGRESULTADO"), r.getList("S_RESPONSE"));
    }

    /**
     * Si falla o no encuentra al asegurado se lanza excepción => rollback.
     * CORREGIDO: la hora usaba 'HH:MI:SS' (formato 12 h: las 15:30 quedaban como 03:30); ahora 'HH24:MI:SS'.
     * CORREGIDO: antes se tragaba la excepción y devolvía un código 500 dentro de un HTTP 200.
     */
    @Override
    @TxUsrcsa
    public void modificarDatos(String tipoDocumento, String nroDocumento, String apellidoPaterno,
                               String apellidoMaterno, String primerNombre, String segundoNombre,
                               String codEstadoCivil) {
        String sql = """
                UPDATE VM_ASEGURADO A SET
                    A.DGACECI = :codEstadoCivil,
                    A.DGATAPA = :apellidoPaterno,
                    A.DGATAMA = :apellidoMaterno,
                    A.DGATPNO = :primerNombre,
                    A.DGATSNO = :segundoNombre,
                    A.DGAFACT = SYSDATE,
                    A.DGAHACT = TO_CHAR(SYSDATE, 'HH24:MI:SS')
                WHERE A.DGACTDI = :tipoDocumento AND A.DGANDID = :nroDocumento
                """;

        Map<String, Object> params = new HashMap<>();   // HashMap: admite valores null (Map.of no)
        params.put("codEstadoCivil", codEstadoCivil);
        params.put("apellidoPaterno", apellidoPaterno);
        params.put("apellidoMaterno", apellidoMaterno);
        params.put("primerNombre", primerNombre);
        params.put("segundoNombre", segundoNombre);
        params.put("tipoDocumento", tipoDocumento);
        params.put("nroDocumento", nroDocumento);

        int filas = usrcsa.executeUpdate(sql, params);

        if (filas == 0) {
            throw new NegocioException("No se encontró el asegurado a actualizar");
        }
        if (filas > 1) {   // el documento debe ser único: se revierte para no modificar de más
            throw new ProcedureException("UPDATE VM_ASEGURADO", String.valueOf(filas),
                    "La actualización afectó " + filas + " registros; se esperaba 1");
        }
    }

    // ------------------------------------------------------------------ interno

    /** Agrega VR_DATA / VCODRESULTADO / VMSGRESULTADO al final (orden de la firma PA_VIVA_FASE1) y valida el código. */
    private List<Map<String, Object>> consultar(String procedure, List<ParamProcedure> entradas) {
        List<ParamProcedure> params = new ArrayList<>(entradas);
        params.add(ParamProcedure.outCursor("VR_DATA"));
        params.add(ParamProcedure.out("VCODRESULTADO", Types.VARCHAR));
        params.add(ParamProcedure.out("VMSGRESULTADO", Types.VARCHAR));

        ProcedureResult r = usrcsa.callStoreProcedure(PAQUETE, procedure, params);
        return resultado(PAQUETE + "." + procedure, r.getString("VCODRESULTADO"),
                r.getString("VMSGRESULTADO"), r.getList("VR_DATA"));
    }

    private List<Map<String, Object>> resultado(String nombre, String codigo, String mensaje,
                                                List<Map<String, Object>> datos) {
        if (ProcCodigo.SIN_REGISTROS.equals(codigo)) {
            return List.of();   // "2" = sin registros: no es un error
        }
        if (!ProcCodigo.OK.equals(codigo)) {
            throw new ProcedureException(nombre, codigo, mensaje);
        }
        return datos;           // "0" con cursor vacío también es lista vacía
    }
}
