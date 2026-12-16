package essalud.gob.pe.vivaapiacreditacion.dto;

import java.util.List;
import java.util.Map;

/** Respuesta de GET_LIST_ENTIDADES_CS_EPS. Los nombres de campo se mantienen como en el API anterior (empresas / empresaEps). */
public record ListaEmpresasDto(List<Map<String, Object>> empresas,
                               List<Map<String, Object>> empresaEps) {
}
