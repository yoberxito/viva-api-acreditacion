package essalud.gob.pe.vivaapiacreditacion.dto;

import java.util.List;

/** Salida de PKG_ACREDITACION.SP_VERIFICAR_ACREDITACION. */
public record ResultadoAcreditacion(List<EstadoAcreditacionDto> estados, List<String> rucsDdjj) {}
