-- =====================================================================
--  NETI.PKG_ACREDITACION  -  Verificación de acreditación EsSalud
--  Migración completa del proyecto Java sgcis-acreditacion-essalud
--
--  Reemplaza: AcreditacionServiceImpl, ProcesarAcrediServiceImpl,
--             AbstractEvaluadorAcreditacion, Acreditacion001/AAA/BBB/CCC/DDD,
--             AfiliacionHelper (reglas), ConsultarNetiDaoImpl + QueryNeti.
--
--  Requisitos:
--   * Oracle 12.1.0.2+ (JSON_TABLE).
--   * SELECT directo (no por rol) del owner NETI sobre: T6129PERSONA, T6137VINLAB,
--     T6105EMPL, T6128PERLAB, T6131PRESTADOR, T6134REG_PREST, T6282DJCTAIND.
--   * Solo para tipo AAA (trabajador pesquero dependiente): la DDJJ se consulta a la
--     API http://10.0.12.14:8080/api-ddjj-neti/declaration con UTL_HTTP.
--     Necesita el ACL de red del punto 0. Si la API falla, se comporta como el Java
--     (lista vacía => el mes no cuenta como pagado).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0. (Ejecutar como SYS/DBA, una sola vez) ACL para llamar a la API DDJJ
-- ---------------------------------------------------------------------
/*
BEGIN
  DBMS_NETWORK_ACL_ADMIN.APPEND_HOST_ACE(
    host       => '10.0.12.14',
    lower_port => 8080,
    upper_port => 8080,
    ace        => xs$ace_type(privilege_list => xs$name_list('http'),
                              principal_name => 'NETI',
                              principal_type => xs_acl.ptype_db));
END;
/
*/

-- ---------------------------------------------------------------------
-- 1. Tipos (solo se usan en el procedure de detalle SP_LISTAR_ACREDITACION)
-- ---------------------------------------------------------------------
CREATE OR REPLACE TYPE NETI.T_ESTADO_ACRED AS OBJECT (
  RUC                  VARCHAR2(30),
  ACREDITADO           NUMBER(1),        -- 1 = acreditado, 0 = no
  MULTIPLICIDAD        VARCHAR2(2),      -- 'SI' / 'NO' / NULL
  TIPO_ATENCION        NUMBER,           -- 1 = Capa Simple y Compleja, 2 = Capa Compleja
  TRIBUTO              NUMBER,           -- 52100, 52308, 52402, 52405
  TIPO_ACREDITACION    NUMBER,           -- 1, 15, 16, 17, 18
  DESC_TIPO_ATENCION   VARCHAR2(100),
  DESC_TRIBUTO         VARCHAR2(100),
  DESC_TIPO_ACREDITA   VARCHAR2(200)
);
/
CREATE OR REPLACE TYPE NETI.T_LST_ESTADO_ACRED AS TABLE OF NETI.T_ESTADO_ACRED;
/

-- ---------------------------------------------------------------------
-- 2. Especificación
-- ---------------------------------------------------------------------
CREATE OR REPLACE PACKAGE NETI.PKG_ACREDITACION AS

    /*
      SP_VERIFICAR_ACREDITACION  (firma original + P_RUC como IN OUT)
        P_PERIODO     : mes de referencia YYYYMM (normalmente el mes actual).
                        Equivale al "LocalDate.now()" del Java.
        P_RUC         : IN  -> si viene con valor, se evalúa solo ese empleador.
                        OUT -> RUC del vínculo devuelto. Si entra NULL y hay varios
                               vínculos, devuelve el primero acreditado (o el primero
                               evaluado si ninguno acredita).
        P_TIPO_ATENCION     : 1 = Capa Simple y Compleja | 2 = Capa Compleja
        P_TRIBUTO           : 52100 | 52308 | 52402 | 52405
        P_TIPO_ACREDITACION : 1 Regular | 16 Pesquero Dep. | 15 Pescador/Procesador Art.
                              | 17 Regular Pensionista | 18 Pensionista Pesquero
        P_RESULTADO         : 1 = acreditado | 0 = no acreditado / dato inválido | -1 = error
        P_MENSAJE           : detalle
    */
    PROCEDURE SP_VERIFICAR_ACREDITACION (
        P_TIPO_DOCUMENTO       IN     VARCHAR2,
        P_NUM_DOCUMENTO        IN     VARCHAR2,
        P_PERIODO              IN     VARCHAR2,
        P_RUC                  IN OUT VARCHAR2,
        P_TIPO_ATENCION        OUT    NUMBER,
        P_TRIBUTO              OUT    NUMBER,
        P_TIPO_ACREDITACION    OUT    NUMBER,
        P_RESULTADO            OUT    NUMBER,
        P_MENSAJE              OUT    VARCHAR2
    );

    /*
      SP_LISTAR_ACREDITACION: igual que el endpoint Java (devuelve un registro por
      vínculo laboral, o uno solo si se envía P_RUC).
    */
    PROCEDURE SP_LISTAR_ACREDITACION (
        P_TIPO_DOCUMENTO       IN  VARCHAR2,
        P_NUM_DOCUMENTO        IN  VARCHAR2,
        P_PERIODO              IN  VARCHAR2,
        P_RUC                  IN  VARCHAR2 DEFAULT NULL,
        O_CURSOR               OUT SYS_REFCURSOR,
        P_RESULTADO            OUT NUMBER,
        P_MENSAJE              OUT VARCHAR2
    );

END PKG_ACREDITACION;
/


