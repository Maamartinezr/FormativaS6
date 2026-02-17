-- Formativa S6: Creando Procedimientos y Funciones almacenadas
-- Caso: Administración Integral de Edificios AINTEGRAEDI

SET SERVEROUTPUT ON;

-- 1. Procedimiento para insertar registros en tabla pago cero
------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_insertar_pago_cero(
    p_anno_mes_pcgc              IN NUMBER,
    p_id_edif                    IN NUMBER,
    p_nombre_edif                IN VARCHAR2,
    p_run_admin                  IN VARCHAR2,
    p_nombre_admin               IN VARCHAR2,
    p_nro_depto                  IN NUMBER,
    p_run_resp                   IN VARCHAR2,
    p_nombre_resp                IN VARCHAR2,
    p_valor_multa                IN NUMBER,
    p_observacion                IN VARCHAR2
)
IS
BEGIN

    -- Se inserta la informacion del departamento que no ha realizado ningun pago del gasto comun.
    INSERT INTO GASTO_COMUN_PAGO_CERO
    VALUES(
        p_anno_mes_pcgc,
        p_id_edif,
        p_nombre_edif,
        p_run_admin,
        p_nombre_admin,
        p_nro_depto,
        p_run_resp,
        p_nombre_resp,
        p_valor_multa,
        p_observacion
    );

EXCEPTION
    WHEN DUP_VAL_ON_INDEX THEN
        DBMS_OUTPUT.PUT_LINE('El registro ya existe en gasto_comun_pago_cero.');

    WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('Error al insertar en gasto_comun_pago_cero: ' || SQLERRM);
END;
/


-- 2. Procedimiento principal de procesamiento
------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE sp_procesar_no_pago(
    p_anno_mes_proceso IN NUMBER,
    p_valor_uf         IN NUMBER,
    p_ins              OUT NUMBER,
    p_upd              OUT NUMBER,
    p_log              OUT VARCHAR2
)
IS

    v_fecha_proceso DATE;
    v_fecha_anterior DATE;
    v_fecha_dos_meses DATE;

    v_periodo_anterior NUMBER;
    v_periodo_dos_meses NUMBER;

    v_existe_pago NUMBER;
    v_multa NUMBER;
    v_observacion VARCHAR2(200);

    v_contador NUMBER := 0;
    v_actualizados NUMBER := 0;

    CURSOR c_departamentos IS
        SELECT  gc.id_edif,
                e.nombre_edif,
                a.numrun_adm || '-' || a.dvrun_adm run_admin,
                a.pnombre_adm || ' ' || a.appaterno_adm || ' ' || a.apmaterno_adm nombre_admin,
                gc.nro_depto,
                r.numrun_rpgc || '-' || r.dvrun_rpgc run_resp,
                r.pnombre_rpgc || ' ' || r.appaterno_rpgc || ' ' || r.apmaterno_rpgc nombre_resp
        FROM GASTO_COMUN gc
        INNER JOIN EDIFICIO e 
            ON gc.id_edif = e.id_edif
        INNER JOIN ADMINISTRADOR a 
            ON e.numrun_adm = a.numrun_adm
        INNER JOIN RESPONSABLE_PAGO_GASTO_COMUN r 
            ON gc.numrun_rpgc = r.numrun_rpgc
        WHERE gc.anno_mes_pcgc = v_periodo_anterior
        ORDER BY e.nombre_edif, gc.nro_depto;

BEGIN

    DBMS_OUTPUT.PUT_LINE('Inicio del proceso de departamentos sin pago.');

    SAVEPOINT inicio_proceso;

    v_fecha_proceso := TO_DATE(p_anno_mes_proceso || '01','YYYYMMDD');
    v_fecha_anterior := ADD_MONTHS(v_fecha_proceso,-1);
    v_fecha_dos_meses := ADD_MONTHS(v_fecha_proceso,-2);

    v_periodo_anterior := TO_NUMBER(TO_CHAR(v_fecha_anterior,'YYYYMM'));
    v_periodo_dos_meses := TO_NUMBER(TO_CHAR(v_fecha_dos_meses,'YYYYMM'));

    FOR reg IN c_departamentos LOOP

        SELECT COUNT(*)
        INTO v_existe_pago
        FROM PAGO_GASTO_COMUN
        WHERE anno_mes_pcgc = v_periodo_anterior
        AND id_edif = reg.id_edif
        AND nro_depto = reg.nro_depto;

        IF v_existe_pago = 0 THEN

            SELECT COUNT(*)
            INTO v_existe_pago
            FROM PAGO_GASTO_COMUN
            WHERE anno_mes_pcgc = v_periodo_dos_meses
            AND id_edif = reg.id_edif
            AND nro_depto = reg.nro_depto;

            IF v_existe_pago = 0 THEN
                v_multa := p_valor_uf * 4;
                v_observacion := 'Se realizara el corte del combustible y agua a contar del '
                                 || TO_CHAR(v_fecha_proceso,'DD/MM/YYYY');
            ELSE
                v_multa := p_valor_uf * 2;
                v_observacion := 'Se realizara aviso de corte del combustible y agua';
            END IF;

            UPDATE GASTO_COMUN
            SET multa_gc = v_multa
            WHERE anno_mes_pcgc = p_anno_mes_proceso
            AND id_edif = reg.id_edif
            AND nro_depto = reg.nro_depto;

            v_actualizados := v_actualizados + SQL%ROWCOUNT;

            sp_insertar_pago_cero(
                p_anno_mes_proceso,
                reg.id_edif,
                reg.nombre_edif,
                reg.run_admin,
                reg.nombre_admin,
                reg.nro_depto,
                reg.run_resp,
                reg.nombre_resp,
                v_multa,
                v_observacion
            );

            v_contador := v_contador + 1;

        END IF;

    END LOOP;

    COMMIT;

    p_ins := v_contador;
    p_upd := v_actualizados;

    p_log := 'Proceso finalizado correctamente. Departamentos sin pago: '
             || v_contador;

    DBMS_OUTPUT.PUT_LINE('Transaccion confirmada correctamente.');

EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK TO inicio_proceso;

        p_ins := 0;
        p_upd := 0;
        p_log := 'Error en el proceso: ' || SQLERRM;

        DBMS_OUTPUT.PUT_LINE('Se realizo rollback de la transaccion.');
        DBMS_OUTPUT.PUT_LINE('Error general del proceso: ' || SQLERRM);

END;
/

-- 3. Reinicio de datos antes de ejecutar prueba
------------------------------------------------------------------

-- Se eliminan registros anteriores de pago cero.
TRUNCATE TABLE GASTO_COMUN_PAGO_CERO;

-- Se reinician multas en gasto comun.
UPDATE GASTO_COMUN
SET multa_gc = 0;

COMMIT;

-- 4. Simulacion ejecucion para mayo del año actual
--------------------------------------------------------------------------------
DECLARE
  v_periodo_mayo   NUMBER := TO_NUMBER(TO_CHAR(SYSDATE,'YYYY')||'05');
  v_uf             NUMBER := 29509;
  v_ins            NUMBER;
  v_upd            NUMBER;
  v_log            VARCHAR2(32767);
BEGIN

  sp_procesar_no_pago(
    p_anno_mes_proceso => v_periodo_mayo,
    p_valor_uf         => v_uf,
    p_ins              => v_ins,
    p_upd              => v_upd,
    p_log              => v_log
  );

  DBMS_OUTPUT.PUT_LINE('Periodo procesado: '||v_periodo_mayo);
  DBMS_OUTPUT.PUT_LINE('Insertados en GASTO_COMUN_PAGO_CERO: '||v_ins);
  DBMS_OUTPUT.PUT_LINE('Actualizados en GASTO_COMUN: '||v_upd);
  DBMS_OUTPUT.PUT_LINE('--- LOG ---');
  DBMS_OUTPUT.PUT_LINE(v_log);

EXCEPTION
  WHEN OTHERS THEN
    DBMS_OUTPUT.PUT_LINE('Fallo en la prueba: '||SQLERRM);
END;
/


-- 5. Consultas de verificacíon
--------------------------------------------------------------------------------
-- 5.1 Se visualizan registros generados en tabla pago cero.
SELECT
       anno_mes_pcgc,
       id_edif,
       nombre_edif,
       TO_CHAR(
           TO_NUMBER(SUBSTR(run_administrador,1,INSTR(run_administrador,'-')-1)),
           'FM999G999G999'
       )
       || '-' ||
       SUBSTR(run_administrador,INSTR(run_administrador,'-')+1) AS RUN_ADMINISTRADOR,
       INITCAP(nombre_admnistrador) AS NOMBRE_ADMINISTRADOR,
       nro_depto,
       TO_CHAR(
           TO_NUMBER(SUBSTR(run_responsable_pago_gc,1,INSTR(run_responsable_pago_gc,'-')-1)),
           'FM999G999G999'
       )
       || '-' ||
       SUBSTR(run_responsable_pago_gc,INSTR(run_responsable_pago_gc,'-')+1) AS RUN_RESPONSABLE_PAGO_GC,
       INITCAP(nombre_responsable_pago_gc) AS NOMBRE_RESPONSABLE_PAGO_GC,
       INITCAP(observacion) AS OBSERVACION
FROM GASTO_COMUN_PAGO_CERO
ORDER BY nombre_edif, nro_depto;

-- 5.2 Se visualizan multas actualizadas.
SELECT
    anno_mes_pcgc  AS ANNO_MES_PCGC,
    id_edif        AS ID_EDIF,
    nro_depto      AS NRO_DEPTO,
    fecha_desde_gc AS FECHA_DESDE_GC,
    fecha_hasta_gc AS FECHA_HASTA_GC,
    monto_total_gc AS MONTO_TOTAL_GC
FROM GASTO_COMUN
WHERE multa_gc > 0
ORDER BY id_edif, nro_depto;



