-- =====================================================================
--  ACREDITACION ESSALUD - lógica completa en Oracle
--  Esquema: NETI (el mismo del datasource "neti")
--  Requiere SELECT directo (no vía rol) sobre: T6129PERSONA, T6137VINLAB,
--  T6105EMPL, T6128PERLAB, T6131PRESTADOR, T6134REG_PREST, T6282DJCTAIND
--  Requiere Oracle 12c+ (JSON_TABLE).
--
--  Reemplaza en Java: AcreditacionServiceImpl, ProcesarAcrediServiceImpl,
--  AbstractEvaluadorAcreditacion y Acreditacion001/AAA/BBB/CCC/DDD.
--
--  NOTA AAA: el pago de la declaración jurada (DDJJ) se consulta a una API
--  REST externa. Oracle no debe llamar a esa API, así que se hace en 2 pasos:
--    1) Java llama al procedure sin JSON  -> devuelve en o_rucs_ddjj los RUC
--       que necesita consultar (solo si hay trabajadores tipo AAA).
--    2) Java consulta la API y vuelve a llamar con p_ddjj_json.
--  Si no hay AAA, basta una sola llamada.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Tipos para devolver resultados
-- ---------------------------------------------------------------------
CREATE OR REPLACE TYPE T_ESTADO_ACRED AS OBJECT (
  RUC                VARCHAR2(30),
  ACREDITADO         VARCHAR2(1),    
  IND_MULTIPLICIDAD  VARCHAR2(2),     
  TRIBUTO            VARCHAR2(100),
  TIPO_ACREDITACION  VARCHAR2(200),
  TIPO_ATENCION      VARCHAR2(100)
);
/
CREATE OR REPLACE TYPE T_LST_ESTADO_ACRED AS TABLE OF T_ESTADO_ACRED;
/
CREATE OR REPLACE TYPE T_LST_RUC AS TABLE OF VARCHAR2(30);
/

-- ---------------------------------------------------------------------
-- 2. Especificación
-- ---------------------------------------------------------------------
CREATE OR REPLACE PACKAGE PKG_ACREDITACION AS
  /*
    o_cod_error: 0 = OK | 1 = error de validación (HTTP 400) | -1 = error inesperado
    o_estados  : un registro por vínculo (o uno solo si se envía p_ruc)
    o_rucs_ddjj: RUC cuya DDJJ debe consultar Java (solo si p_ddjj_json es NULL)
  */
  PROCEDURE SP_VERIFICAR_ACREDITACION (
    p_tip_doc    IN  VARCHAR2,
    p_num_doc    IN  VARCHAR2,
    p_ruc        IN  VARCHAR2 DEFAULT NULL,
    p_ddjj_json  IN  CLOB     DEFAULT NULL,
    o_estados    OUT SYS_REFCURSOR,
    o_rucs_ddjj  OUT SYS_REFCURSOR,
    o_cod_error  OUT NUMBER,
    o_msg_error  OUT VARCHAR2
  );
END PKG_ACREDITACION;
/

