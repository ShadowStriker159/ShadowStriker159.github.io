-- =====================================================================
-- Bases de Datos 2 · Taller integrador — MercaAndes
-- 03_sql_avanzado_ESCRIBA.sql
--
-- Este archivo contiene SOLO las consultas que el archivo original
-- 03_sql_avanzado.sql pide ESCRIBIR.
-- =====================================================================


-- #####################################################################
-- ESCRIBA 3.1  
--
--  La misma consulta, pero mostrando además qué porcentaje
--  representa cada producto sobre el total facturado de su categoría.
--  Use RATIO_TO_REPORT o una función de ventana con SUM() OVER.
-- #####################################################################

WITH ventas AS (
  SELECT pr.id_categoria,
         pr.id_producto,
         pr.nombre,
         SUM(d.cantidad * d.precio_unit) AS facturado
    FROM pedido p
    JOIN pedido_detalle d  ON d.id_pedido    = p.id_pedido
    JOIN producto       pr ON pr.id_producto = d.id_producto
   WHERE p.fecha_pedido >= DATE '2026-01-01'
     AND p.fecha_pedido <  DATE '2027-01-01'
     AND p.estado <> 'ANULADO'
   GROUP BY pr.id_categoria, pr.id_producto, pr.nombre
)
SELECT id_categoria,
       nombre,
       facturado,
       puesto,
       ROUND(porcentaje_categoria * 100, 2) AS pct_sobre_categoria
  FROM (SELECT v.*,
               DENSE_RANK() OVER (PARTITION BY id_categoria
                                  ORDER BY facturado DESC)      AS puesto,
             
               RATIO_TO_REPORT(facturado) OVER (PARTITION BY id_categoria)
                                                                 AS porcentaje_categoria
          FROM ventas v)
 WHERE puesto <= 3
 ORDER BY id_categoria, puesto;


-- #####################################################################
-- ESCRIBA 3.2 
--  Agregue una columna con el promedio móvil de los
--  últimos 3 meses (mes actual y los dos anteriores).
-- #####################################################################

WITH mensual AS (
  SELECT TRUNC(fecha_pedido, 'MM') AS mes,
         SUM(total)                AS ventas,
         COUNT(*)                  AS pedidos
    FROM pedido
   WHERE fecha_pedido >= DATE '2026-01-01'
     AND fecha_pedido <  DATE '2027-01-01'
     AND estado <> 'ANULADO'
   GROUP BY TRUNC(fecha_pedido, 'MM')
)
SELECT TO_CHAR(mes,'YYYY-MM')                                    AS mes,
       pedidos,
       ROUND(ventas)                                             AS ventas,
       ROUND(SUM(ventas) OVER (ORDER BY mes
             ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW))  AS acumulado,
       ROUND(LAG(ventas) OVER (ORDER BY mes))                    AS mes_anterior,
       ROUND(100 * (ventas - LAG(ventas) OVER (ORDER BY mes))
                 / NULLIF(LAG(ventas) OVER (ORDER BY mes), 0), 1) AS var_pct,
       -- Promedio de las ventas del mes actual y los 2 anteriores.
       -- En los primeros meses del año el promedio se calcula con
       -- menos de 3 valores (Oracle simplemente usa los que existan).
       ROUND(AVG(ventas) OVER (ORDER BY mes
             ROWS BETWEEN 2 PRECEDING AND CURRENT ROW))          AS promedio_movil_3m
  FROM mensual
 ORDER BY mes;


-- #####################################################################
-- ESCRIBA 3.3  (dentro del Ejercicio 3.4 — Jerarquías: CTE recursiva)
--
--  Facturación total de 2026 por categoría RAÍZ.
--  Es decir: las ventas de "Portátiles" deben sumar dentro de
--  "Tecnología". Use la CTE recursiva para resolver a qué raíz pertenece
--  cada categoría hoja, y únala con las ventas.
-- #####################################################################

