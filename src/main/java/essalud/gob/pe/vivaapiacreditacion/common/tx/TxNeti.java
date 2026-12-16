package essalud.gob.pe.vivaapiacreditacion.common.tx;

import essalud.gob.pe.vivaapiacreditacion.common.constants.DbBeans;
import org.springframework.core.annotation.AliasFor;
import org.springframework.transaction.annotation.Transactional;

import java.lang.annotation.Documented;
import java.lang.annotation.ElementType;
import java.lang.annotation.Retention;
import java.lang.annotation.RetentionPolicy;
import java.lang.annotation.Target;

/** Transacción sobre la base NETI. Equivale a @Transactional("netiTransactionManager"). */
@Target({ElementType.METHOD, ElementType.TYPE})
@Retention(RetentionPolicy.RUNTIME)
@Documented
@Transactional(transactionManager = DbBeans.NETI_TX)
public @interface TxNeti {
    @AliasFor(annotation = Transactional.class, attribute = "readOnly")
    boolean readOnly() default false;

    @AliasFor(annotation = Transactional.class, attribute = "timeout")
    int timeout() default -1;
}