-- ---------------------------------------------------------------------
-- 3. Cuerpo
-- ---------------------------------------------------------------------
CREATE OR REPLACE PACKAGE BODY PKG_ACREDITACION AS

  C_TRIBU_PESQ_DEP CONSTANT VARCHAR2(6) := '052308';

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
    mto_aporte   NUMBER,
    valido       VARCHAR2(1)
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
    tipo           VARCHAR2(3),    -- 001 / AAA / BBB / CCC / DDD
    tributo        VARCHAR2(10),
    ind_mult       VARCHAR2(1)
  );

  TYPE t_ctx IS RECORD (
    tip_doc    VARCHAR2(10),
    num_doc    VARCHAR2(30),
    per_ini    VARCHAR2(6),
    per_fin    VARCHAR2(6),
    cuentas    t_tab_cuenta,
    cuentas_ok BOOLEAN,
    ddjj       t_tab_ddjj,
    ddjj_ok    BOOLEAN,
    rucs_pend  T_LST_RUC
  );

  ------------------------------------------------------------------
  -- Utilitarios de reglas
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
    v_tip  VARCHAR2(10) := TRIM(p_tip_trab);
    v_reg  VARCHAR2(10) := TRIM(p_regimen);
  BEGIN
    o_tipo := NULL;
    o_tributo := NULL;
    IF v_tip IS NULL OR v_reg IS NULL THEN
      RETURN;
    END IF;

    IF v_tip IN ('48','64','65','92','93','94','96','97','34','73') THEN
      v_reg1 := '00'; v_reg2 := NULL; o_tipo := '001'; o_tributo := '052100';
    ELSIF v_tip IN ('19','20','21','22','27','28','29','30','31','32','37','38','56',
                    '67','71','82','83','84','85','86','87','90','91') THEN
      v_reg1 := '00'; v_reg2 := '01'; o_tipo := '001'; o_tributo := '052100';
    ELSIF v_tip = '76' THEN
      v_reg1 := '00'; v_reg2 := NULL; o_tipo := '001'; o_tributo := '052405';
    ELSIF v_tip = '24' THEN
      v_reg1 := '05'; v_reg2 := NULL; o_tipo := 'CCC'; o_tributo := '052402';
    ELSIF v_tip IN ('25','26') THEN
      v_reg1 := '05'; v_reg2 := NULL; o_tipo := 'DDD'; o_tributo := '052402';
    ELSIF v_tip IN ('36','39') THEN
      v_reg1 := '02'; v_reg2 := '03'; o_tipo := 'AAA'; o_tributo := '052308';
    ELSIF v_tip = '66' THEN
      v_reg1 := '00'; v_reg2 := NULL; o_tipo := 'BBB'; o_tributo := '052100';
    ELSE
      RETURN;
    END IF;

    -- el régimen debe coincidir con alguno de los dos permitidos
    IF v_reg <> v_reg1 AND (v_reg2 IS NULL OR v_reg <> v_reg2) THEN
      o_tipo := NULL;
      o_tributo := NULL;
    END IF;
  END;

  FUNCTION f_desc_tributo (p_tributo IN VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    RETURN CASE TRIM(p_tributo)
             WHEN '052100' THEN '052100-ESSALUD REGULAR'
             WHEN '052308' THEN '052308-ESSALUD TRAB PESQUEROS'
             WHEN '052402' THEN '052402-ESSALUD PENSIONISTAS'
             ELSE NULL
           END;
  END;

  FUNCTION f_desc_tipo (p_tipo IN VARCHAR2) RETURN VARCHAR2 IS
  BEGIN
    RETURN CASE TRIM(p_tipo)
             WHEN '001' THEN '001-Asegurado Regular.'
             WHEN 'AAA' THEN '016-Asegurado Pesquero Dependiente.'
             WHEN 'BBB' THEN '015-Asegurado Pescador y Procesador Artesanal Indepen.'
             WHEN 'CCC' THEN '017-Asegurado Regular Pensionista.'
             WHEN 'DDD' THEN '018-Asegurado Pensionista Pesquero Ley N' || TO_CHAR(UNISTR('\00B0')) || ' 30003'
             ELSE NULL
           END;
  END;

  -- ¿Aporte dentro del periodo laboral? (agregarfechasVinculoLaboralAcuenta)
  FUNCTION f_cuenta_en_vinculo (
    p_cta  IN t_cuenta,
    p_hist IN t_tab_hist,
    p_tipo IN VARCHAR2
  ) RETURN VARCHAR2 IS
    v_per    DATE := TO_DATE(TRIM(p_cta.per_aporte) || '01', 'YYYYMMDD');
    v_inicio DATE;
    v_fin    DATE;
  BEGIN
    FOR i IN 1 .. p_hist.COUNT LOOP
      IF p_hist(i).cod_empl = p_cta.cod_empl THEN
        -- Solo 001: trabajador del hogar (34) parte desde la fecha de inscripción
        IF p_tipo = '001' AND TRIM(p_cta.tip_prest) = '34' THEN
          v_inicio := TRUNC(p_hist(i).fec_inscrip, 'MM');
        ELSE
          v_inicio := TRUNC(p_hist(i).fec_ini, 'MM');
        END IF;
        v_fin := NVL(p_hist(i).fec_fin, TRUNC(SYSDATE));
        IF v_per >= v_inicio AND v_per < v_fin THEN
          RETURN '1';
        END IF;
      END IF;
    END LOOP;
    RETURN '0';
  END;

  -- validarAporte + validarReglaAporteMes
  -- (CCC y DDD en Java siempre devolvían '1' porque indAporte ya era '1',
  --  por eso no hay rama para ellas)
  FUNCTION f_validar_aporte (
    p_cta  IN t_cuenta,
    p_tipo IN VARCHAR2
  ) RETURN VARCHAR2 IS
    v_dias_mes NUMBER;
    v_ok       BOOLEAN := FALSE;
  BEGIN
    -- si el aporte no está dentro del vínculo laboral -> no válido
    IF NVL(p_cta.valido, '0') <> '1' THEN
      RETURN '0';
    END IF;

    v_dias_mes := f_dias_mes(p_cta.per_aporte);

    IF NVL(p_cta.mto_aporte, 0) = 0 THEN
      -- aporte cero: solo vale si está subsidiado o de vacaciones el mes completo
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
    IF p_tipo = 'AAA' AND NVL(TRIM(p_cta.tributo), 'x') <> C_TRIBU_PESQ_DEP THEN
      RETURN '0';
    END IF;

    -- situación del prestador no válida (SPl, baja concepto pendiente liquidar)
    IF TRIM(NVL(p_cta.sit_prest, 'x')) IN ('14', '15', '18', '19') THEN
      RETURN '0';
    END IF;

    RETURN '1';
  END;

  -- AcreditacionAAA.tienePagosAlDiaEnMesAporte
  FUNCTION f_pago_al_dia (
    p_ddjj IN t_tab_ddjj,
    p_mes  IN VARCHAR2
  ) RETURN VARCHAR2 IS
    v_ini    DATE := ADD_MONTHS(TRUNC(SYSDATE, 'MM'), -6);
    v_fin    DATE := TRUNC(SYSDATE, 'MM');
    v_pagado NUMBER := 0;
    v_decl   NUMBER := 0;
  BEGIN
    IF p_ddjj.COUNT = 0 THEN
      RETURN '0';
    END IF;

    FOR i IN 1 .. p_ddjj.COUNT LOOP
      IF TRIM(p_ddjj(i).periodo) = TRIM(p_mes)
         AND TRIM(p_ddjj(i).tributo) = C_TRIBU_PESQ_DEP THEN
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
    RETURN (p_continuo >= 1);                  -- CCC, DDD
  END;

  -- esAcreditadoPorMultiplicidad (por tipo)
  FUNCTION f_acredita_multiplicidad (
    p_tipo          IN VARCHAR2,
    p_ya_acreditado IN BOOLEAN,
    p_continuo_dif  IN PLS_INTEGER,
    p_no_continuo   IN PLS_INTEGER      -- noContinuoDifRuc + noContinuoMismoRuc
  ) RETURN BOOLEAN IS
  BEGIN
    IF p_tipo = '001' THEN
      IF p_ya_acreditado THEN RETURN FALSE; END IF;
      RETURN (p_continuo_dif >= 3 OR p_no_continuo >= 4);
    ELSIF p_tipo = 'AAA' THEN
      IF p_ya_acreditado THEN RETURN FALSE; END IF;
      RETURN (p_continuo_dif >= 2 OR p_no_continuo >= 2);
    ELSIF p_tipo = 'BBB' THEN
      RETURN (p_continuo_dif >= 3);        -- BBB no valida si ya estaba acreditado
    ELSIF p_tipo = 'CCC' THEN
      IF p_ya_acreditado THEN RETURN FALSE; END IF;
      RETURN (p_continuo_dif >= 1);
    END IF;
    RETURN FALSE;                           -- DDD no acredita por multiplicidad
  END;

  ------------------------------------------------------------------
  -- Carga de datos
  ------------------------------------------------------------------

  -- AfiliacionNeti desde consultaVinlab (primer registro coherente)
  PROCEDURE p_cargar_neti (p_neti IN OUT NOCOPY t_neti) IS
  BEGIN
    SELECT ind_situ_vlab, cod_tipo_pres, cod_eps, cod_regimen, fec_fin_perlab
      INTO p_neti.estado, p_neti.tip_trab, p_neti.cod_eps, p_neti.cod_regimen, p_neti.fec_fin_perlab
      FROM (
            SELECT vl."ind_situ_vlab"      AS ind_situ_vlab,
                   per."ind_sit_perlab"    AS ind_sit_perlab,
                   ps."ind_situ_tip_pres"  AS ind_situ_tip_pres,
                   reg."ind_sit_reg"       AS ind_sit_reg,
                   ps."cod_tipo_pres"      AS cod_tipo_pres,
                   reg."cod_eps"           AS cod_eps,
                   reg."cod_regimen"       AS cod_regimen,
                   TRUNC(per."fec_fin_perlab") AS fec_fin_perlab
              FROM T6137VINLAB vl
              JOIN T6128PERLAB per    ON (per."cod_empl" = vl."cod_empl" AND per."cod_persona" = vl."cod_persona")
              JOIN T6131PRESTADOR ps  ON (ps."cod_periodo" = per."cod_periodo")
              JOIN T6134REG_PREST reg ON (reg."cod_periodo" = ps."cod_periodo" AND reg."cod_prestador" = ps."cod_prestador")
             WHERE vl."cod_empl" = p_neti.cod_empl
               AND vl."cod_persona" = p_neti.cod_persona
             ORDER BY per."fec_modif" DESC, ps."fec_modif" DESC, reg."fec_modif" DESC, per."fec_ini_perlab" DESC
           )
     WHERE ind_situ_vlab = ind_sit_perlab
       AND ind_sit_perlab = ind_situ_tip_pres
       AND ind_situ_tip_pres = ind_sit_reg
       AND ROWNUM = 1;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      NULL;   -- queda todo nulo => no califica
  END;

  -- Cuenta individual (todos los empleadores del asegurado). Se carga una sola vez por llamada.
  -- IMPORTANTE: NO filtra por ind_cta_ind; en el Java original ese campo viene del SELECT y
  -- es el propio procedimiento quien lo "marca" al evaluar el vínculo laboral.
  PROCEDURE p_cargar_cuentas (p_ctx IN OUT NOCOPY t_ctx) IS
  BEGIN
    IF p_ctx.cuentas_ok THEN
      RETURN;
    END IF;

    SELECT TRIM(c."num_docide_empl"), TRIM(c."cod_tributo"), c."per_aporte",
           NVL(c."cnt_dias_subs", 0), NVL(c."cnt_dias_no_trab", 0), NVL(c."cnt_dias_trab", 0),
           c."cod_empl", TRIM(c."ind_sit_prest"), TRIM(c."cod_tipo_pres"),
           c."mto_base_imp", c."mto_aporte",
           CAST(NULL AS VARCHAR2(1))          -- <-- NULL, igual que en Java
      BULK COLLECT INTO p_ctx.cuentas
      FROM T6282DJCTAIND c
     WHERE c."num_docide_empl" IN (
             SELECT RPAD(x.num_ruc, 15)
               FROM (
                     SELECT e."num_ruc" AS num_ruc
                       FROM T6129PERSONA p
                       JOIN T6137VINLAB v ON (v."cod_persona" = p."cod_persona")
                       JOIN T6105EMPL   e ON (e."cod_empl"    = v."cod_empl")
                      WHERE p_ctx.tip_doc = '01'
                        AND p."cod_tipidenti" = p_ctx.tip_doc
                        AND p."num_docide"    = p_ctx.num_doc
                     UNION
                     SELECT e."num_ruc"
                       FROM T6129PERSONA p
                       JOIN T6137VINLAB v ON (v."cod_persona" = p."cod_persona")
                       JOIN T6105EMPL   e ON (e."cod_empl"    = v."cod_empl")
                      WHERE p_ctx.tip_doc <> '01'
                        AND p."cod_tipidenti_alt" = p_ctx.tip_doc
                        AND p."num_docident_alt"  = RPAD(p_ctx.num_doc, 15)
                    ) x
           )
       AND TRIM(c."ind_docide_aseg") = TRIM(p_ctx.tip_doc)
       AND c."num_docide_aseg" = RPAD(p_ctx.num_doc, 15)
       AND c."per_aporte" BETWEEN p_ctx.per_ini AND p_ctx.per_fin
       AND TRIM(c."cod_tributo") IN ('052100', '052308', '052402', '052405');

    p_ctx.cuentas_ok := TRUE;
  END;

  ------------------------------------------------------------------
  -- Evaluación de un vínculo (AbstractEvaluadorAcreditacion.evaluar)
  ------------------------------------------------------------------
  PROCEDURE p_evaluar (
    p_ctx    IN OUT NOCOPY t_ctx,
    p_neti   IN OUT NOCOPY t_neti,
    o_acred  OUT VARCHAR2              -- '1' / '0'
  ) IS
    v_cuentas   t_tab_cuenta;
    v_hist      t_tab_hist;
    v_n_meses   PLS_INTEGER;
    v_n         PLS_INTEGER;
    v_mes       VARCHAR2(6);
    v_misma     VARCHAR2(1);
    v_mult      VARCHAR2(1);
    v_final     VARCHAR2(1);
    v_ind       VARCHAR2(1);
    v_acreditado BOOLEAN := FALSE;
    v_ruc_neti  VARCHAR2(30);

    c_mismo      PLS_INTEGER := 0;     -- continuoMismoRuc
    c_dif        PLS_INTEGER := 0;     -- continuoDifRuc
    nc_mismo     PLS_INTEGER := 0;     -- noContinuoMismoRuc
    nc_dif       PLS_INTEGER := 0;     -- noContinuoDifRuc
    c_mismo_t    PLS_INTEGER := 0;     -- ...Temp (acreditación temprana)
    c_dif_t      PLS_INTEGER := 0;
    nc_mismo_t   PLS_INTEGER := 0;
    nc_dif_t     PLS_INTEGER := 0;
  BEGIN
    o_acred := '0';

    -- ¿entra a evaluación según el tipo?
    IF p_neti.tipo = '001' THEN
      IF NOT ( (TRIM(p_neti.tip_trab) = '22' AND p_neti.fec_fin_perlab IS NOT NULL
                AND p_neti.fec_fin_perlab > ADD_MONTHS(TRUNC(SYSDATE, 'MM'), -2))
               OR NVL(TRIM(p_neti.estado), 'x') = '1') THEN
        RETURN;
      END IF;
    ELSIF p_neti.tipo <> 'AAA' THEN              -- BBB, CCC, DDD: solo activos
      IF NVL(TRIM(p_neti.estado), 'x') <> '1' THEN
        RETURN;
      END IF;
    END IF;

    p_cargar_cuentas(p_ctx);

    -- AAA: registrar los RUC cuya DDJJ debe consultar Java (solo si aún no se enviaron)
    IF p_neti.tipo = 'AAA' AND NOT p_ctx.ddjj_ok THEN
      FOR k IN 1 .. p_ctx.cuentas.COUNT LOOP
        IF p_ctx.cuentas(k).ruc IS NOT NULL
           AND NOT (p_ctx.cuentas(k).ruc MEMBER OF p_ctx.rucs_pend) THEN
          p_ctx.rucs_pend.EXTEND;
          p_ctx.rucs_pend(p_ctx.rucs_pend.LAST) := p_ctx.cuentas(k).ruc;
        END IF;
      END LOOP;
    END IF;

    v_cuentas := p_ctx.cuentas;

    -- periodos laborales del trabajador
    SELECT e."cod_empl",
           TRUNC(per."fec_inscrip"),
           TRUNC(per."fec_ini_perlab"),
           TRUNC(per."fec_fin_perlab")
      BULK COLLECT INTO v_hist
      FROM T6137VINLAB vl
      JOIN T6128PERLAB per ON (per."cod_empl" = vl."cod_empl"
                           AND per."cod_persona" = vl."cod_persona"
                           AND per."ind_sit_perlab" IN ('0', '1'))
      JOIN T6105EMPL e     ON (e."cod_empl" = vl."cod_empl")
     WHERE vl."cod_persona" = p_neti.cod_persona
       AND (per."fec_fin_perlab" IS NULL
            OR per."fec_fin_perlab" >= TO_DATE(p_ctx.per_ini || '01', 'YYYYMMDD'));

    v_n_meses  := CASE p_neti.tipo WHEN 'BBB' THEN 4 ELSE 6 END;
    v_ruc_neti := TRIM(p_neti.ruc);

    -- ciclo mensual (procesarCicloMensual)
    FOR i IN 0 .. v_n_meses LOOP
      v_mes := TO_CHAR(ADD_MONTHS(TRUNC(SYSDATE, 'MM'), i - v_n_meses), 'YYYYMM');
      v_n   := v_n_meses - i;

      v_final := '0';
      v_misma := '0';
      v_mult  := '0';

      FOR k IN 1 .. v_cuentas.COUNT LOOP
        IF TRIM(v_cuentas(k).per_aporte) = v_mes
           AND v_cuentas(k).tributo IS NOT NULL
           AND TRIM(v_cuentas(k).tributo) NOT IN ('052101', '052104') THEN

          v_cuentas(k).valido := f_cuenta_en_vinculo(v_cuentas(k), v_hist, p_neti.tipo);
          v_ind := f_validar_aporte(v_cuentas(k), p_neti.tipo);

          -- AAA: además exige pago al día de la DDJJ del mes
          IF p_neti.tipo = 'AAA' THEN
            v_ind := f_pago_al_dia(p_ctx.ddjj, v_mes);
          END IF;

          IF v_ind = '1' THEN
            IF v_ruc_neti = TRIM(v_cuentas(k).ruc) THEN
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
      o_acred := '1';
      RETURN;
    END IF;

    -- acreditación temprana (solo tipo 001, trabajador activo y distinto de 22)
    IF p_neti.tipo = '001'
       AND NVL(TRIM(p_neti.tip_trab), 'x') <> '22'
       AND NVL(TRIM(p_neti.estado), 'x')   =  '1' THEN
      IF c_mismo = 2 OR nc_mismo_t >= 3 THEN
        p_neti.ind_mult := '0';
        o_acred := '1';
        RETURN;
      END IF;
      IF (c_mismo_t + c_dif_t) = 2 OR (nc_mismo_t + nc_dif_t) >= 3 THEN
        p_neti.ind_mult := '1';
        o_acred := '1';
        RETURN;
      END IF;
    END IF;
  END;

  ------------------------------------------------------------------
  -- Procedure principal
  ------------------------------------------------------------------
  PROCEDURE SP_VERIFICAR_ACREDITACION (
    p_tip_doc    IN  VARCHAR2,
    p_num_doc    IN  VARCHAR2,
    p_ruc        IN  VARCHAR2 DEFAULT NULL,
    p_ddjj_json  IN  CLOB     DEFAULT NULL,
    o_estados    OUT SYS_REFCURSOR,
    o_rucs_ddjj  OUT SYS_REFCURSOR,
    o_cod_error  OUT NUMBER,
    o_msg_error  OUT VARCHAR2
  ) IS
    v_ruc      VARCHAR2(30) := TRIM(p_ruc);
    v_solo_uno BOOLEAN    := (TRIM(p_ruc) IS NOT NULL);
    v_ctx      t_ctx;
    v_neti     t_neti;
    v_vacio    t_neti;
    v_res      T_LST_ESTADO_ACRED := T_LST_ESTADO_ACRED();
    v_pend     T_LST_RUC;
    v_acred    VARCHAR2(1);
    v_hay      BOOLEAN := FALSE;

    CURSOR c_vinc IS
      SELECT cod_empl, cod_persona, num_ruc
        FROM (
              SELECT v."cod_empl" AS cod_empl, p."cod_persona" AS cod_persona, e."num_ruc" AS num_ruc, 1 AS ord
                FROM T6129PERSONA p
                JOIN T6137VINLAB v ON (v."cod_persona" = p."cod_persona")
                JOIN T6105EMPL e   ON (e."cod_empl" = v."cod_empl")
               WHERE p."cod_tipidenti" = p_tip_doc
                 AND p."num_docide" = p_num_doc
                 AND (v_ruc IS NULL OR e."num_ruc" = v_ruc)
              UNION ALL
              SELECT v."cod_empl", p."cod_persona", e."num_ruc", 2
                FROM T6129PERSONA p
                JOIN T6137VINLAB v ON (v."cod_persona" = p."cod_persona")
                JOIN T6105EMPL e   ON (e."cod_empl" = v."cod_empl")
               WHERE p."cod_tipidenti_alt" = p_tip_doc
                 AND p."num_docident_alt" = RPAD(p_num_doc, 15)
                 AND (v_ruc IS NULL OR e."num_ruc" = v_ruc)
             )
       ORDER BY ord;

    PROCEDURE abrir_cursores IS
    BEGIN
      IF NOT o_estados%ISOPEN THEN
        OPEN o_estados FOR
          SELECT ruc, acreditado, ind_multiplicidad, tributo, tipo_acreditacion, tipo_atencion
            FROM TABLE(v_res);
      END IF;
      IF NOT o_rucs_ddjj%ISOPEN THEN
        OPEN o_rucs_ddjj FOR
          SELECT COLUMN_VALUE AS ruc FROM TABLE(v_pend);
      END IF;
    END;
  BEGIN
    o_cod_error := 0;
    o_msg_error := NULL;
    v_pend := T_LST_RUC();

    -- ---------- validaciones (antes en AfiliacionHelper.mensajeError) ----------
    IF TRIM(p_tip_doc) IS NULL THEN
      o_cod_error := 1;
      o_msg_error := 'Tipo documento no debe ser nulo';
      abrir_cursores;
      RETURN;
    END IF;
    IF TRIM(p_num_doc) IS NULL THEN
      o_cod_error := 1;
      o_msg_error := 'Número documento no debe ser nulo';
      abrir_cursores;
      RETURN;
    END IF;

    -- ---------- contexto ----------
    v_ctx.tip_doc    := p_tip_doc;
    v_ctx.num_doc    := p_num_doc;
    v_ctx.per_ini    := TO_CHAR(ADD_MONTHS(TRUNC(SYSDATE, 'MM'), -6), 'YYYYMM');
    v_ctx.per_fin    := TO_CHAR(SYSDATE, 'YYYYMM');
    v_ctx.cuentas_ok := FALSE;
    v_ctx.ddjj_ok    := FALSE;
    v_ctx.rucs_pend  := T_LST_RUC();

    -- DDJJ enviadas por Java (solo AAA)
    IF p_ddjj_json IS NOT NULL THEN
      SELECT TRIM(j.periodo), TRIM(j.tributo), TO_DATE(SUBSTR(j.fec, 1, 10), 'YYYY-MM-DD'),
             j.mto_pagar, j.mto_pagado, j.cheque
        BULK COLLECT INTO v_ctx.ddjj
        FROM JSON_TABLE(p_ddjj_json, '$[*]'
               COLUMNS (
                 seq        FOR ORDINALITY,
                 periodo    VARCHAR2(10) PATH '$.declaredPeriod',
                 tributo    VARCHAR2(10) PATH '$.tributeCode',
                 fec        VARCHAR2(30) PATH '$.submissionDate',
                 mto_pagar  NUMBER       PATH '$.amountToPay',
                 mto_pagado NUMBER       PATH '$.paidAmount',
                 cheque     VARCHAR2(10) PATH '$.rejectedCheckIndicator'
               )) j
       ORDER BY j.seq;
      v_ctx.ddjj_ok := TRUE;
    END IF;

    -- ---------- vínculos ----------
    FOR r IN c_vinc LOOP
      v_hay  := TRUE;
      v_neti := v_vacio;
      v_neti.cod_empl    := r.cod_empl;
      v_neti.cod_persona := r.cod_persona;
      v_neti.ruc         := CASE WHEN v_solo_uno THEN v_ruc ELSE r.num_ruc END;

      p_cargar_neti(v_neti);

      v_acred := '0';
      -- esValidoParaCalificacion: activo, o baja de trabajador 22/36/39
      IF NVL(TRIM(v_neti.estado), 'x') = '1' OR TRIM(v_neti.tip_trab) IN ('22', '39', '36') THEN
        p_resolver_tipo(v_neti.tip_trab, v_neti.cod_regimen, v_neti.tipo, v_neti.tributo);
        IF v_neti.tipo IS NOT NULL THEN
          p_evaluar(v_ctx, v_neti, v_acred);
        END IF;
      END IF;

      v_res.EXTEND;
      IF v_acred = '1' THEN
        v_res(v_res.LAST) := T_ESTADO_ACRED(
          v_neti.ruc,
          '1',
          CASE WHEN v_neti.ind_mult = '1' THEN 'SI' ELSE 'NO' END,
          f_desc_tributo(v_neti.tributo),
          f_desc_tipo(v_neti.tipo),
          CASE WHEN v_neti.cod_eps IS NOT NULL THEN '02-Capa Compleja'
               ELSE '01-Capa Simple y Compleja' END);
      ELSE
        v_res(v_res.LAST) := T_ESTADO_ACRED(v_neti.ruc, '0', NULL, NULL, NULL, NULL);
      END IF;

      EXIT WHEN v_solo_uno;       -- con RUC se evalúa solo el primer vínculo
    END LOOP;

    -- con RUC y sin vínculo: respuesta vacía (igual que el "new EstadoAcreditacionDTO()" anterior)
    IF v_solo_uno AND NOT v_hay THEN
      v_res.EXTEND;
      v_res(v_res.LAST) := T_ESTADO_ACRED(NULL, '0', NULL, NULL, NULL, NULL);
    END IF;

    v_pend := v_ctx.rucs_pend;
    abrir_cursores;

  EXCEPTION
    WHEN OTHERS THEN
      o_cod_error := -1;
      o_msg_error := SUBSTR(SQLERRM, 1, 500);
      abrir_cursores;
  END SP_VERIFICAR_ACREDITACION;

END PKG_ACREDITACION;
/

-- ---------------------------------------------------------------------
-- 4. Prueba manual (SQL Developer / SQL*Plus)
-- ---------------------------------------------------------------------
/*
SET SERVEROUTPUT ON
DECLARE
  v_est  SYS_REFCURSOR;
  v_ruc  SYS_REFCURSOR;
  v_cod  NUMBER;
  v_msg  VARCHAR2(500);
  r_est  T_ESTADO_ACRED := T_ESTADO_ACRED(NULL,NULL,NULL,NULL,NULL,NULL);
  v_r    VARCHAR2(30);
BEGIN
  PKG_ACREDITACION.SP_VERIFICAR_ACREDITACION('01', '12345678', NULL, NULL, v_est, v_ruc, v_cod, v_msg);
  DBMS_OUTPUT.PUT_LINE('cod=' || v_cod || ' msg=' || v_msg);
  LOOP
    FETCH v_est INTO r_est.RUC, r_est.ACREDITADO, r_est.IND_MULTIPLICIDAD,
                     r_est.TRIBUTO, r_est.TIPO_ACREDITACION, r_est.TIPO_ATENCION;
    EXIT WHEN v_est%NOTFOUND;
    DBMS_OUTPUT.PUT_LINE(r_est.RUC || ' | ' || r_est.ACREDITADO || ' | ' ||
                         r_est.IND_MULTIPLICIDAD || ' | ' || r_est.TRIBUTO || ' | ' ||
                         r_est.TIPO_ACREDITACION || ' | ' || r_est.TIPO_ATENCION);
  END LOOP;
  LOOP
    FETCH v_ruc INTO v_r;
    EXIT WHEN v_ruc%NOTFOUND;
    DBMS_OUTPUT.PUT_LINE('DDJJ pendiente RUC: ' || v_r);
  END LOOP;
END;
/
*/