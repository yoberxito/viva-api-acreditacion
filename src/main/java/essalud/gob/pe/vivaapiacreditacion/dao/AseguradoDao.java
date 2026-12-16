package essalud.gob.pe.vivaapiacreditacion.dao;

import essalud.gob.pe.vivaapiacreditacion.dto.ListaEmpresasDto;

import java.util.List;
import java.util.Map;

/** Todas las consultas devuelven lista vacía cuando el procedure responde "2" (sin registros). */
public interface AseguradoDao {

    List<Map<String, Object>> buscar(String tipoDocumento, String nroDocumento);

    List<Map<String, Object>> buscarTitular(String nroDocumento);

    List<Map<String, Object>> tipoSeguro(String tipoDocumento, String nroDocumento);

    List<Map<String, Object>> derechoHabientes(String tipoDocumento, String nroDocumento);

    List<Map<String, Object>> empleadores(String tipoDocumento, String nroDocumento, String fechaPeriodo);

    List<Map<String, Object>> titulares(String tipoDocumento, String nroDocumento);

    ListaEmpresasDto empresasCsEps(String nroDocumento);

    List<Map<String, Object>> segCiudadano(Integer idTipoDocumento, String numeroDocumento);

    /** @throws essalud.gob.pe.vivaapiacreditacion.common.exception.NegocioException si no existe el asegurado */
    void modificarDatos(String tipoDocumento, String nroDocumento, String apellidoPaterno,
                        String apellidoMaterno, String primerNombre, String segundoNombre,
                        String codEstadoCivil);
}
