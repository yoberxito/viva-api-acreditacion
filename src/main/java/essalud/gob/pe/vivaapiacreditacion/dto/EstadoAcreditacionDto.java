package essalud.gob.pe.vivaapiacreditacion.dto;

import lombok.Data;

@Data
public class EstadoAcreditacionDto {
    private String ruc;
    private boolean acreditado;
    private String indMultiplicidad;
    private String tributo;
    private String tipoAcreditacion;
    private String tipoAtencion;
}
