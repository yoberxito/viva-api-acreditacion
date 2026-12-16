package essalud.gob.pe.vivaapiacreditacion.dao.impl;

import essalud.gob.pe.vivaapiacreditacion.common.constants.DbBeans;
import essalud.gob.pe.vivaapiacreditacion.common.exception.NegocioException;
import essalud.gob.pe.vivaapiacreditacion.common.exception.ProcedureException;
import essalud.gob.pe.vivaapiacreditacion.common.jdbc.JdbcProcedureUtils;
import essalud.gob.pe.vivaapiacreditacion.common.jdbc.ParamProcedure;
import essalud.gob.pe.vivaapiacreditacion.common.jdbc.ProcedureResult;
import essalud.gob.pe.vivaapiacreditacion.common.tx.TxNeti;
import essalud.gob.pe.vivaapiacreditacion.dao.AcreditacionDao;
import essalud.gob.pe.vivaapiacreditacion.dto.EstadoAcreditacionDto;
import essalud.gob.pe.vivaapiacreditacion.dto.ResultadoAcreditacion;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.jdbc.core.RowMapper;
import org.springframework.stereotype.Repository;

import java.sql.Types;
import java.util.List;

/**
 * EJEMPLO 2 - base NETI.
 * PKG_ACREDITACION.SP_VERIFICAR_ACREDITACION(p_tip_doc, p_num_doc, p_ruc, p_ddjj_json CLOB,
 *                                            o_estados cursor, o_rucs_ddjj cursor, o_cod_error, o_msg_error)
 * Convención de error: o_cod_error 0 = OK | 1 = validación | -1 = error inesperado.
 */
@Repository
public class AcreditacionDaoImpl implements AcreditacionDao {

    private static final String PAQUETE = "PKG_ACREDITACION";
    private static final String PROCEDURE = "SP_VERIFICAR_ACREDITACION";

    private final JdbcProcedureUtils proc;

    public AcreditacionDaoImpl(@Qualifier(DbBeans.NETI_PROC) JdbcProcedureUtils proc) {
        this.proc = proc;
    }

    private static final RowMapper<EstadoAcreditacionDto> ESTADO_MAPPER = (rs, i) -> {
        EstadoAcreditacionDto dto = new EstadoAcreditacionDto();
        dto.setRuc(rs.getString("RUC"));
        dto.setAcreditado("1".equals(rs.getString("ACREDITADO")));
        dto.setIndMultiplicidad(rs.getString("IND_MULTIPLICIDAD"));
        dto.setTributo(rs.getString("TRIBUTO"));
        dto.setTipoAcreditacion(rs.getString("TIPO_ACREDITACION"));
        dto.setTipoAtencion(rs.getString("TIPO_ATENCION"));
        return dto;
    };

    @Override
    @TxNeti   // si el procedure devuelve cod_error 1/-1 se lanza excepción => rollback de lo que haya hecho
    public ResultadoAcreditacion verificar(String tipDoc, String numDoc, String ruc, String ddjjJson) {
        ProcedureResult r = proc.callStoreProcedure(PAQUETE, PROCEDURE, List.of(
                ParamProcedure.in("P_TIP_DOC", tipDoc, Types.VARCHAR),
                ParamProcedure.in("P_NUM_DOC", numDoc, Types.VARCHAR),
                ParamProcedure.in("P_RUC", ruc, Types.VARCHAR),
                ParamProcedure.in("P_DDJJ_JSON", ddjjJson, Types.CLOB),
                ParamProcedure.outCursor("O_ESTADOS", ESTADO_MAPPER),
                ParamProcedure.outCursor("O_RUCS_DDJJ", (rs, i) -> rs.getString("RUC")),
                ParamProcedure.out("O_COD_ERROR", Types.NUMERIC),
                ParamProcedure.out("O_MSG_ERROR", Types.VARCHAR)));

        int codigo = r.getInt("O_COD_ERROR") == null ? -1 : r.getInt("O_COD_ERROR");
        String mensaje = r.getString("O_MSG_ERROR");

        if (codigo == 1) {
            throw new NegocioException(mensaje);                       // validación -> HTTP 200, codResult = 2
        }
        if (codigo != 0) {
            throw new ProcedureException(PAQUETE + "." + PROCEDURE, String.valueOf(codigo), mensaje);
        }
        return new ResultadoAcreditacion(r.getList("O_ESTADOS"), r.getList("O_RUCS_DDJJ"));
    }
}
