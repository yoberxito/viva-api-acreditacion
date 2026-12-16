package essalud.gob.pe.vivaapiacreditacion.security;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.security.oauth2.jwt.NimbusJwtDecoder;
import org.springframework.stereotype.Service;

import javax.crypto.spec.SecretKeySpec;
import java.nio.charset.StandardCharsets;
import java.util.Base64;

/**
 * Valida el JWT: firma + expiración (exp/nbf). Esta API NO emite tokens ni consulta usuarios;
 * solo comprueba el que viene del emisor (login de viva-api / servidor de identidad).
 * Modo 1: app.security.jwt.secret (HS256)  |  Modo 2: app.security.jwt.jwk-set-uri (RS256).
 */
@Service
public class JwtService {

    private final JwtDecoder decoder;

    public JwtService(@Value("${app.security.jwt.secret:}") String secret,
                      @Value("${app.security.jwt.secret-base64:false}") boolean secretBase64,
                      @Value("${app.security.jwt.jwk-set-uri:}") String jwkSetUri) {
        if (!jwkSetUri.isBlank()) {
            this.decoder = NimbusJwtDecoder.withJwkSetUri(jwkSetUri).build();
        } else if (!secret.isBlank()) {
            byte[] key = secretBase64 ? Base64.getDecoder().decode(secret) : secret.getBytes(StandardCharsets.UTF_8);
            if (key.length < 32) {
                throw new IllegalStateException("app.security.jwt.secret debe tener al menos 32 bytes para HS256");
            }
            this.decoder = NimbusJwtDecoder.withSecretKey(new SecretKeySpec(key, "HmacSHA256"))
                    .macAlgorithm(MacAlgorithm.HS256)
                    .build();
        } else {
            throw new IllegalStateException(
                    "Falta configurar la validación del token: app.security.jwt.secret (JWT_SECRET) o app.security.jwt.jwk-set-uri");
        }
    }

    /** @throws JwtException si la firma es inválida, el token está vencido o mal formado */
    public Jwt validar(String token) {
        return decoder.decode(token);
    }
}
