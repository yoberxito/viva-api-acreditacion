package essalud.gob.pe.vivaapiacreditacion.service.impl;

import essalud.gob.pe.vivaapiacreditacion.common.exception.NegocioException;
import essalud.gob.pe.vivaapiacreditacion.dao.EmpleadorDao;
import essalud.gob.pe.vivaapiacreditacion.dto.EmpleadorTipoRucDto;
import essalud.gob.pe.vivaapiacreditacion.service.EmpleadorService;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;

import java.util.List;

@Service
@RequiredArgsConstructor
public class EmpleadorServiceImpl implements EmpleadorService {

    private final EmpleadorDao empleadorDao;

    @Override
    public List<EmpleadorTipoRucDto> tipoRuc(String numRuc) {
        if (numRuc == null || numRuc.isBlank()) {
            throw new NegocioException("El RUC no debe ser nulo");   // -> HTTP 200, codResult = 2
        }
        return empleadorDao.tipoRuc(numRuc.trim());
    }
}
