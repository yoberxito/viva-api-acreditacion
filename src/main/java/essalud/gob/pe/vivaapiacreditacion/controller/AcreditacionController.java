package essalud.gob.pe.vivaapiacreditacion.controller;

import essalud.gob.pe.vivaapiacreditacion.dto.EstadoAcreditacionDto;
import essalud.gob.pe.vivaapiacreditacion.dto.ResponseDto;
import essalud.gob.pe.vivaapiacreditacion.service.AcreditacionService;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.Parameter;
import io.swagger.v3.oas.annotations.tags.Tag;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import lombok.RequiredArgsConstructor;
import org.springframework.http.ResponseEntity;
import org.springframework.validation.annotation.Validated;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

@Tag(name = "Acreditación", description = "Verificación del estado de acreditación del asegurado (base NETI)")
@Validated   // activa las restricciones de los parámetros; el handler global las devuelve como validación (codResult = 2)
@RestController
@RequestMapping("acreditacion")
@RequiredArgsConstructor
public class AcreditacionController {

    private final AcreditacionService acreditacionService;

    // required = false: si vienen vacíos o nulos, el mensaje lo da el procedure; aquí solo se rechaza formato basura
    @Operation(summary = "Verifica la acreditación de un asegurado",
               description = "Devuelve un estado por vínculo laboral, o uno solo si se envía el RUC. Los errores de validación responden 200 con codResult = 2.")
    @GetMapping("verificar")
    public ResponseEntity<ResponseDto<List<EstadoAcreditacionDto>>> verificar(
            @Parameter(description = "Tipo de documento del asegurado", example = "01")
            @Size(max = 10, message = "El tipo de documento no debe exceder 10 caracteres")
            @Pattern(regexp = "^[A-Za-z0-9]*$", message = "El tipo de documento solo admite letras y números")
            @RequestParam(required = false) String tipDoc,

            @Parameter(description = "Número de documento", example = "12345678")
            @Size(max = 15, message = "El número de documento no debe exceder 15 caracteres")
            @Pattern(regexp = "^[A-Za-z0-9]*$", message = "El número de documento solo admite letras y números")
            @RequestParam(required = false) String numDoc,

            @Parameter(description = "RUC del empleador (opcional)", example = "20100070970")
            @Pattern(regexp = "^(\\d{11})?$", message = "El RUC debe tener 11 dígitos")
            @RequestParam(required = false) String ruc) {
        return ResponseEntity.ok(ResponseDto.ok(acreditacionService.verificar(tipDoc, numDoc, ruc)));
    }
}
