package essalud.gob.pe.vivaapiacreditacion.client;

import essalud.gob.pe.vivaapiacreditacion.dto.DeclaracionPagoDto;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.http.client.JdkClientHttpRequestFactory;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestClient;

import java.time.Duration;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;

/**
 * Cliente de la API externa de DDJJ.
 * Base URL: http://10.0.12.14:8080/api-ddjj-neti
 * Endpoint: GET /declaration?ruc=&startPeriod=&endPeriod=&taxCode=
 *
 * Comportamiento ante error: devuelve lista vacía (igual que DeclarionPagoCliente
 * del proyecto sgcis-acreditacion-essalud), para que el Service pueda hacer el
 * fallback sin abortar el flujo de acreditación.
 */
@Slf4j
@Component
public class DeclaracionPagoClient {

    private final RestClient restClient;

    public DeclaracionPagoClient(@Qualifier("apiDdjjRestClient") RestClient restClient) {
        this.restClient = restClient;
    }

    public List<DeclaracionPagoDto> consultaEstadoDDJJ(String ruc,
                                                       String periodoInicial,
                                                       String periodoFinal,
                                                       String tributo) {
        try {
            DeclaracionPagoDto[] response = restClient.get()
                    .uri(uri -> uri
                            .path("/declaration")
                            .queryParam("ruc", ruc)
                            .queryParam("startPeriod", periodoInicial)
                            .queryParam("endPeriod", periodoFinal)
                            .queryParam("taxCode", tributo)
                            .build())
                    .retrieve()
                    .body(DeclaracionPagoDto[].class);

            return response == null ? Collections.emptyList() : Arrays.asList(response);

        } catch (Exception e) {
            log.error("Error al consultar DDJJ para RUC={} entre {} y {} (tributo={}). Motivo: {}",
                    ruc, periodoInicial, periodoFinal, tributo, e.getMessage());
            return Collections.emptyList();
        }
    }
}