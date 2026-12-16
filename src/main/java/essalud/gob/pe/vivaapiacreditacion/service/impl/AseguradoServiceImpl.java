package essalud.gob.pe.vivaapiacreditacion.service.impl;

import essalud.gob.pe.vivaapiacreditacion.common.exception.NegocioException;
import essalud.gob.pe.vivaapiacreditacion.dao.AseguradoDao;
import essalud.gob.pe.vivaapiacreditacion.dto.ListaEmpresasDto;
import essalud.gob.pe.vivaapiacreditacion.dto.ModificarAseguradoRequest;
import essalud.gob.pe.vivaapiacreditacion.service.AseguradoService;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;

import java.util.List;
import java.util.Map;

@Service
@RequiredArgsConstructor
public class AseguradoServiceImpl implements AseguradoService {

    /** Tamaño de la columna DGATSNO (segundo nombre) en VM_ASEGURADO, según el código anterior. */
    private static final int MAX_SEGUNDO_NOMBRE = 10;

    private final AseguradoDao aseguradoDao;

    @Override
    public List<Map<String, Object>> buscar(String tipoDocumento, String nroDocumento) {
        return aseguradoDao.buscar(requerido(tipoDocumento, "El tipo de documento"),
                requerido(nroDocumento, "El número de documento"));
    }

    @Override
    public List<Map<String, Object>> buscarTitular(String nroDocumento) {
        return aseguradoDao.buscarTitular(requerido(nroDocumento, "El número de documento"));
    }

    @Override
    public List<Map<String, Object>> tipoSeguro(String tipoDocumento, String nroDocumento) {
        return aseguradoDao.tipoSeguro(requerido(tipoDocumento, "El tipo de documento"),
                requerido(nroDocumento, "El número de documento"));
    }

    @Override
    public List<Map<String, Object>> derechoHabientes(String tipoDocumento, String nroDocumento) {
        return aseguradoDao.derechoHabientes(requerido(tipoDocumento, "El tipo de documento"),
                requerido(nroDocumento, "El número de documento"));
    }

    @Override
    public List<Map<String, Object>> empleadores(String tipoDocumento, String nroDocumento, String fechaPeriodo) {
        return aseguradoDao.empleadores(requerido(tipoDocumento, "El tipo de documento"),
                requerido(nroDocumento, "El número de documento"),
                fechaPeriodo == null ? null : fechaPeriodo.trim());
    }

    @Override
    public List<Map<String, Object>> titulares(String tipoDocumento, String nroDocumento) {
        return aseguradoDao.titulares(requerido(tipoDocumento, "El tipo de documento"),
                requerido(nroDocumento, "El número de documento"));
    }

    @Override
    public ListaEmpresasDto empresasCsEps(String nroDocumento) {
        return aseguradoDao.empresasCsEps(requerido(nroDocumento, "El número de documento"));
    }

    @Override
    public List<Map<String, Object>> segCiudadano(Integer idTipoDocumento, String numeroDocumento) {
        if (idTipoDocumento == null) {
            throw new NegocioException("El tipo de documento no debe ser nulo");
        }
        return aseguradoDao.segCiudadano(idTipoDocumento, requerido(numeroDocumento, "El número de documento"));
    }

    @Override
    public void modificar(String tipoDocumento, String nroDocumento, ModificarAseguradoRequest request) {
        if (request == null) {
            throw new NegocioException("Los datos del asegurado no deben ser nulos");
        }
        String tipo = requerido(tipoDocumento, "El tipo de documento");
        String nro = requerido(nroDocumento, "El número de documento");
        String nombres = requerido(request.nombres(), "Los nombres");
        String apellidoPaterno = requerido(request.apellidoPaterno(), "El apellido paterno");

        // "JUAN CARLOS ALBERTO" -> primer nombre "JUAN", segundo nombre "CARLOS ALBERTO" (tope de la columna)
        String[] partes = nombres.split("\\s+", 2);
        String primerNombre = partes[0];
        String segundoNombre = partes.length > 1 ? partes[1] : null;
        if (segundoNombre != null && segundoNombre.length() > MAX_SEGUNDO_NOMBRE) {
            segundoNombre = segundoNombre.substring(0, MAX_SEGUNDO_NOMBRE);
        }

        aseguradoDao.modificarDatos(tipo, nro, apellidoPaterno,
                vacioANulo(request.apellidoMaterno()), primerNombre, segundoNombre,
                vacioANulo(request.codEstadoCivil()));
    }

    private static String requerido(String valor, String etiqueta) {
        if (valor == null || valor.isBlank()) {
            throw new NegocioException(etiqueta + " no debe ser nulo");   // -> HTTP 200, codResult = 2
        }
        return valor.trim();
    }

    private static String vacioANulo(String valor) {
        return valor == null || valor.isBlank() ? null : valor.trim();
    }
}