-- ---------------------------------------------------------------------
-- 3. Cuerpo
-- ---------------------------------------------------------------------
CREATE OR REPLACE PACKAGE BODY NETI.PKG_ACREDITACION AS

    C_TRIBU_PESQ_DEP CONSTANT VARCHAR2(6)   := '052308';
    C_DDJJ_URL       CONSTANT VARCHAR2(200) := 'http://10.0.12.14:8080/api-ddjj-neti/declaration';
    C_DDJJ_TIMEOUT   CONSTANT PLS_INTEGER   := 30;   -- segundos

    ------------------------------------------------------------------
    -- Tipos privados
    ------------------------------------------------------------------
    TYPE t_cuenta IS RECORD (
        ruc          VARCHAR2(30),
        tributo      VARCHAR2(10),
        per_aporte   VARCHAR2(10),
        dias_sub     NUMBER,
        dias_no_trab NUMBER,
        dias_trab    NUMBER,
        cod_empl     NUMBER,
        sit_prest    VARCHAR2(10),
        tip_prest    VARCHAR2(10),
        mto_base     NUMBER,
        mto_aporte   NUMBER
    );
    TYPE t_tab_cuenta IS TABLE OF t_cuenta INDEX BY PLS_INTEGER;

    TYPE t_hist IS RECORD (
        cod_empl    NUMBER,
        fec_inscrip DATE,
        fec_ini     DATE,
        fec_fin     DATE
    );
    TYPE t_tab_hist IS TABLE OF t_hist INDEX BY PLS_INTEGER;

    TYPE t_ddjj IS RECORD (
        periodo    VARCHAR2(10),
        tributo    VARCHAR2(10),
        fec_pres   DATE,
        mto_pagar  NUMBER,
        mto_pagado NUMBER,
        cheque     VARCHAR2(10)
    );
    TYPE t_tab_ddjj IS TABLE OF t_ddjj INDEX BY PLS_INTEGER;

    TYPE t_neti IS RECORD (
        ruc            VARCHAR2(30),
        cod_empl       NUMBER,
        cod_persona    NUMBER,
        estado         VARCHAR2(10),
        tip_trab       VARCHAR2(10),
        cod_eps        VARCHAR2(20),
        cod_regimen    VARCHAR2(10),
        fec_fin_perlab DATE,
        tipo           VARCHAR2(3),     -- 001 / AAA / BBB / CCC / DDD
        tributo        VARCHAR2(10),
        ind_mult       VARCHAR2(1)
    );

    TYPE t_ctx IS RECORD (
        tip_doc    VARCHAR2(10),
        num_doc    VARCHAR2(30),
        mes_ref    DATE,            -- primer día del mes de referencia
        hoy        DATE,            -- "fecha actual" para vínculos abiertos
        per_ini    VARCHAR2(6),     -- mes_ref - 6 meses
        per_fin    VARCHAR2(6),     -- mes_ref
        cuentas    t_tab_cuenta,
        cuentas_ok BOOLEAN,
        ddjj       t_tab_ddjj,
        ddjj_ok    BOOLEAN
    );

    TYPE t_res IS RECORD (
        ruc        VARCHAR2(30),
        acreditado PLS_INTEGER,
        mult       VARCHAR2(2),
        tributo    VARCHAR2(6),
        tipo       VARCHAR2(3),
        cod_eps    VARCHAR2(20)
    );
    TYPE t_tab_res IS TABLE OF t_res INDEX BY PLS_INTEGER;

    ------------------------------------------------------------------
    -- Utilitarios
    ------------------------------------------------------------------
    FUNCTION f_dias_mes (p_per IN VARCHAR2) RETURN NUMBER IS
    BEGIN
        RETURN TO_NUMBER(TO_CHAR(LAST_DAY(TO_DATE(TRIM(p_per) || '01', 'YYYYMMDD')), 'DD'));
    END;

    -- Equivale a Constant.TIPO_TRAB_NETI + AfiliacionHelper.obtenerTipoAcredi
    PROCEDURE p_resolver_tipo (
        p_tip_trab IN  VARCHAR2,
        p_regimen  IN  VARCHAR2,
        o_tipo     OUT VARCHAR2,
        o_tributo  OUT VARCHAR2
    ) IS
        v_reg1 VARCHAR2(2);
        v_reg2 VARCHAR2(2);
    BEGIN
        o_tipo    := NULL;
        o_tributo := NULL;
        IF TRIM(p_tip_trab) IS NULL OR TRIM(p_regimen) IS NULL THEN
            RETURN;
        END IF;

        IF p_tip_trab IN ('48','64','65','92','93','94','96','97','34','73') THEN
            v_reg1 := '00'; v_reg2 := NULL; o_tipo := '001'; o_tributo := '052100';
        ELSIF p_tip_trab IN ('19','20','21','22','27','28','29','30','31','32','37','38','56',
                             '67','71','82','83','84','85','86','87','90','91') THEN
            v_reg1 := '00'; v_reg2 := '01'; o_tipo := '001'; o_tributo := '052100';
        ELSIF p_tip_trab = '76' THEN
            v_reg1 := '00'; v_reg2 := NULL; o_tipo := '001'; o_tributo := '052405';
        ELSIF p_tip_trab = '24' THEN
            v_reg1 := '05'; v_reg2 := NULL; o_tipo := 'CCC'; o_tributo := '052402';
        ELSIF p_tip_trab IN ('25','26') THEN
            v_reg1 := '05'; v_reg2 := NULL; o_tipo := 'DDD'; o_tributo := '052402';
        ELSIF p_tip_trab IN ('36','39') THEN
            v_reg1 := '02'; v_reg2 := '03'; o_tipo := 'AAA'; o_tributo := '052308';
        ELSIF p_tip_trab = '66' THEN
            v_reg1 := '00'; v_reg2 := NULL; o_tipo := 'BBB'; o_tributo := '052100';
        ELSE
            RETURN;
        END IF;

        IF p_regimen <> v_reg1 AND (v_reg2 IS NULL OR p_regimen <> v_reg2) THEN
            o_tipo    := NULL;
            o_tributo := NULL;
        END IF;
    END;

    FUNCTION f_num_tipo_acred (p_tipo IN VARCHAR2) RETURN NUMBER IS
    BEGIN
        RETURN CASE p_tipo
                 WHEN '001' THEN 1
                 WHEN 'AAA' THEN 16
                 WHEN 'BBB' THEN 15
                 WHEN 'CCC' THEN 17
                 WHEN 'DDD' THEN 18
                 ELSE NULL
               END;
    END;

    FUNCTION f_desc_tipo_acred (p_tipo IN VARCHAR2) RETURN VARCHAR2 IS
    BEGIN
        RETURN CASE p_tipo
                 WHEN '001' THEN '001-Asegurado Regular.'
                 WHEN 'AAA' THEN '016-Asegurado Pesquero Dependiente.'
                 WHEN 'BBB' THEN '015-Asegurado Pescador y Procesador Artesanal Indepen.'
                 WHEN 'CCC' THEN '017-Asegurado Regular Pensionista.'
                 WHEN 'DDD' THEN '018-Asegurado Pensionista Pesquero Ley N' || UNISTR('\00B0') || ' 30003'
                 ELSE NULL
               END;
    END;

    FUNCTION f_desc_tributo (p_tributo IN VARCHAR2) RETURN VARCHAR2 IS
    BEGIN
        RETURN CASE p_tributo
                 WHEN '052100' THEN '052100-ESSALUD REGULAR'
                 WHEN '052308' THEN '052308-ESSALUD TRAB PESQUEROS'
                 WHEN '052402' THEN '052402-ESSALUD PENSIONISTAS'
                 WHEN '052405' THEN '052405'
                 ELSE NULL
               END;
    END;

    -- ¿El periodo del aporte cae dentro de algún periodo laboral del mismo empleador?
    -- (agregarfechasVinculoLaboralAcuenta + obtenerFechaInicioDeRango)
    FUNCTION f_cuenta_en_vinculo (
        p_cta  IN t_cuenta,
        p_hist IN t_tab_hist,
        p_tipo IN VARCHAR2,
        p_hoy  IN DATE
    ) RETURN VARCHAR2 IS
        v_per    DATE := TO_DATE(TRIM(p_cta.per_aporte) || '01', 'YYYYMMDD');
        v_inicio DATE;
        v_fin    DATE;
    BEGIN
        FOR i IN 1 .. p_hist.COUNT LOOP
            IF p_hist(i).cod_empl = p_cta.cod_empl THEN
                -- solo tipo 001: trabajador del hogar (34) parte desde la inscripción
                IF p_tipo = '001' AND p_cta.tip_prest = '34' THEN
                    v_inicio := TRUNC(p_hist(i).fec_inscrip, 'MM');
                ELSE
                    v_inicio := TRUNC(p_hist(i).fec_ini, 'MM');
                END IF;
                v_fin := NVL(p_hist(i).fec_fin, p_hoy);
                IF v_per >= v_inicio AND v_per < v_fin THEN
                    RETURN '1';
                END IF;
            END IF;
        END LOOP;
        RETURN '0';
    END;

    -- validarAporte + validarReglaAporteMes + esSitPrestNoValido
    -- Nota: en Java las reglas de CCC y DDD (base/aporte > 0 y fecha de presentación)
    -- siempre terminaban devolviendo '1' (indAporte ya era '1'), por eso no hay rama aquí.
    FUNCTION f_validar_aporte (
        p_cta    IN t_cuenta,
        p_valido IN VARCHAR2,
        p_tipo   IN VARCHAR2
    ) RETURN VARCHAR2 IS
        v_dias_mes NUMBER;
        v_ok       BOOLEAN := FALSE;
    BEGIN
        -- el aporte debe estar dentro del vínculo laboral
        IF p_valido <> '1' THEN
            RETURN '0';
        END IF;

        v_dias_mes := f_dias_mes(p_cta.per_aporte);

        IF NVL(p_cta.mto_aporte, 0) = 0 THEN
            -- aporte cero: válido solo si subsidiado o vacaciones el mes completo
            IF p_cta.dias_sub > 0 AND p_cta.dias_sub = v_dias_mes THEN
                v_ok := TRUE;
            END IF;
            IF p_cta.dias_no_trab > 0 AND p_cta.dias_no_trab = v_dias_mes
               AND p_cta.dias_trab <= 0 AND p_cta.dias_sub <= 0 THEN
                v_ok := TRUE;
            END IF;
            IF NOT v_ok THEN
                RETURN '0';
            END IF;
        ELSIF NVL(p_cta.mto_base, 0) = 0 THEN
            RETURN '0';
        END IF;

        -- regla específica AAA: solo tributo pesquero dependiente
        IF p_tipo = 'AAA' AND NVL(p_cta.tributo, 'x') <> C_TRIBU_PESQ_DEP THEN
            RETURN '0';
        END IF;

        -- situación del prestador no válida (SPL / baja por liquidar)
        IF p_cta.sit_prest IN ('14', '15', '18', '19') THEN
            RETURN '0';
        END IF;

        RETURN '1';
    END;

    -- AcreditacionAAA.tienePagosAlDiaEnMesAporte
    FUNCTION f_pago_al_dia (
        p_ddjj    IN t_tab_ddjj,
        p_mes     IN VARCHAR2,
        p_mes_ref IN DATE
    ) RETURN VARCHAR2 IS
        v_ini    DATE := ADD_MONTHS(p_mes_ref, -6);
        v_fin    DATE := p_mes_ref;
        v_pagado NUMBER := 0;
        v_decl   NUMBER := 0;
    BEGIN
        IF p_ddjj.COUNT = 0 THEN
            RETURN '0';
        END IF;

        FOR i IN 1 .. p_ddjj.COUNT LOOP
            IF p_ddjj(i).periodo = p_mes AND p_ddjj(i).tributo = C_TRIBU_PESQ_DEP THEN
                IF NVL(p_ddjj(i).mto_pagar, 0) > 0 THEN
                    v_decl := p_ddjj(i).mto_pagar;
                END IF;
                IF p_ddjj(i).fec_pres >= v_ini AND p_ddjj(i).fec_pres < v_fin THEN
                    IF TRIM(p_ddjj(i).cheque) IS NULL AND NVL(p_ddjj(i).mto_pagado, 0) >= 0 THEN
                        v_pagado := v_pagado + NVL(p_ddjj(i).mto_pagado, 0);
                    END IF;
                END IF;
            END IF;
        END LOOP;

        IF v_pagado = 0 THEN
            RETURN '0';
        END IF;
        RETURN CASE WHEN v_pagado >= v_decl THEN '1' ELSE '0' END;
    END;

    -- estaAcreditadoConLaMismaEmpresa (por tipo)
    FUNCTION f_acredita_misma_empresa (
        p_tipo IN VARCHAR2, p_continuo IN PLS_INTEGER, p_no_continuo IN PLS_INTEGER
    ) RETURN BOOLEAN IS
    BEGIN
        IF p_tipo = '001' THEN
            RETURN (p_continuo >= 3 OR p_no_continuo >= 4);
        ELSIF p_tipo = 'AAA' THEN
            RETURN (p_continuo >= 2 OR p_no_continuo >= 2);
        ELSIF p_tipo = 'BBB' THEN
            RETURN (p_continuo >= 3);
        END IF;
        RETURN (p_continuo >= 1);                    -- CCC, DDD
    END;

    -- esAcreditadoPorMultiplicidad (por tipo)
    FUNCTION f_acredita_multiplicidad (
        p_tipo          IN VARCHAR2,
        p_ya_acreditado IN BOOLEAN,
        p_continuo_dif  IN PLS_INTEGER,
        p_no_continuo   IN PLS_INTEGER             -- noContinuoDifRuc + noContinuoMismoRuc
    ) RETURN BOOLEAN IS
    BEGIN
        IF p_tipo = '001' THEN
            IF p_ya_acreditado THEN RETURN FALSE; END IF;
            RETURN (p_continuo_dif >= 3 OR p_no_continuo >= 4);
        ELSIF p_tipo = 'AAA' THEN
            IF p_ya_acreditado THEN RETURN FALSE; END IF;
            RETURN (p_continuo_dif >= 2 OR p_no_continuo >= 2);
        ELSIF p_tipo = 'BBB' THEN
            RETURN (p_continuo_dif >= 3);          -- BBB no mira si ya estaba acreditado
        ELSIF p_tipo = 'CCC' THEN
            IF p_ya_acreditado THEN RETURN FALSE; END IF;
            RETURN (p_continuo_dif >= 1);
        END IF;
        RETURN FALSE;                               -- DDD no acredita por multiplicidad
    END;

    ------------------------------------------------------------------
    -- API DDJJ (DeclarionPagoCliente.consultaEstadoDDJJ)
    ------------------------------------------------------------------
    FUNCTION f_http_ddjj (
        p_ruc IN VARCHAR2, p_ini IN VARCHAR2, p_fin IN VARCHAR2
    ) RETURN CLOB IS
        v_req  UTL_HTTP.REQ;
        v_resp UTL_HTTP.RESP;
        v_buf  VARCHAR2(4000);
        v_out  CLOB;
        v_url  VARCHAR2(1000);
    BEGIN
        v_url := C_DDJJ_URL
                 || '?ruc='         || UTL_URL.ESCAPE(p_ruc, TRUE)
                 || '&startPeriod=' || UTL_URL.ESCAPE(p_ini, TRUE)
                 || '&endPeriod='   || UTL_URL.ESCAPE(p_fin, TRUE)
                 || '&taxCode='     || C_TRIBU_PESQ_DEP;

        UTL_HTTP.SET_TRANSFER_TIMEOUT(C_DDJJ_TIMEOUT);
        v_req := UTL_HTTP.BEGIN_REQUEST(v_url, 'GET', 'HTTP/1.1');
        UTL_HTTP.SET_HEADER(v_req, 'Accept', 'application/json');
        v_resp := UTL_HTTP.GET_RESPONSE(v_req);

        IF v_resp.status_code <> 200 THEN
            UTL_HTTP.END_RESPONSE(v_resp);
            RETURN NULL;
        END IF;

        DBMS_LOB.CREATETEMPORARY(v_out, TRUE);
        BEGIN
            LOOP
                UTL_HTTP.READ_TEXT(v_resp, v_buf, 4000);
                DBMS_LOB.WRITEAPPEND(v_out, LENGTH(v_buf), v_buf);
            END LOOP;
        EXCEPTION
            WHEN UTL_HTTP.END_OF_BODY THEN
                NULL;
        END;
        UTL_HTTP.END_RESPONSE(v_resp);
        RETURN v_out;
    EXCEPTION
        WHEN OTHERS THEN
            BEGIN UTL_HTTP.END_RESPONSE(v_resp); EXCEPTION WHEN OTHERS THEN NULL; END;
            RETURN NULL;          -- igual que el Java: error => lista vacía
    END;

    -- Carga las DDJJ de cada RUC distinto de la cuenta individual (solo AAA, una vez por llamada)
    PROCEDURE p_cargar_ddjj (p_ctx IN OUT NOCOPY t_ctx) IS
        TYPE t_set IS TABLE OF PLS_INTEGER INDEX BY VARCHAR2(30);
        v_set  t_set;
        v_json CLOB;
        v_n    PLS_INTEGER;
    BEGIN
        IF p_ctx.ddjj_ok THEN
            RETURN;
        END IF;
        p_ctx.ddjj_ok := TRUE;

        FOR k IN 1 .. p_ctx.cuentas.COUNT LOOP
            IF p_ctx.cuentas(k).ruc IS NOT NULL AND NOT v_set.EXISTS(p_ctx.cuentas(k).ruc) THEN
                v_set(p_ctx.cuentas(k).ruc) := 1;
                v_json := f_http_ddjj(p_ctx.cuentas(k).ruc, p_ctx.per_ini, p_ctx.per_fin);

                IF v_json IS NOT NULL THEN
                    BEGIN
                        FOR r IN (SELECT j.periodo, j.tributo, j.fec, j.mto_pagar, j.mto_pagado, j.cheque
                                    FROM JSON_TABLE(v_json, '$[*]'
                                           COLUMNS (
                                             seq        FOR ORDINALITY,
                                             periodo    VARCHAR2(10) PATH '$.declaredPeriod',
                                             tributo    VARCHAR2(10) PATH '$.tributeCode',
                                             fec        VARCHAR2(30) PATH '$.submissionDate',
                                             mto_pagar  NUMBER       PATH '$.amountToPay',
                                             mto_pagado NUMBER       PATH '$.paidAmount',
                                             cheque     VARCHAR2(10) PATH '$.rejectedCheckIndicator'
                                           )) j
                                   ORDER BY j.seq) LOOP
                            v_n := p_ctx.ddjj.COUNT + 1;
                            p_ctx.ddjj(v_n).periodo    := r.periodo;
                            p_ctx.ddjj(v_n).tributo    := r.tributo;
                            p_ctx.ddjj(v_n).fec_pres   := TO_DATE(SUBSTR(r.fec, 1, 10), 'YYYY-MM-DD');
                            p_ctx.ddjj(v_n).mto_pagar  := r.mto_pagar;
                            p_ctx.ddjj(v_n).mto_pagado := r.mto_pagado;
                            p_ctx.ddjj(v_n).cheque     := r.cheque;
                        END LOOP;
                    EXCEPTION
                        WHEN OTHERS THEN
                            NULL;     -- JSON inválido => se ignora esa respuesta
                    END;
                END IF;
            END IF;
        END LOOP;
    END;

    ------------------------------------------------------------------
    -- Carga de datos NETI
    ------------------------------------------------------------------

    -- QueryNeti.consultaVinlab (primer registro con situaciones coherentes)
    PROCEDURE p_cargar_neti (p_neti IN OUT NOCOPY t_neti) IS
    BEGIN
        SELECT ind_situ_vlab, cod_tipo_pres, cod_eps, cod_regimen, fec_fin_perlab
          INTO p_neti.estado, p_neti.tip_trab, p_neti.cod_eps, p_neti.cod_regimen, p_neti.fec_fin_perlab
          FROM (
                SELECT vl."ind_situ_vlab"           AS ind_situ_vlab,
                       per."ind_sit_perlab"         AS ind_sit_perlab,
                       ps."ind_situ_tip_pres"       AS ind_situ_tip_pres,
                       reg."ind_sit_reg"            AS ind_sit_reg,
                       ps."cod_tipo_pres"           AS cod_tipo_pres,
                       reg."cod_eps"                AS cod_eps,
                       reg."cod_regimen"            AS cod_regimen,
                       TRUNC(per."fec_fin_perlab")  AS fec_fin_perlab
                  FROM T6137VINLAB vl
                  JOIN T6128PERLAB per    ON (per."cod_empl" = vl."cod_empl" AND per."cod_persona" = vl."cod_persona")
                  JOIN T6131PRESTADOR ps  ON (ps."cod_periodo" = per."cod_periodo")
                  JOIN T6134REG_PREST reg ON (reg."cod_periodo" = ps."cod_periodo" AND reg."cod_prestador" = ps."cod_prestador")
                 WHERE vl."cod_empl"    = p_neti.cod_empl
                   AND vl."cod_persona" = p_neti.cod_persona
                 ORDER BY per."fec_modif" DESC, ps."fec_modif" DESC, reg."fec_modif" DESC, per."fec_ini_perlab" DESC
               )
         WHERE ind_situ_vlab = ind_sit_perlab
           AND ind_sit_perlab = ind_situ_tip_pres
           AND ind_situ_tip_pres = ind_sit_reg
           AND ROWNUM = 1;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            NULL;     -- todo nulo => no califica
    END;

    -- QueryNeti.obtenerCuentaIndividual (todos los empleadores del asegurado), 1 vez por llamada
    PROCEDURE p_cargar_cuentas (p_ctx IN OUT NOCOPY t_ctx) IS
    BEGIN
        IF p_ctx.cuentas_ok THEN
            RETURN;
        END IF;

        SELECT TRIM(c."num_docide_empl"), c."cod_tributo", c."per_aporte",
               NVL(c."cnt_dias_subs", 0), NVL(c."cnt_dias_no_trab", 0), NVL(c."cnt_dias_trab", 0),
               c."cod_empl", c."ind_sit_prest", c."cod_tipo_pres",
               c."mto_base_imp", c."mto_aporte"
          BULK COLLECT INTO p_ctx.cuentas
          FROM T6282DJCTAIND c
         WHERE c."num_docide_empl" IN (
                 SELECT RPAD(x.num_ruc, 15)
                   FROM (
                         SELECT e."num_ruc" AS num_ruc
                           FROM T6129PERSONA p
                           JOIN T6137VINLAB v ON (v."cod_persona" = p."cod_persona")
                           JOIN T6105EMPL e   ON (e."cod_empl" = v."cod_empl")
                          WHERE p_ctx.tip_doc = '01'
                            AND p."cod_tipidenti" = p_ctx.tip_doc
                            AND p."num_docide" = p_ctx.num_doc
                         UNION
                         SELECT e."num_ruc"
                           FROM T6129PERSONA p
                           JOIN T6137VINLAB v ON (v."cod_persona" = p."cod_persona")
                           JOIN T6105EMPL e   ON (e."cod_empl" = v."cod_empl")
                          WHERE p_ctx.tip_doc <> '01'
                            AND p."cod_tipidenti_alt" = p_ctx.tip_doc
                            AND p."num_docident_alt" = RPAD(p_ctx.num_doc, 15)
                        ) x
               )
           AND c."ind_docide_aseg" = p_ctx.tip_doc
           AND c."num_docide_aseg" = RPAD(p_ctx.num_doc, 15)
           AND c."per_aporte" BETWEEN p_ctx.per_ini AND p_ctx.per_fin
           AND c."cod_tributo" IN ('052100', '052308', '052402', '052405')
           AND c."ind_cta_ind" IN ('1', '2');

        p_ctx.cuentas_ok := TRUE;
    END;

    ------------------------------------------------------------------
    -- Evaluación de un vínculo (AbstractEvaluadorAcreditacion.evaluar)
    ------------------------------------------------------------------
    PROCEDURE p_evaluar (
        p_ctx   IN OUT NOCOPY t_ctx,
        p_neti  IN OUT NOCOPY t_neti,
        o_acred OUT BOOLEAN
    ) IS
        v_hist       t_tab_hist;
        v_n_meses    PLS_INTEGER;
        v_n          PLS_INTEGER;          -- "numeroMeses" del Java
        v_mes        VARCHAR2(6);
        v_misma      VARCHAR2(1);
        v_mult       VARCHAR2(1);
        v_final      VARCHAR2(1);
        v_ind        VARCHAR2(1);
        v_valido     VARCHAR2(1);
        v_acreditado BOOLEAN := FALSE;
        v_ruc_neti   VARCHAR2(30);

        c_mismo      PLS_INTEGER := 0;     -- continuoMismoRuc
        c_dif        PLS_INTEGER := 0;     -- continuoDifRuc
        nc_mismo     PLS_INTEGER := 0;     -- noContinuoMismoRuc
        nc_dif       PLS_INTEGER := 0;     -- noContinuoDifRuc
        c_mismo_t    PLS_INTEGER := 0;     -- ...Temp (acreditación temprana)
        c_dif_t      PLS_INTEGER := 0;
        nc_mismo_t   PLS_INTEGER := 0;
        nc_dif_t     PLS_INTEGER := 0;
    BEGIN
        o_acred := FALSE;

        -- ¿entra a evaluación según el tipo? (esValidoParaEvaluarAcreditacion)
        IF p_neti.tipo = '001' THEN
            -- baja de trabajador 22 menor a 3 meses, o vínculo activo
            IF NOT ( (p_neti.tip_trab = '22' AND p_neti.fec_fin_perlab IS NOT NULL
                      AND p_neti.fec_fin_perlab > ADD_MONTHS(p_ctx.mes_ref, -2))
                     OR NVL(p_neti.estado, 'x') = '1') THEN
                RETURN;
            END IF;
        ELSIF p_neti.tipo <> 'AAA' THEN                   -- BBB, CCC, DDD: solo activos
            IF NVL(p_neti.estado, 'x') <> '1' THEN
                RETURN;
            END IF;
        END IF;                                           -- AAA: siempre evalúa

        p_cargar_cuentas(p_ctx);
        IF p_neti.tipo = 'AAA' THEN
            p_cargar_ddjj(p_ctx);
        END IF;

        -- periodos laborales del trabajador (obtenerHistorialVinculoLaboral)
        SELECT vl."cod_empl",
               TRUNC(per."fec_inscrip"),
               TRUNC(per."fec_ini_perlab"),
               TRUNC(per."fec_fin_perlab")
          BULK COLLECT INTO v_hist
          FROM T6137VINLAB vl
          JOIN T6128PERLAB per ON (per."cod_empl" = vl."cod_empl"
                               AND per."cod_persona" = vl."cod_persona"
                               AND per."ind_sit_perlab" IN ('0', '1'))
         WHERE vl."cod_persona" = p_neti.cod_persona
           AND (per."fec_fin_perlab" IS NULL
                OR per."fec_fin_perlab" >= TO_DATE(p_ctx.per_ini || '01', 'YYYYMMDD'));

        v_n_meses  := CASE p_neti.tipo WHEN 'BBB' THEN 4 ELSE 6 END;
        v_ruc_neti := TRIM(p_neti.ruc);

        -- ciclo mensual (procesarCicloMensual)
        FOR i IN 0 .. v_n_meses LOOP
            v_mes := TO_CHAR(ADD_MONTHS(p_ctx.mes_ref, i - v_n_meses), 'YYYYMM');
            v_n   := v_n_meses - i;

            v_final := '0';
            v_misma := '0';
            v_mult  := '0';

            FOR k IN 1 .. p_ctx.cuentas.COUNT LOOP
                -- esMesDeAporteAEvaluar
                IF TRIM(p_ctx.cuentas(k).per_aporte) = v_mes
                   AND p_ctx.cuentas(k).tributo IS NOT NULL
                   AND p_ctx.cuentas(k).tributo NOT IN ('052101', '052104') THEN

                    v_valido := f_cuenta_en_vinculo(p_ctx.cuentas(k), v_hist, p_neti.tipo, p_ctx.hoy);
                    v_ind    := f_validar_aporte(p_ctx.cuentas(k), v_valido, p_neti.tipo);

                    -- AAA: el indicador lo define el pago de la DDJJ del mes
                    -- (en el Java reemplaza al indicador anterior, no se combina con él)
                    IF p_neti.tipo = 'AAA' THEN
                        v_ind := f_pago_al_dia(p_ctx.ddjj, v_mes, p_ctx.mes_ref);
                    END IF;

                    IF v_ind = '1' THEN
                        IF v_ruc_neti = p_ctx.cuentas(k).ruc THEN
                            v_misma := '1';
                        ELSE
                            v_mult := '1';
                        END IF;
                        v_final := '1';
                    END IF;
                END IF;
            END LOOP;

            -- solo uno de los dos indicadores
            IF v_misma = '1' THEN
                v_mult := '0';
            END IF;

            IF v_final = '1' THEN
                IF v_misma = '1' THEN
                    c_mismo  := c_mismo + 1;
                    nc_mismo := nc_mismo + 1;
                    IF v_n >= 2 THEN nc_mismo_t := nc_mismo_t + 1; END IF;
                    IF v_n IN (2, 3) THEN c_mismo_t := c_mismo_t + 1; END IF;
                END IF;
                IF v_mult = '1' THEN
                    c_dif  := c_dif + 1;
                    nc_dif := nc_dif + 1;
                    IF v_n >= 2 THEN nc_dif_t := nc_dif_t + 1; END IF;
                    IF v_n IN (2, 3) THEN c_dif_t := c_dif_t + 1; END IF;
                END IF;
            ELSE
                c_mismo := 0;
                c_dif   := 0;
            END IF;

            IF f_acredita_misma_empresa(p_neti.tipo, c_mismo, nc_mismo) THEN
                v_acreditado := TRUE;
                p_neti.ind_mult := '0';
                EXIT;
            END IF;
        END LOOP;

        -- multiplicidad (evaluandoMultiplicidad)
        IF f_acredita_multiplicidad(p_neti.tipo, v_acreditado, c_dif, nc_dif + nc_mismo) THEN
            p_neti.ind_mult := '1';
            v_acreditado := TRUE;
        END IF;

        IF v_acreditado THEN
            o_acred := TRUE;
            RETURN;
        END IF;

        -- acreditación temprana (solo tipo 001, activo y distinto de trabajador 22)
        IF p_neti.tipo = '001' AND NVL(p_neti.tip_trab, 'x') <> '22' AND NVL(p_neti.estado, 'x') = '1' THEN
            IF c_mismo = 2 OR nc_mismo_t >= 3 THEN
                p_neti.ind_mult := '0';
                o_acred := TRUE;
                RETURN;
            END IF;
            IF (c_mismo_t + c_dif_t) = 2 OR (nc_mismo_t + nc_dif_t) >= 3 THEN
                p_neti.ind_mult := '1';
                o_acred := TRUE;
                RETURN;
            END IF;
        END IF;
    END;

    ------------------------------------------------------------------
    -- Núcleo: evalúa todos los vínculos (o solo el del RUC indicado)
    ------------------------------------------------------------------
    PROCEDURE p_procesar (
        p_tip_doc IN  VARCHAR2,
        p_num_doc IN  VARCHAR2,
        p_ruc     IN  VARCHAR2,
        p_mes_ref IN  DATE,
        o_res     OUT t_tab_res
    ) IS
        v_ctx    t_ctx;
        v_neti   t_neti;
        v_vacio  t_neti;
        v_acred  BOOLEAN;
        v_idx    PLS_INTEGER;
        v_solo   BOOLEAN := (p_ruc IS NOT NULL);

        CURSOR c_vinc IS
            SELECT cod_empl, cod_persona, num_ruc
              FROM (
                    SELECT v."cod_empl" AS cod_empl, p."cod_persona" AS cod_persona,
                           e."num_ruc" AS num_ruc, 1 AS ord
                      FROM T6129PERSONA p
                      JOIN T6137VINLAB v ON (v."cod_persona" = p."cod_persona")
                      JOIN T6105EMPL e   ON (e."cod_empl" = v."cod_empl")
                     WHERE p."cod_tipidenti" = p_tip_doc
                       AND p."num_docide" = p_num_doc
                       AND (p_ruc IS NULL OR e."num_ruc" = p_ruc)
                    UNION ALL
                    SELECT v."cod_empl", p."cod_persona", e."num_ruc", 2
                      FROM T6129PERSONA p
                      JOIN T6137VINLAB v ON (v."cod_persona" = p."cod_persona")
                      JOIN T6105EMPL e   ON (e."cod_empl" = v."cod_empl")
                     WHERE p."cod_tipidenti_alt" = p_tip_doc
                       AND p."num_docident_alt" IN (p_num_doc, RPAD(p_num_doc, 15))
                       AND (p_ruc IS NULL OR e."num_ruc" = p_ruc)
                   )
             ORDER BY ord;
    BEGIN
        v_ctx.tip_doc    := p_tip_doc;
        v_ctx.num_doc    := p_num_doc;
        v_ctx.mes_ref    := p_mes_ref;
        v_ctx.hoy        := LEAST(TRUNC(SYSDATE), LAST_DAY(p_mes_ref));
        v_ctx.per_ini    := TO_CHAR(ADD_MONTHS(p_mes_ref, -6), 'YYYYMM');
        v_ctx.per_fin    := TO_CHAR(p_mes_ref, 'YYYYMM');
        v_ctx.cuentas_ok := FALSE;
        v_ctx.ddjj_ok    := FALSE;

        FOR r IN c_vinc LOOP
            v_neti             := v_vacio;
            v_neti.cod_empl    := r.cod_empl;
            v_neti.cod_persona := r.cod_persona;
            v_neti.ruc         := CASE WHEN v_solo THEN p_ruc ELSE r.num_ruc END;

            p_cargar_neti(v_neti);

            v_acred := FALSE;
            -- esValidoParaCalificacion: activo, o baja de trabajador 22/36/39
            IF NVL(v_neti.estado, 'x') = '1' OR v_neti.tip_trab IN ('22', '39', '36') THEN
                p_resolver_tipo(v_neti.tip_trab, v_neti.cod_regimen, v_neti.tipo, v_neti.tributo);
                -- Si no se resuelve el tipo, el Java caía en DDD y fallaba (NPE) al acreditar;
                -- aquí se considera no acreditado.
                IF v_neti.tipo IS NOT NULL THEN
                    p_evaluar(v_ctx, v_neti, v_acred);
                END IF;
            END IF;

            v_idx := o_res.COUNT + 1;
            o_res(v_idx).ruc        := TRIM(v_neti.ruc);
            o_res(v_idx).acreditado := CASE WHEN v_acred THEN 1 ELSE 0 END;
            IF v_acred THEN
                o_res(v_idx).mult    := CASE WHEN v_neti.ind_mult = '1' THEN 'SI' ELSE 'NO' END;
                o_res(v_idx).tributo := v_neti.tributo;
                o_res(v_idx).tipo    := v_neti.tipo;
                o_res(v_idx).cod_eps := v_neti.cod_eps;
            END IF;

            EXIT WHEN v_solo;      -- con RUC solo se evalúa el primer vínculo
        END LOOP;
    END;

    ------------------------------------------------------------------
    -- Validación común de parámetros
    ------------------------------------------------------------------
    PROCEDURE p_validar (
        p_tip_doc IN  VARCHAR2,
        p_num_doc IN  VARCHAR2,
        p_periodo IN  VARCHAR2,
        o_mes_ref OUT DATE,
        o_mensaje OUT VARCHAR2
    ) IS
    BEGIN
        o_mes_ref := NULL;
        o_mensaje := NULL;

        IF TRIM(p_tip_doc) IS NULL THEN
            o_mensaje := 'Tipo documento no debe ser nulo';
            RETURN;
        END IF;
        IF TRIM(p_num_doc) IS NULL THEN
            o_mensaje := 'Número documento no debe ser nulo';
            RETURN;
        END IF;
        IF TRIM(p_periodo) IS NULL THEN
            o_mensaje := 'Periodo no debe ser nulo';
            RETURN;
        END IF;

        BEGIN
            IF LENGTH(TRIM(p_periodo)) <> 6 THEN
                RAISE VALUE_ERROR;
            END IF;
            o_mes_ref := TO_DATE(TRIM(p_periodo) || '01', 'YYYYMMDD');
        EXCEPTION
            WHEN OTHERS THEN
                o_mes_ref := NULL;
                o_mensaje := 'Periodo inválido (formato YYYYMM)';
        END;
    END;

    ------------------------------------------------------------------
    -- Procedure principal (una sola respuesta)
    ------------------------------------------------------------------
    PROCEDURE SP_VERIFICAR_ACREDITACION (
        P_TIPO_DOCUMENTO       IN     VARCHAR2,
        P_NUM_DOCUMENTO        IN     VARCHAR2,
        P_PERIODO              IN     VARCHAR2,
        P_RUC                  IN OUT VARCHAR2,
        P_TIPO_ATENCION        OUT    NUMBER,
        P_TRIBUTO              OUT    NUMBER,
        P_TIPO_ACREDITACION    OUT    NUMBER,
        P_RESULTADO            OUT    NUMBER,
        P_MENSAJE              OUT    VARCHAR2
    )
    IS
        v_mes_ref DATE;
        v_ruc_in  VARCHAR2(30) := TRIM(P_RUC);
        v_res     t_tab_res;
        v_pick    PLS_INTEGER;
    BEGIN
        -- Inicializar salidas
        P_TIPO_ATENCION     := NULL;
        P_TRIBUTO           := NULL;
        P_TIPO_ACREDITACION := NULL;
        P_RESULTADO         := 0;
        P_MENSAJE           := NULL;

        p_validar(TRIM(P_TIPO_DOCUMENTO), TRIM(P_NUM_DOCUMENTO), P_PERIODO, v_mes_ref, P_MENSAJE);
        IF P_MENSAJE IS NOT NULL THEN
            P_RUC := NULL;
            RETURN;
        END IF;

        p_procesar(TRIM(P_TIPO_DOCUMENTO), TRIM(P_NUM_DOCUMENTO), v_ruc_in, v_mes_ref, v_res);

        IF v_res.COUNT = 0 THEN
            P_RUC     := v_ruc_in;
            P_MENSAJE := 'No se encontró vínculo laboral para el documento indicado';
            RETURN;
        END IF;

        -- primer vínculo acreditado; si ninguno, el primero evaluado
        v_pick := 1;
        FOR i IN 1 .. v_res.COUNT LOOP
            IF v_res(i).acreditado = 1 THEN
                v_pick := i;
                EXIT;
            END IF;
        END LOOP;

        P_RUC := v_res(v_pick).ruc;

        IF v_res(v_pick).acreditado = 1 THEN
            P_RESULTADO         := 1;
            P_TRIBUTO           := TO_NUMBER(v_res(v_pick).tributo);
            P_TIPO_ACREDITACION := f_num_tipo_acred(v_res(v_pick).tipo);
            P_TIPO_ATENCION     := CASE WHEN v_res(v_pick).cod_eps IS NOT NULL THEN 2 ELSE 1 END;
            P_MENSAJE           := 'Acreditado' ||
                                   CASE WHEN v_res(v_pick).mult = 'SI' THEN ' por multiplicidad' ELSE '' END;
        ELSE
            P_RESULTADO := 0;
            P_MENSAJE   := 'No acreditado';
        END IF;

    EXCEPTION
        WHEN OTHERS THEN
            P_RESULTADO := -1;
            P_MENSAJE   := SUBSTR(SQLERRM, 1, 500);
    END SP_VERIFICAR_ACREDITACION;

    ------------------------------------------------------------------
    -- Detalle por vínculo (equivalente al endpoint Java)
    ------------------------------------------------------------------
    PROCEDURE SP_LISTAR_ACREDITACION (
        P_TIPO_DOCUMENTO       IN  VARCHAR2,
        P_NUM_DOCUMENTO        IN  VARCHAR2,
        P_PERIODO              IN  VARCHAR2,
        P_RUC                  IN  VARCHAR2 DEFAULT NULL,
        O_CURSOR               OUT SYS_REFCURSOR,
        P_RESULTADO            OUT NUMBER,
        P_MENSAJE              OUT VARCHAR2
    )
    IS
        v_mes_ref DATE;
        v_res     t_tab_res;
        v_lst     NETI.T_LST_ESTADO_ACRED := NETI.T_LST_ESTADO_ACRED();
    BEGIN
        P_RESULTADO := 0;
        P_MENSAJE   := NULL;

        p_validar(TRIM(P_TIPO_DOCUMENTO), TRIM(P_NUM_DOCUMENTO), P_PERIODO, v_mes_ref, P_MENSAJE);

        IF P_MENSAJE IS NULL THEN
            p_procesar(TRIM(P_TIPO_DOCUMENTO), TRIM(P_NUM_DOCUMENTO), TRIM(P_RUC), v_mes_ref, v_res);

            FOR i IN 1 .. v_res.COUNT LOOP
                v_lst.EXTEND;
                IF v_res(i).acreditado = 1 THEN
                    v_lst(v_lst.LAST) := NETI.T_ESTADO_ACRED(
                        v_res(i).ruc, 1, v_res(i).mult,
                        CASE WHEN v_res(i).cod_eps IS NOT NULL THEN 2 ELSE 1 END,
                        TO_NUMBER(v_res(i).tributo),
                        f_num_tipo_acred(v_res(i).tipo),
                        CASE WHEN v_res(i).cod_eps IS NOT NULL THEN '02-Capa Compleja'
                             ELSE '01-Capa Simple y Compleja' END,
                        f_desc_tributo(v_res(i).tributo),
                        f_desc_tipo_acred(v_res(i).tipo));
                ELSE
                    v_lst(v_lst.LAST) := NETI.T_ESTADO_ACRED(
                        v_res(i).ruc, 0, NULL, NULL, NULL, NULL, NULL, NULL, NULL);
                END IF;
            END LOOP;

            P_RESULTADO := 1;
            P_MENSAJE   := 'Ok';
        END IF;

        OPEN O_CURSOR FOR
            SELECT ruc, acreditado, multiplicidad, tipo_atencion, tributo, tipo_acreditacion,
                   desc_tipo_atencion, desc_tributo, desc_tipo_acredita
              FROM TABLE(v_lst);

    EXCEPTION
        WHEN OTHERS THEN
            P_RESULTADO := -1;
            P_MENSAJE   := SUBSTR(SQLERRM, 1, 500);
            IF NOT O_CURSOR%ISOPEN THEN
                OPEN O_CURSOR FOR
                    SELECT ruc, acreditado, multiplicidad, tipo_atencion, tributo, tipo_acreditacion,
                           desc_tipo_atencion, desc_tributo, desc_tipo_acredita
                      FROM TABLE(NETI.T_LST_ESTADO_ACRED());
            END IF;
    END SP_LISTAR_ACREDITACION;

