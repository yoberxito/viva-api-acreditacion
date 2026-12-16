package essalud.gob.pe.vivaapiacreditacion.service;

import essalud.gob.pe.vivaapiacreditacion.dto.EmpleadorTipoRucDto;

import java.util.List;

public interface EmpleadorService {
    List<EmpleadorTipoRucDto> tipoRuc(String numRuc);
}