WITH arbol_raiz (id_categoria, id_categoria_raiz, nombre_raiz) AS (
  -- Caso base: las categorías raíz son su propia raíz.
  SELECT id_categoria, id_categoria, nombre
    FROM categoria
   WHERE id_padre IS NULL
  UNION ALL
  -- Caso recursivo: cada hijo hereda la raíz de su padre.
  SELECT c.id_categoria, a.id_categoria_raiz, a.nombre_raiz
    FROM categoria c
    JOIN arbol_raiz a ON c.id_padre = a.id_categoria
)
SELECT ar.nombre_raiz                              AS categoria_raiz,
       ROUND(SUM(d.cantidad * d.precio_unit))      AS facturado_2026
  FROM pedido p
  JOIN pedido_detalle d  ON d.id_pedido    = p.id_pedido
  JOIN producto       pr ON pr.id_producto = d.id_producto
  JOIN arbol_raiz      ar ON ar.id_categoria = pr.id_categoria
 WHERE p.fecha_pedido >= DATE '2026-01-01'
   AND p.fecha_pedido <  DATE '2027-01-01'
   AND p.estado <> 'ANULADO'
 GROUP BY ar.nombre_raiz
 ORDER BY facturado_2026 DESC;


-- #####################################################################
-- ESCRIBA 3.4  (dentro del Ejercicio 3.5 — MERGE)
--  Modifique el MERGE para que además registre en la
--  cláusula WHEN MATCHED ... DELETE las filas de inventario que queden
--  en cero y estén en una bodega distinta de la 1.
-- #####################################################################

MERGE INTO inventario i
USING (SELECT id_producto, id_bodega, SUM(delta) AS delta
         FROM ajuste_inventario
        GROUP BY id_producto, id_bodega) a
   ON (i.id_producto = a.id_producto AND i.id_bodega = a.id_bodega)
 WHEN MATCHED THEN
   UPDATE SET i.disponible = GREATEST(i.disponible + a.delta, 0),
              i.version    = i.version + 1
   DELETE WHERE (i.disponible = 0 AND i.id_bodega <> 1)
 WHEN NOT MATCHED THEN
   INSERT (i.id_producto, i.id_bodega, i.disponible, i.reservado, i.version)
   VALUES (a.id_producto, a.id_bodega, GREATEST(a.delta, 0), 0, 0);

COMMIT;


-- #####################################################################
-- ESCRIBA 3.5  (dentro del Ejercicio 3.6 — PIVOT y LISTAGG)
--  Un informe de "clientes en riesgo": clientes PREMIUM
--  cuyo último pedido tiene más de 120 días, mostrando cuántos días
--  llevan sin comprar y cuánto facturaron históricamente.
-- #####################################################################

WITH ultimo_pedido AS (
  SELECT id_cliente, MAX(fecha_pedido) AS fecha_ultimo_pedido
    FROM pedido
   GROUP BY id_cliente
),
historico AS (
  SELECT id_cliente, SUM(total) AS facturado_historico
    FROM pedido
   WHERE estado <> 'ANULADO'
   GROUP BY id_cliente
)
SELECT c.id_cliente,
       c.nombre,
       up.fecha_ultimo_pedido,
       TRUNC(SYSDATE - up.fecha_ultimo_pedido)  AS dias_sin_comprar,
       ROUND(h.facturado_historico)             AS facturado_historico
  FROM cliente c
  JOIN ultimo_pedido up ON up.id_cliente = c.id_cliente
  JOIN historico     h  ON h.id_cliente  = c.id_cliente
 WHERE c.segmento = 'PREMIUM'
   AND up.fecha_ultimo_pedido < SYSDATE - 120
 ORDER BY dias_sin_comprar DESC;




-- =====================================================================
-- Bases de Datos 2 · Taller integrador — MercaAndes
-- 04_reto.sql   Reto final (25 minutos)
--
-- Trabajen en UNA SOLA CONEXIÓN: la pareja comparte el esquema.
-- Este es el ejercicio que se entrega. Trabajen en pareja.
-- Todo se resuelve con SQL. No se necesita PL/SQL.
-- =====================================================================

-- ---------------------------------------------------------------------
-- EL TICKET
--
--   De:    Jefe de Operaciones, MercaAndes
--   Para:  Equipo de Base de Datos
--   Asunto: URGENTE — problemas en confirmación de pedidos
--
--   "Tenemos tres problemas desde el Black Friday:
--
--    1. Estamos vendiendo más unidades de las que hay en bodega. El
--       inventario del sistema no coincide con el físico y ya nos tocó
--       cancelar 40 pedidos.
--
--    2. Cuando la confirmación falla a la mitad, quedan pedidos en
--       estado PAGADO con el inventario ya descontado, o al revés.
--       Nadie sabe cuáles.
--
--    3. El tablero de la gerencia se demora casi un minuto en abrir.
--
--    Adjunto la secuencia de sentencias que ejecuta la aplicación cada
--    vez que un cliente paga, y la consulta del tablero. Necesitamos un
--    diagnóstico y la corrección."
-- ---------------------------------------------------------------------