END PKG_ACREDITACION;
/


-- ---------------------------------------------------------------------
-- 4. Pruebas manuales
-- ---------------------------------------------------------------------
/*
SET SERVEROUTPUT ON
DECLARE
    v_ruc   VARCHAR2(30) := NULL;      -- NULL = evalúa todos los vínculos
    v_aten  NUMBER; v_trib NUMBER; v_tipo NUMBER; v_res NUMBER; v_msg VARCHAR2(500);
BEGIN
    NETI.PKG_ACREDITACION.SP_VERIFICAR_ACREDITACION(
        '01', '12345678', TO_CHAR(SYSDATE, 'YYYYMM'),
        v_ruc, v_aten, v_trib, v_tipo, v_res, v_msg);
    DBMS_OUTPUT.PUT_LINE('ruc=' || v_ruc || ' atencion=' || v_aten || ' tributo=' || v_trib ||
                         ' tipo=' || v_tipo || ' resultado=' || v_res || ' msg=' || v_msg);
END;
/

-- Detalle por vínculo
DECLARE
    v_cur SYS_REFCURSOR; v_res NUMBER; v_msg VARCHAR2(500);
    r NETI.T_ESTADO_ACRED := NETI.T_ESTADO_ACRED(NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);
BEGIN
    NETI.PKG_ACREDITACION.SP_LISTAR_ACREDITACION('01', '12345678', TO_CHAR(SYSDATE,'YYYYMM'), NULL, v_cur, v_res, v_msg);
    LOOP
        FETCH v_cur INTO r.RUC, r.ACREDITADO, r.MULTIPLICIDAD, r.TIPO_ATENCION, r.TRIBUTO,
                         r.TIPO_ACREDITACION, r.DESC_TIPO_ATENCION, r.DESC_TRIBUTO, r.DESC_TIPO_ACREDITA;
        EXIT WHEN v_cur%NOTFOUND;
        DBMS_OUTPUT.PUT_LINE(r.RUC || ' | ' || r.ACREDITADO || ' | ' || r.MULTIPLICIDAD || ' | ' || r.DESC_TIPO_ACREDITA);
    END LOOP;
END;
/
*/
