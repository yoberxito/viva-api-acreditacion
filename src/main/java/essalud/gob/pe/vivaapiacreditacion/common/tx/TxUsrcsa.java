package essalud.gob.pe.vivaapiacreditacion.common.tx;

import essalud.gob.pe.vivaapiacreditacion.common.constants.DbBeans;
import org.springframework.core.annotation.AliasFor;
import org.springframework.transaction.annotation.Transactional;

import java.lang.annotation.Documented;
import java.lang.annotation.ElementType;
import java.lang.annotation.Retention;
import java.lang.annotation.RetentionPolicy;
import java.lang.annotation.Target;

/**
 * Transacción sobre la base USRCSA. Equivale a @Transactional("usrcsaTransactionManager").
 * Si el método lanza RuntimeException (NegocioException, ProcedureException...) se hace rollback.
 * Una transacción cubre UNA sola base: no hay transacción distribuida entre usrcsa y neti.
 */
@Target({ElementType.METHOD, ElementType.TYPE})
@Retention(RetentionPolicy.RUNTIME)
@Documented
@Transactional(transactionManager = DbBeans.USRCSA_TX)
public @interface TxUsrcsa {
    @AliasFor(annotation = Transactional.class, attribute = "readOnly")
    boolean readOnly() default false;

    @AliasFor(annotation = Transactional.class, attribute = "timeout")
    int timeout() default -1;
}
