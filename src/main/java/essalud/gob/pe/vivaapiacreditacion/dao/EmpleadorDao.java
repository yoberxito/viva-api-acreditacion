package essalud.gob.pe.vivaapiacreditacion.dao;

import essalud.gob.pe.vivaapiacreditacion.dto.EmpleadorTipoRucDto;

import java.util.List;

public interface EmpleadorDao {
    List<EmpleadorTipoRucDto> tipoRuc(String numRuc);
}