-- #####################################################################
-- PIEZA 1 — Lo que ejecuta la aplicación al confirmar un pedido
--
-- La aplicación arma este bloque de sentencias en tiempo de ejecución,
-- una por cada línea del pedido, y las manda en este orden.
-- Aquí está el caso real del pedido 950001, que tiene dos líneas:
-- el producto 100 con 3 unidades y el producto 200 con 2 unidades.
--
-- Ejecútelo tal como está y observe qué hace. NO lo corrija todavía.
-- #####################################################################

-- Deje el inventario en un valor conocido antes de probar
UPDATE inventario SET disponible = 10 WHERE id_producto IN (100,200) AND id_bodega = 1;
UPDATE pedido SET estado = 'CREADO' WHERE id_pedido = 950001;
COMMIT;


--- inicio de lo que ejecuta la aplicación -----------------------------

-- línea 1 del pedido: producto 100, 3 unidades
SELECT disponible FROM inventario WHERE id_producto = 100 AND id_bodega = 1;
--> la aplicación guarda ese número, le resta 3, y escribe el resultado:
UPDATE inventario SET disponible = 7 WHERE id_producto = 100 AND id_bodega = 1;
COMMIT;

-- línea 2 del pedido: producto 200, 2 unidades
SELECT disponible FROM inventario WHERE id_producto = 200 AND id_bodega = 1;
--> la aplicación guarda ese número, le resta 2, y escribe el resultado:
UPDATE inventario SET disponible = 8 WHERE id_producto = 200 AND id_bodega = 1;
COMMIT;

-- y al final marca el pedido
UPDATE pedido SET estado = 'PAGADO' WHERE id_pedido = 950001;
COMMIT;

--- fin de lo que ejecuta la aplicación --------------------------------


-- #####################################################################
-- PIEZA 2 — La consulta del tablero de gerencia
-- #####################################################################

SELECT c.ciudad,
       COUNT(DISTINCT p.id_pedido)              AS pedidos,
       ROUND(SUM(d.cantidad * d.precio_unit))   AS facturado,
       ROUND(AVG(p.total))                      AS ticket
  FROM pedido         p
  JOIN cliente        c ON c.id_cliente  = p.id_cliente
  JOIN pedido_detalle d ON d.id_pedido   = p.id_pedido
 WHERE TO_CHAR(p.fecha_pedido, 'YYYY-MM') = '2026-03'
   AND p.estado <> 'ANULADO'
 GROUP BY c.ciudad
 ORDER BY facturado DESC;


-- #####################################################################
-- LO QUE HAY QUE ENTREGAR
-- #####################################################################
--
-- A. DIAGNÓSTICO  (4 puntos)
--
--    Identifique CUATRO defectos en la secuencia de la PIEZA 1.
--    Para cada uno indique:
--      - qué sentencia o qué parte de la secuencia lo causa
--      - cuál de los tres síntomas del ticket produce
--      - qué pasa en producción con 200 confirmaciones por minuto
--
--    Pista: uno es de concurrencia, uno es de transaccionalidad, uno
--    hace que el problema pase inadvertido, y uno es de rendimiento.
--
--    Para el primero, reprodúzcalo: ejecuten la secuencia desde las DOS
--    conexiones sobre el mismo producto y muestren el resultado.
--
--
-- B. CORRECCIÓN  (4 puntos)
--
--    Reescriba la secuencia usando SQL. Debe cumplir las cuatro cosas:
--      1. que dos confirmaciones simultáneas del mismo producto no
--         puedan perder unidades
--      2. que sea atómica: o se confirma todo el pedido, o nada
--      3. que se note cuando algo no se aplicó, en lugar de pasar en
--         silencio
--      4. que no permita dejar el inventario en negativo
--
--    Debe resolverse con las herramientas que ya vieron hoy:
--      - SELECT ... FOR UPDATE   (parte 1)
--      - UPDATE ... SET col = col - n
--      - MERGE                   (parte 3)
--      - un solo COMMIT al final
--      - la restricción CHECK que ya tiene la tabla INVENTARIO
--
--    Demuéstrelo: ejecute su versión desde las DOS conexiones al mismo
--    tiempo sobre el mismo producto y muestre que el resultado es
--    correcto. Documente cómo lo probó.
--
--
-- C. OPTIMIZACIÓN DE LA CONSULTA  (1 punto)
--
--      - Capture el plan actual y anote COST y consistent gets
--      - Identifique qué impide el uso del índice
--      - Reescriba la consulta y/o cree el índice necesario
--      - Capture el plan nuevo y anote la mejora
--      - Justifique el índice: qué consulta lo usa y por qué no bastaba
--        con los que ya existen
--
--
-- D. UNA RECOMENDACIÓN  (1 punto)
--
--    En un párrafo: ¿qué le diría al jefe de Operaciones para que este
--    problema no vuelva a aparecer? No hable de esta consulta ni de
--    estas sentencias: hable de la práctica que hay que cambiar.
--
--
-- FORMATO DE ENTREGA
--   Un archivo .sql con la secuencia corregida y la consulta optimizada,
--   más un documento corto con las respuestas a A y D y las capturas de
--   los planes de ejecución del punto C.
-- #####################################################################


