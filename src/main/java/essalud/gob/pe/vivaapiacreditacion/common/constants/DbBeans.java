package essalud.gob.pe.vivaapiacreditacion.common.constants;

/** Nombres de beans por base de datos (para usar en @Qualifier y en @Transactional). */
public abstract class DbBeans {
    // usrcsa
    public static final String USRCSA_DS = "usrcsaDataSource";
    public static final String USRCSA_TX = "usrcsaTransactionManager";
    public static final String USRCSA_PROC = "usrcsaProcedureUtils";

    // neti
    public static final String NETI_DS = "netiDataSource";
    public static final String NETI_TX = "netiTransactionManager";
    public static final String NETI_PROC = "netiProcedureUtils";
}
