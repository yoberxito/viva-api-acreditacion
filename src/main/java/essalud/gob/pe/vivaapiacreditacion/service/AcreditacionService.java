package essalud.gob.pe.vivaapiacreditacion.service;

import essalud.gob.pe.vivaapiacreditacion.dto.EstadoAcreditacionDto;

import java.util.List;

public interface AcreditacionService {
    List<EstadoAcreditacionDto> verificar(String tipDoc, String numDoc, String ruc);
}