-- ---------------------------------------------------------------------
-- Zona de trabajo: escriba aquí su versión corregida
-- ---------------------------------------------------------------------




SELECT i.id_producto, i.disponible
  FROM inventario i
  JOIN pedido_detalle d ON d.id_producto = i.id_producto AND i.id_bodega = 1
 WHERE d.id_pedido = 950001
 ORDER BY i.id_producto
   FOR UPDATE;

MERGE INTO inventario i
USING (SELECT id_producto, cantidad
         FROM pedido_detalle
        WHERE id_pedido = 950001) d
   ON (i.id_producto = d.id_producto AND i.id_bodega = 1)
 WHEN MATCHED THEN
   UPDATE SET i.disponible = i.disponible - d.cantidad;

UPDATE pedido SET estado = 'PAGADO' WHERE id_pedido = 950001;

COMMIT;

EXPLAIN PLAN FOR
SELECT c.ciudad,
       COUNT(DISTINCT p.id_pedido)              AS pedidos,
       ROUND(SUM(d.cantidad * d.precio_unit))   AS facturado,
       ROUND(AVG(p.total))                      AS ticket
  FROM pedido         p
  JOIN cliente        c ON c.id_cliente  = p.id_cliente
  JOIN pedido_detalle d ON d.id_pedido   = p.id_pedido
 WHERE TO_CHAR(p.fecha_pedido, 'YYYY-MM') = '2026-03'
   AND p.estado <> 'ANULADO'
 GROUP BY c.ciudad
 ORDER BY facturado DESC;

SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(format => 'BASIC +COST +ROWS'));

CREATE INDEX ix_pedido_fecha_estado_reto ON pedido (fecha_pedido, estado);
EXEC DBMS_STATS.GATHER_TABLE_STATS(USER, 'PEDIDO', cascade => TRUE);

EXPLAIN PLAN FOR
SELECT c.ciudad,
       COUNT(DISTINCT p.id_pedido)              AS pedidos,
       ROUND(SUM(d.cantidad * d.precio_unit))   AS facturado,
       ROUND(AVG(p.total))                      AS ticket
  FROM pedido         p
  JOIN cliente        c ON c.id_cliente  = p.id_cliente
  JOIN pedido_detalle d ON d.id_pedido   = p.id_pedido
 WHERE p.fecha_pedido >= DATE '2026-03-01'
   AND p.fecha_pedido <  DATE '2026-04-01'
   AND p.estado <> 'ANULADO'
 GROUP BY c.ciudad
 ORDER BY facturado DESC;
 
 SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(format => 'BASIC +COST +ROWS'));

-- Sugerencia de estructura, para que no se pierdan:
--
--   1. Bloquee primero las filas de inventario que va a tocar,
--      SIEMPRE en el mismo orden.
--   2. Descuente el inventario con UNA sola sentencia de conjunto.
--   3. Marque el pedido.
--   4. Revise cuántas filas afectó cada sentencia antes de confirmar.
--   5. Un solo COMMIT al final; si algo salió mal, ROLLBACK.
