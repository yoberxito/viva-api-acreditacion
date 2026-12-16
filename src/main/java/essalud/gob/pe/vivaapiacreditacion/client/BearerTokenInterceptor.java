package essalud.gob.pe.vivaapiacreditacion.client;

import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpRequest;
import org.springframework.http.client.ClientHttpRequestExecution;
import org.springframework.http.client.ClientHttpRequestInterceptor;
import org.springframework.http.client.ClientHttpResponse;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;

import java.io.IOException;

/**
 * Interceptor SALIENTE: toma el JWT del usuario del request actual (guardado por JwtAuthenticationFilter en
 * credentials) y lo agrega como "Authorization: Bearer ..." a cada llamada a otra API. Es el equivalente Java
 * del HttpInterceptor de Angular. No pisa un Authorization que ya venga puesto.
 */
public class BearerTokenInterceptor implements ClientHttpRequestInterceptor {

    @Override
    public ClientHttpResponse intercept(HttpRequest request, byte[] body, ClientHttpRequestExecution execution) throws IOException {
        if (!request.getHeaders().containsHeader(HttpHeaders.AUTHORIZATION)) {
            Authentication auth = SecurityContextHolder.getContext().getAuthentication();
            if (auth != null && auth.getCredentials() instanceof String token && !token.isBlank()) {
                request.getHeaders().setBearerAuth(token);
            }
        }
        return execution.execute(request, body);
    }
}
