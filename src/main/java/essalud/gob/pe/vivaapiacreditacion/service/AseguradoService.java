package essalud.gob.pe.vivaapiacreditacion.service;

import essalud.gob.pe.vivaapiacreditacion.dto.ListaEmpresasDto;
import essalud.gob.pe.vivaapiacreditacion.dto.ModificarAseguradoRequest;

import java.util.List;
import java.util.Map;

public interface AseguradoService {

    List<Map<String, Object>> buscar(String tipoDocumento, String nroDocumento);

    List<Map<String, Object>> buscarTitular(String nroDocumento);

    List<Map<String, Object>> tipoSeguro(String tipoDocumento, String nroDocumento);

    List<Map<String, Object>> derechoHabientes(String tipoDocumento, String nroDocumento);

    List<Map<String, Object>> empleadores(String tipoDocumento, String nroDocumento, String fechaPeriodo);

    List<Map<String, Object>> titulares(String tipoDocumento, String nroDocumento);

    ListaEmpresasDto empresasCsEps(String nroDocumento);

    List<Map<String, Object>> segCiudadano(Integer idTipoDocumento, String numeroDocumento);

    void modificar(String tipoDocumento, String nroDocumento, ModificarAseguradoRequest request);
}
