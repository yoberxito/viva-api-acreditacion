package essalud.gob.pe.vivaapiacreditacion.service.impl;

import com.fasterxml.jackson.databind.ObjectMapper;
import essalud.gob.pe.vivaapiacreditacion.client.DeclaracionPagoClient;
import essalud.gob.pe.vivaapiacreditacion.dao.AcreditacionDao;
import essalud.gob.pe.vivaapiacreditacion.dto.DeclaracionPagoDto;
import essalud.gob.pe.vivaapiacreditacion.dto.EstadoAcreditacionDto;
import essalud.gob.pe.vivaapiacreditacion.dto.ResultadoAcreditacion;
import essalud.gob.pe.vivaapiacreditacion.service.AcreditacionService;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;

import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

@Slf4j
@Service
@RequiredArgsConstructor
public class AcreditacionServiceImpl implements AcreditacionService {

    /** Mismo código que el Java original (Constant.TRIBU_PESQ_DEP). */
    private static final String TRIBU_PESQ_DEP = "052308";
    private static final DateTimeFormatter FMT_PERIODO = DateTimeFormatter.ofPattern("yyyyMM");

    private final AcreditacionDao acreditacionDao;
    private final DeclaracionPagoClient declaracionPagoClient;
    private final ObjectMapper objectMapper;

    @Override
    public List<EstadoAcreditacionDto> verificar(String tipDoc, String numDoc, String ruc) {

        // ============ PASO 1: sin JSON. Devuelve estados + RUCs pendientes ============
        ResultadoAcreditacion paso1 = acreditacionDao.verificar(tipDoc, numDoc, ruc, null);

        // Si no hay tipo AAA, no se requiere consultar la API DDJJ (una sola llamada al SP)
        List<String> rucsPendientes = paso1.rucsDdjj() == null
                ? Collections.emptyList()
                : paso1.rucsDdjj();

        if (rucsPendientes.isEmpty()) {
            return paso1.estados();
        }

        // ============ PASO 2: consultar API DDJJ y volver a invocar el SP ============
        try {
            String ddjjJson = construirJsonDdjj(rucsPendientes);
            ResultadoAcreditacion paso2 = acreditacionDao.verificar(tipDoc, numDoc, ruc, ddjjJson);
            return paso2.estados();
        } catch (Exception e) {
            // Mismo comportamiento que el Java original: si la API falla,
            // DeclarionPagoCliente devuelve lista vacía y el resultado queda sin acreditar.
            log.error("Error en paso 2 (DDJJ) para tipDoc={} numDoc={}: {}",
                    tipDoc, numDoc, e.getMessage(), e);
            return paso1.estados();
        }
    }

    /**
     * Une los DDJJ de todos los RUC pendientes en un único JSON [] para el SP.
     * Rangos idénticos a los que usa el procedure: [hoy - 6 meses, hoy].
     */
    private String construirJsonDdjj(List<String> rucs) throws Exception {
        LocalDate hoy = LocalDate.now();
        String perIni = hoy.minusMonths(6).format(FMT_PERIODO);
        String perFin = hoy.format(FMT_PERIODO);

        List<DeclaracionPagoDto> todos = new ArrayList<>();
        for (String ruc : rucs) {
            List<DeclaracionPagoDto> lista =
                    declaracionPagoClient.consultaEstadoDDJJ(ruc, perIni, perFin, TRIBU_PESQ_DEP);
            if (lista != null && !lista.isEmpty()) {
                todos.addAll(lista);
            }
        }
        return objectMapper.writeValueAsString(todos);
    }
}