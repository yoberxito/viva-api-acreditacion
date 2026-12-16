package essalud.gob.pe.vivaapiacreditacion.dao.impl;

import essalud.gob.pe.vivaapiacreditacion.common.constants.DbBeans;
import essalud.gob.pe.vivaapiacreditacion.common.constants.ProcCodigo;
import essalud.gob.pe.vivaapiacreditacion.common.exception.ProcedureException;
import essalud.gob.pe.vivaapiacreditacion.common.jdbc.JdbcProcedureUtils;
import essalud.gob.pe.vivaapiacreditacion.common.jdbc.ParamProcedure;
import essalud.gob.pe.vivaapiacreditacion.common.jdbc.ProcedureResult;
import essalud.gob.pe.vivaapiacreditacion.common.tx.TxUsrcsa;
import essalud.gob.pe.vivaapiacreditacion.dao.EmpleadorDao;
import essalud.gob.pe.vivaapiacreditacion.dto.EmpleadorTipoRucDto;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.jdbc.core.RowMapper;
import org.springframework.stereotype.Repository;

import java.sql.Types;
import java.util.List;

/**
 * EJEMPLO 1 - base USRCSA.
 * Procedure con convención PA_VIVA_FASE1:
 *   PA_VIVA_FASE1.EMPLEADOR_TIPORUC(vs_num_ruc IN, vr_data OUT cursor, vCodResultado OUT, vMsgResultado OUT)
 * El cursor de ese procedure no tiene alias en las columnas (TRIM(...)), por eso se mapea por POSICIÓN.
 * Si el procedure aliasara las columnas, bastaría new BeanPropertyRowMapper<>(EmpleadorTipoRucDto.class).
 */
@Repository
public class EmpleadorDaoImpl implements EmpleadorDao {

    private static final String PAQUETE = "PA_VIVA_FASE1";

    private final JdbcProcedureUtils proc;

    public EmpleadorDaoImpl(@Qualifier(DbBeans.USRCSA_PROC) JdbcProcedureUtils proc) {
        this.proc = proc;
    }

    private static final RowMapper<EmpleadorTipoRucDto> MAPPER = (rs, i) -> {
        EmpleadorTipoRucDto dto = new EmpleadorTipoRucDto();
        dto.setNumDocumento(rs.getString(1));
        dto.setRazonSocial(rs.getString(2));
        dto.setEstado(rs.getString(3));
        dto.setCodTipoDocumento(rs.getString(4));
        dto.setTipoRuc(rs.getString(5));
        return dto;
    };

    @Override
    @TxUsrcsa
    public List<EmpleadorTipoRucDto> tipoRuc(String numRuc) {
        ProcedureResult r = proc.callStoreProcedure(PAQUETE, "EMPLEADOR_TIPORUC", List.of(
                ParamProcedure.in("VS_NUM_RUC", numRuc, Types.VARCHAR),
                ParamProcedure.outCursor("VR_DATA", MAPPER),
                ParamProcedure.out("VCODRESULTADO", Types.VARCHAR),
                ParamProcedure.out("VMSGRESULTADO", Types.VARCHAR)));

        String codigo = r.getString("VCODRESULTADO");
        if (ProcCodigo.SIN_REGISTROS.equals(codigo)) {
            return List.of();   // "2" = sin registros: no es un error, el controller responde "No existen registros"
        }
        if (!ProcCodigo.OK.equals(codigo)) {
            throw new ProcedureException(PAQUETE + ".EMPLEADOR_TIPORUC", codigo, r.getString("VMSGRESULTADO"));
        }
        return r.getList("VR_DATA");
    }
}
