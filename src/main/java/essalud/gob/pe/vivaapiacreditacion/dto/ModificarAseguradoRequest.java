package essalud.gob.pe.vivaapiacreditacion.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;

/**
 * Datos a actualizar del asegurado. Los topes de longitud son una defensa general:
 * ajustarlos al tamaño real de las columnas de VM_ASEGURADO (DGATAPA, DGATAMA, ...).
 */
public record ModificarAseguradoRequest(
        @NotBlank(message = "Los nombres no deben ser nulos")
        @Size(max = 100, message = "Los nombres no deben exceder 100 caracteres")
        String nombres,

        @NotBlank(message = "El apellido paterno no debe ser nulo")
        @Size(max = 60, message = "El apellido paterno no debe exceder 60 caracteres")
        String apellidoPaterno,

        @Size(max = 60, message = "El apellido materno no debe exceder 60 caracteres")
        String apellidoMaterno,

        @Pattern(regexp = "^[A-Za-z0-9]*$", message = "El código de estado civil solo admite letras y números")
        String codEstadoCivil) {
}
