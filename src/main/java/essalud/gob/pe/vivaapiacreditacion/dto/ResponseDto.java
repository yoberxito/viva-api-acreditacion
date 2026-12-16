package essalud.gob.pe.vivaapiacreditacion.dto;

import essalud.gob.pe.vivaapiacreditacion.common.constants.ResponseType;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.io.Serial;
import java.io.Serializable;

/** Envoltorio estándar de respuesta (viene de viva-api). */
@Data
@Builder
@AllArgsConstructor
@NoArgsConstructor
public class ResponseDto<T> implements Serializable {

    @Serial
    private static final long serialVersionUID = 1L;

    private String message;
    private T data;
    @Builder.Default
    private int codResult = ResponseType.SUCCESS;

    public static <T> ResponseDto<T> ok(T data) {
        return ResponseDto.<T>builder().data(data).codResult(ResponseType.SUCCESS).build();
    }

    public static <T> ResponseDto<T> ok(T data, String message) {
        return ResponseDto.<T>builder().data(data).message(message).codResult(ResponseType.SUCCESS).build();
    }

    public static <T> ResponseDto<T> validation(String message) {
        return ResponseDto.<T>builder().message(message).codResult(ResponseType.VALIDATION).build();
    }

    public static <T> ResponseDto<T> error(String message) {
        return ResponseDto.<T>builder().message(message).codResult(ResponseType.ERROR).build();
    }
}
