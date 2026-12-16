package essalud.gob.pe.vivaapiacreditacion.dao;

import essalud.gob.pe.vivaapiacreditacion.dto.ResultadoAcreditacion;

public interface AcreditacionDao {
    ResultadoAcreditacion verificar(String tipDoc, String numDoc, String ruc, String ddjjJson);
}
