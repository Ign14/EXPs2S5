/* =====================================================================
   PROGRAMACION DE BASES DE DATOS_001A
   ACTIVIDAD SUMATIVA – SEMANA 5 (PL/SQL – Cursores + Excepciones)
   CASO:  ALL THE BEST - APORTE SBIF (Avance y Súper Avance)
   Nombre : Ignacio Esteban Miño Astorga
   Fecha      : 2026-02-08

   EJECUCIÓN (SQL*Plus / PowerShell):
     sqlplus SUMATIVA_2206_P2/PRY2206.sumativa_2@//localhost:1521/XEPDB1
     @"C:\...\SUMATIVA_S5_SBIF_FINAL_SIN_EVIDENCIAS_Ignacio_Esteban_Mino_Astorga.sql"

   PARAMETRIZACIÓN (BIND):
     :b_periodo = año a procesar (ej. 2026)

   OBJETIVO (según criterios de evaluación):
   - Operadores lógicos y matemáticos (AND, IN, BETWEEN, NVL, ROUND, *, /, <=, etc.)
   - Estructuras de control avanzadas (IF, LOOP, bloque anidado, EXIT WHEN, CASE)
   - Cursores explícitos (SIN parámetro y CON parámetro) con OPEN/FETCH/CLOSE
   - Excepciones predefinidas, no predefinidas (mapeada) y definidas por el usuario
   - Documentación clara del proceso
   - Proceso repetible: TRUNCATE + control de COMMIT/ROLLBACK
   - Almacenamiento en tablas DETALLE_APORTE_SBIF y RESUMEN_APORTE_SBIF
   ===================================================================== */

-- ---------------------------------------------------------------------
-- 0) PARÁMETRO DEL PROCESO (BIND) – SQL*Plus
--    (cambiar año aquí)
-- ---------------------------------------------------------------------
VAR b_periodo NUMBER;
EXEC :b_periodo := 2026;
PRINT b_periodo;

-- Salida por consola (DBMS_OUTPUT)
SET SERVEROUTPUT ON;
SET LINESIZE 200;
SET PAGESIZE 100;

PROMPT === INICIO PROCESO SBIF (DETALLE + RESUMEN) ===

DECLARE
  /* ============================================================
     1) EXCEPCIONES
     ============================================================ */

  -- 1.1) Excepción NO predefinida (mapeada a error Oracle)
  -- ORA-02291: integrity constraint violated - parent key not found
  e_fk_violation EXCEPTION;
  PRAGMA EXCEPTION_INIT(e_fk_violation, -2291);

  -- 1.2) Excepción definida por el usuario (regla de negocio)
  e_monto_invalido EXCEPTION;

  /* ============================================================
     2) PARÁMETROS Y VARIABLES DE CONTROL
     ============================================================ */
  v_periodo NUMBER(4);                  -- año a procesar (bind)
  v_total_esperado   NUMBER := 0;       -- control de integridad del proceso
  v_total_insert_det NUMBER := 0;

  v_porc_aporte NUMBER(5,2) := 0;       -- porcentaje SBIF (tramo)
  v_aporte      NUMBER(12,0) := 0;      -- aporte calculado (monto * %)

  /* ============================================================
     3) CURSORES EXPLÍCITOS
     ============================================================ */

  -- 3.1) Cursor SIN parámetro: transacciones SBIF del año
  CURSOR c_transac IS
    SELECT
      c.numrun,
      c.dvrun,
      tc.nro_tarjeta,
      t.nro_transaccion,
      t.fecha_transaccion,
      t.cod_tptran_tarjeta,
      tt.nombre_tptran_tarjeta AS tipo_transaccion,
      t.monto_total_transaccion AS monto_total
    FROM transaccion_tarjeta_cliente t
    JOIN tarjeta_cliente tc ON tc.nro_tarjeta = t.nro_tarjeta
    JOIN cliente c          ON c.numrun = tc.numrun
    JOIN tipo_transaccion_tarjeta tt ON tt.cod_tptran_tarjeta = t.cod_tptran_tarjeta
    WHERE EXTRACT(YEAR FROM t.fecha_transaccion) = v_periodo
      AND t.cod_tptran_tarjeta IN (102, 103) -- 102=Avance; 103=Súper Avance
    ORDER BY t.fecha_transaccion, c.numrun;

  r_trx c_transac%ROWTYPE;

  -- 3.2) Cursor CON parámetro: buscar el % SBIF según monto (tabla TRAMO_APORTE_SBIF)
  CURSOR c_tramo (p_monto NUMBER) IS
    SELECT porc_aporte_sbif
    FROM tramo_aporte_sbif
    WHERE p_monto BETWEEN tramo_inf_av_sav AND tramo_sup_av_sav;

  v_tramo_porc tramo_aporte_sbif.porc_aporte_sbif%TYPE;

  /* ============================================================
     4) ACUMULADORES PARA RESUMEN (por mes y tipo)
        - Associative arrays (INDEX BY)
        - Uso de EXISTS para evitar NO_DATA_FOUND al leer clave no existente
     ============================================================ */
  TYPE t_map IS TABLE OF NUMBER INDEX BY VARCHAR2(100);
  m_monto  t_map;  -- monto total por clave
  m_aporte t_map;  -- aporte total por clave

  v_key      VARCHAR2(100);
  v_mes_anno VARCHAR2(6);

