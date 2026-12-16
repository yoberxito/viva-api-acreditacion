package essalud.gob.pe.vivaapiacreditacion.common.logging;

import java.util.regex.Pattern;

/** Evita escribir DNI / RUC completos en los logs. */
public final class Enmascarar {
    private static final Pattern NUMEROS_LARGOS = Pattern.compile("\\d{4,}");

    private Enmascarar() {}

    /** "/empleador/tipo-ruc/20100070970" -> "/empleador/tipo-ruc/***" (no se incluye el query string). */
    public static String ruta(String ruta) {
        return ruta == null ? "-" : NUMEROS_LARGOS.matcher(ruta).replaceAll("***");
    }
}
