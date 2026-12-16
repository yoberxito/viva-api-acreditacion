package essalud.gob.pe.vivaapiacreditacion.config;

import org.springframework.context.annotation.Configuration;
import org.springframework.transaction.annotation.EnableTransactionManagement;

/**
 * Activa @Transactional. Con dos bases y sin @Primary, Spring Boot no arma un transaction manager por defecto,
 * así que se habilita explícitamente y cada método elige el suyo con @TxUsrcsa / @TxNeti.
 */
@Configuration
@EnableTransactionManagement(proxyTargetClass = true)
public class TransaccionesConfig {
}
