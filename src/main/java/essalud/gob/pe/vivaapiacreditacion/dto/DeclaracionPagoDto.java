package essalud.gob.pe.vivaapiacreditacion.dto;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import com.fasterxml.jackson.annotation.JsonProperty;

import java.math.BigDecimal;

/**
 * Respuesta de la API externa de DDJJ (api-ddjj-neti/declaration).
 * Los nombres de los @JsonProperty deben coincidir con los PATH del JSON_TABLE
 * del procedure PKG_ACREDITACION.SP_VERIFICAR_ACREDITACION:
 *
 *   $.declaredPeriod          -> periodo
 *   $.tributeCode             -> tributo
 *   $.submissionDate          -> fec (se toma SUBSTR(1,10) => 'YYYY-MM-DD')
 *   $.amountToPay             -> mto_pagar
 *   $.paidAmount              -> mto_pagado
 *   $.rejectedCheckIndicator  -> cheque
 *
 * Si la API devuelve campos extra, @JsonIgnoreProperties(ignoreUnknown = true)
 * evita que Jackson falle.
 */
@JsonIgnoreProperties(ignoreUnknown = true)
public record DeclaracionPagoDto(

        @JsonProperty("declaredPeriod")
        String periodo,                       // 'YYYYMM'

        @JsonProperty("tributeCode")
        String tributo,                       // '052308', etc.

        @JsonProperty("submissionDate")
        String fechaPresentacion,             // ISO 'yyyy-MM-ddTHH:mm:ss' o 'yyyy-MM-dd'

        @JsonProperty("amountToPay")
        BigDecimal mtoAPagar,

        @JsonProperty("paidAmount")
        BigDecimal mtoPagado,

        @JsonProperty("rejectedCheckIndicator")
        String indChequeRechazado             // null / '' / 'S' / 'N'
) {}