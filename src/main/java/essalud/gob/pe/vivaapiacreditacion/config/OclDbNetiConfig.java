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
 * Base de datos NETI, totalmente independiente: su pool, su transaction manager y su JdbcProcedureUtils.
 * Propiedades: spring.datasource.neti.*  |  Transacciones: @TxNeti
 */
@Configuration
public class OclDbNetiConfig {

    @Bean(DbBeans.NETI_DS)
    @ConfigurationProperties(prefix = "spring.datasource.neti")
    public HikariDataSource netiDataSource() {
        return new HikariDataSource();
    }

    @Bean(DbBeans.NETI_TX)
    public PlatformTransactionManager netiTransactionManager(@Qualifier(DbBeans.NETI_DS) DataSource ds) {
        return new DataSourceTransactionManager(ds);
    }

    @Bean(DbBeans.NETI_PROC)
    public JdbcProcedureUtils netiProcedureUtils(@Qualifier(DbBeans.NETI_DS) DataSource ds,
                                                 @Value("${spring.application.name}") String appName) {
        return new JdbcProcedureUtils("neti", ds, appName);
    }
}
