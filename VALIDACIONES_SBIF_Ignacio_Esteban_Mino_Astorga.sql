/* =========================================================
   VALIDACIONES - ACTIVIDAD SUMATIVA SEMANA 5
   PROGRAMACION DE BASES DE DATOS_001A
   Estudiante: Ignacio Esteban Mino Astorga

   Objetivo:
   Verificar resultados del proceso SBIF ejecutado:
   - Conteos de DETALLE y RESUMEN
   - Consistencia por periodo
   - Revision de datos agregados

   Ejecutar en SQL*Plus despues del proceso principal.
   ========================================================= */

SET LINESIZE 200
SET PAGESIZE 100
SET SERVEROUTPUT ON

PROMPT === VALIDACIONES SBIF ===

PROMPT 1) Conteo registros DETALLE por periodo
SELECT COUNT(*) AS detalle_periodo
FROM detalle_aporte_sbif
WHERE EXTRACT(YEAR FROM fecha_transaccion) = :b_periodo;

PROMPT 2) Conteo registros RESUMEN por periodo
SELECT COUNT(*) AS resumen_periodo
FROM resumen_aporte_sbif
WHERE SUBSTR(mes_anno, 3, 4) = TO_CHAR(:b_periodo);

PROMPT 3) Totales por mes y tipo de transaccion
SELECT mes_anno,
       tipo_transaccion,
       monto_total_transacciones,
       aporte_total_abif
FROM resumen_aporte_sbif
WHERE SUBSTR(mes_anno, 3, 4) = TO_CHAR(:b_periodo)
ORDER BY mes_anno, tipo_transaccion;

PROMPT 4) Muestra primeras 10 filas de DETALLE
SELECT numrun,
       dvrun,
       nro_tarjeta,
       nro_transaccion,
       fecha_transaccion,
       tipo_transaccion,
       monto_transaccion,
       aporte_sbif
FROM detalle_aporte_sbif
WHERE EXTRACT(YEAR FROM fecha_transaccion) = :b_periodo
ORDER BY fecha_transaccion, numrun
FETCH FIRST 10 ROWS ONLY;

PROMPT === FIN VALIDACIONES SBIF ===