BEGIN
  /* ============================================================
     5) VALIDACIÓN DE BIND
     ============================================================ */
  IF :b_periodo IS NULL THEN
    RAISE_APPLICATION_ERROR(-20020, 'Debe definir :b_periodo (año) antes de ejecutar.');
  END IF;

  v_periodo := :b_periodo;

  DBMS_OUTPUT.PUT_LINE('Periodo usado: ' || v_periodo);

  /* ============================================================
     6) PROCESO REPETIBLE: TRUNCATE TABLAS DE SALIDA
     ============================================================ */
  EXECUTE IMMEDIATE 'TRUNCATE TABLE DETALLE_APORTE_SBIF';
  EXECUTE IMMEDIATE 'TRUNCATE TABLE RESUMEN_APORTE_SBIF';

  /* ============================================================
     7) CONTROL DE INTEGRIDAD: TOTAL ESPERADO
     ============================================================ */
  SELECT COUNT(*)
    INTO v_total_esperado
  FROM transaccion_tarjeta_cliente t
  WHERE EXTRACT(YEAR FROM t.fecha_transaccion) = v_periodo
    AND t.cod_tptran_tarjeta IN (102, 103);

  DBMS_OUTPUT.PUT_LINE('Total esperado SBIF: ' || v_total_esperado);

  /* ============================================================
     8) PROCESAMIENTO MASIVO (OPEN / FETCH / CLOSE)
        - Cálculo de tramo en bloque anidado
        - Insert en DETALLE
        - Acumulación para RESUMEN
     ============================================================ */
  OPEN c_transac;
  LOOP
    FETCH c_transac INTO r_trx;
    EXIT WHEN c_transac%NOTFOUND;

    -- 8.1) Excepción definida por usuario: monto inválido (operador lógico y matemático)
    IF r_trx.monto_total <= 0 THEN
      RAISE e_monto_invalido;
    END IF;

    -- 8.2) Clave para resumen: MMYYYY|COD_TIPO
    v_mes_anno := TO_CHAR(r_trx.fecha_transaccion, 'MMYYYY');
    v_key := v_mes_anno || '|' || r_trx.cod_tptran_tarjeta;

    /* ------------------------------------------------------------
       8.3) Bloque anidado:
            - Usa cursor con parámetro (c_tramo)
            - Maneja excepción predefinida NO_DATA_FOUND
            - Maneja excepción no predefinida mapeada e_fk_violation
            - WHEN OTHERS para continuidad del proceso
            - Cierre seguro del cursor con %ISOPEN (robustez)
       ------------------------------------------------------------ */
    BEGIN
      v_porc_aporte := 0;
    
      OPEN c_tramo(r_trx.monto_total);
      FETCH c_tramo INTO v_tramo_porc;
    
      IF c_tramo%NOTFOUND THEN
        -- Excepción predefinida: no hay tramo para ese monto
        CLOSE c_tramo;
        RAISE NO_DATA_FOUND;
      END IF;
    
      CLOSE c_tramo;
    
      v_porc_aporte := v_tramo_porc;
    
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        IF c_tramo%ISOPEN THEN
          CLOSE c_tramo;
        END IF;
        v_porc_aporte := 0;
    
      WHEN e_fk_violation THEN
        IF c_tramo%ISOPEN THEN
          CLOSE c_tramo;
        END IF;
        v_porc_aporte := 0;
    
      WHEN OTHERS THEN
        IF c_tramo%ISOPEN THEN
          CLOSE c_tramo;
        END IF;
        v_porc_aporte := 0;
        -- (Opcional) trazabilidad:
        -- DBMS_OUTPUT.PUT_LINE('Error tramo: '||SQLCODE||' - '||SQLERRM);
    END;

    -- 8.4) Cálculo aporte en PL/SQL (operación matemática)
    v_aporte := ROUND(r_trx.monto_total * (v_porc_aporte / 100), 0);

    -- 8.5) Insert DETALLE (almacenamiento con formato adecuado)
    INSERT INTO detalle_aporte_sbif
      (numrun, dvrun, nro_tarjeta, nro_transaccion, fecha_transaccion,
       tipo_transaccion, monto_transaccion, aporte_sbif)
    VALUES
      (r_trx.numrun, r_trx.dvrun, r_trx.nro_tarjeta, r_trx.nro_transaccion, r_trx.fecha_transaccion,
       r_trx.tipo_transaccion, r_trx.monto_total, v_aporte);

    v_total_insert_det := v_total_insert_det + 1;

    -- 8.6) Acumulación para RESUMEN (control con EXISTS)
    IF m_monto.EXISTS(v_key) THEN
      m_monto(v_key)  := m_monto(v_key)  + r_trx.monto_total;
      m_aporte(v_key) := m_aporte(v_key) + v_aporte;
    ELSE
      m_monto(v_key)  := r_trx.monto_total;
      m_aporte(v_key) := v_aporte;
    END IF;

  END LOOP;
  CLOSE c_transac;

  DBMS_OUTPUT.PUT_LINE('Detalle insertado: ' || v_total_insert_det);

  /* ============================================================
     9) GENERACIÓN RESUMEN + CONTROL COMMIT/ROLLBACK
        - Se confirma SOLO si el proceso está completo
     ============================================================ */
  IF v_total_insert_det = v_total_esperado THEN
    v_key := m_monto.FIRST;
    WHILE v_key IS NOT NULL LOOP
      v_mes_anno := SUBSTR(v_key, 1, 6);

      INSERT INTO resumen_aporte_sbif
        (mes_anno, tipo_transaccion, monto_total_transacciones, aporte_total_abif)
      VALUES
        (v_mes_anno,
         CASE SUBSTR(v_key, INSTR(v_key,'|')+1)
           WHEN '102' THEN 'Avance en Efectivo'
           WHEN '103' THEN 'Súper Avance en Efectivo'
         END,
         ROUND(m_monto(v_key), 0),
         ROUND(m_aporte(v_key), 0));

      v_key := m_monto.NEXT(v_key);
    END LOOP;

    COMMIT;
    DBMS_OUTPUT.PUT_LINE('COMMIT OK. Proceso finalizado correctamente.');

  ELSE
    ROLLBACK;
    RAISE_APPLICATION_ERROR(
      -20001,
      'Proceso incompleto: insertadas '||v_total_insert_det||' de '||v_total_esperado||'.'
    );
  END IF;

EXCEPTION
  WHEN e_monto_invalido THEN
    -- Excepción definida por usuario: aborta el proceso completo (rollback)
    ROLLBACK;
    RAISE_APPLICATION_ERROR(-20002, 'Monto total inválido (<=0). Proceso revertido.');

  WHEN DUP_VAL_ON_INDEX THEN
    -- Excepción predefinida adicional (si la PK/UK se viola en DETALLE)
    ROLLBACK;
    RAISE_APPLICATION_ERROR(-20003, 'Registro duplicado en tabla de detalle. Proceso revertido.');

  WHEN OTHERS THEN
    -- Control general: rollback y re-lanzar
    ROLLBACK;
    RAISE;
END;
/

PROMPT === FIN PROCESO SBIF ===
