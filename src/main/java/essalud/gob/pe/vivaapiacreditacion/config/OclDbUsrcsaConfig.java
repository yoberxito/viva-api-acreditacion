package essalud.gob.pe.vivaapiacreditacion.config;

import com.zaxxer.hikari.HikariDataSource;
import essalud.gob.pe.vivaapiacreditacion.common.constants.DbBeans;
import essalud.gob.pe.vivaapiacreditacion.common.jdbc.JdbcProcedureUtils;
import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.jdbc.datasource.DataSourceTransactionManager;
import org.springframework.transaction.PlatformTransactionManager;

import javax.sql.DataSource;

/**
 * Base de datos USRCSA, totalmente independiente: su pool, su transaction manager y su JdbcProcedureUtils.
 * Propiedades: spring.datasource.usrcsa.*  |  Transacciones: @TxUsrcsa
 * No hay @Primary: cada inyección debe indicar la base con @Qualifier.
 */
@Configuration
public class OclDbUsrcsaConfig {

    // El tipo de retorno debe ser HikariDataSource para que @ConfigurationProperties enlace sus propiedades
    @Bean(DbBeans.USRCSA_DS)
    @ConfigurationProperties(prefix = "spring.datasource.usrcsa")
    public HikariDataSource usrcsaDataSource() {
        return new HikariDataSource();
    }

    @Bean(DbBeans.USRCSA_TX)
    public PlatformTransactionManager usrcsaTransactionManager(@Qualifier(DbBeans.USRCSA_DS) DataSource ds) {
        return new DataSourceTransactionManager(ds);
    }

    @Bean(DbBeans.USRCSA_PROC)
    public JdbcProcedureUtils usrcsaProcedureUtils(@Qualifier(DbBeans.USRCSA_DS) DataSource ds,
                                                   @Value("${spring.application.name}") String appName) {
        return new JdbcProcedureUtils("usrcsa", ds, appName);
    }
}
