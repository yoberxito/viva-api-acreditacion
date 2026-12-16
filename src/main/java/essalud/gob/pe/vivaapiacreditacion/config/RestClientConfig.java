package essalud.gob.pe.vivaapiacreditacion.config;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.http.client.ClientHttpRequestFactoryBuilder;
import org.springframework.boot.http.client.HttpClientSettings; // <-- Nueva clase
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.client.ClientHttpRequestFactory;
import org.springframework.web.client.RestClient;

import java.time.Duration;

@Configuration
public class RestClientConfig {

    @Bean("apiDdjjRestClient")
    public RestClient apiDdjjRestClient(
            RestClient.Builder builder,
            @Value("${api.ddjj.base-url}") String baseUrl,
            @Value("${api.ddjj.connect-timeout:5s}") Duration connectTimeout,
            @Value("${api.ddjj.read-timeout:15s}") Duration readTimeout) {

        // 1. Usamos HttpClientSettings en lugar de ClientHttpRequestFactorySettings
        HttpClientSettings settings = HttpClientSettings.defaults()
                .withConnectTimeout(connectTimeout)
                .withReadTimeout(readTimeout);

        // 2. ClientHttpRequestFactoryBuilder se mantiene igual
        ClientHttpRequestFactory factory =
                ClientHttpRequestFactoryBuilder.detect().build(settings);

        // 3. Construimos el RestClient
        return builder
                .baseUrl(baseUrl)
                .requestFactory(factory)
                .build();
    }
}