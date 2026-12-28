# Informe: fallos y rendimiento

- **Fecha:** 27 de diciembre de 2026
- **Entorno:** portátil de 2017 con 2 núcleos; 8 GB para la máquina virtual. Todo en el mismo equipo.
- **Resultado:** 0 diferencias tras los 8 fallos, con algo más de 1 millón de reservas. La prueba 4 se rehízo el 28 de diciembre con unas 115.000.

## Tres pruebas que salieron mal, y por qué

Las cifras del README son de la versión corregida. Esto es lo que pasó antes:

| Prueba | Qué se vio | Causa | Qué se cambió |
|---|---|---|---|
| 2. Kafka parado 10 min | **1.051 diferencias o más** (ver abajo) | No faltaba nada en Bronze: la prueba comparó antes de tiempo. Kafka dice «0 pendientes» en cuanto se leen los eventos, no cuando el lote se guarda en la tabla | La espera compara la última posición de cada partición en Kafka y en Bronze |
| 6. Renombrar una columna | **No se detectó** | Ninguna prueba exigía que hubiera precio. Se habrían publicado precios vacíos | `not_null` en todas las columnas obligatorias. Al repetir: 298 precios vacíos detectados y nada publicado |
| 8. Límite del registro | 0 diferencias, pero **el límite no llegó a actuar** | El valor con el que arranca PostgreSQL manda sobre `ALTER SYSTEM` | La prueba reinicia el origen con el límite bajo, y avisa si la ranura no se pierde |

**La 6 era un fallo de verdad del pipeline.** Las otras dos eran fallos de las pruebas, que son igual de peligrosos: una acusaba sin motivo y la otra aprobaba sin comprobar nada.

## Lo que falló al arrancar por primera vez

- **Debezium 3.8 y el conector de Iceberg 1.12 no son compatibles.** Kafka 4.4 movió una clase interna que el conector necesita. Se usa Debezium 3.7.1.
- **Faltaba `iceberg-aws`.** El paquete `iceberg-aws-bundle` solo trae las bibliotecas de Amazon.
- **Trino murió al actualizar 1 millón de filas.** El contenedor tenía 2 GB, y Trino usa bastante memoria que Java no cuenta. Con 3 GB termina. Durante la caída, el panel siguió enseñando los últimos datos correctos: `gold` no se toca hasta el final.
- **Kafka Connect murió por memoria durante la prueba 8**, mientras copiaba más de un millón de filas con un límite de 1,5 GB. Docker lo volvió a arrancar, siguió donde estaba y la conciliación dio 0. No estaba previsto. Ahora tiene 1,9 GB.
- **Metabase también se quedó sin memoria** la primera vez, a mitad de crear su base de datos interna, y esta quedó bloqueada. Con 1,8 GB arranca en unos dos minutos.

## El fallo que nadie vio durante 40 minutos

Al grabar el vídeo, el lago dejó de recibir cambios. La causa venía de antes:

1. La prueba 8 terminó a las 21:34:24 con 0 diferencias.
2. Dos segundos después, su limpieza reinició PostgreSQL para devolver el límite a su valor. La ranura se había perdido otra vez, y la tarea de Debezium quedó en `FAILED`.
3. Kafka Connect seguía respondiendo, así que Docker lo daba por sano. **La conciliación también daba 0**, porque en ese rato nadie escribió en el origen.

Qué se cambió:

- El control de salud de Connect mira el estado de las tareas, no solo si responde. Probado con la avería delante: la detecta.
- La prueba 8 devuelve el límite a su valor antes de recuperar, y todas las pruebas terminan comprobando que los conectores siguen en marcha. **La prueba 8 no se ha repetido entera con este cambio.**

**Lección:** «0 diferencias» solo significa algo si están entrando datos.

## Dos fallos en la propia conciliación

Se vieron al repetir Airflow con datos entrando: había más de 3.400 filas nuevas y solo contaba 277 diferencias.

- **Contaba de menos.** Solo miraba los primeros 50 grupos que no cuadraban. Un 0 seguía siendo un 0, pero cualquier otro número era un mínimo.
- **Una fila repetida en Silver daba 0 diferencias.** Ninguno de los 8 resultados se ve afectado: el número de filas coincide en todos y dbt exige que `id` sea único.

`quality/tamper_check.sh` cambia una fila y repite otra, y exige que salgan las dos. Con la versión corregida, Airflow no se ha vuelto a ejecutar: pasó de 277 o más a 0, con el mismo número de filas en los dos lados.

## Lo que encontró una revisión externa

El 28 de diciembre alguien leyó el proyecto sin ejecutarlo y señaló tres cosas. Las tres eran ciertas:

- **«Tablas analíticas en un minuto» era falso.** Un minuto es hasta Bronze. Lo que lee el panel está en Gold, y ese retraso solo estaba estimado. Medido durante 35 minutos: la mitad de los cambios tarda menos de 5 min 11 s y el 95 %, menos de 9 min 58 s. La prueba duraba 42, pero el portátil se durmió al cerrar la tapa y se descartó todo lo posterior. Casi todo es esperar al siguiente turno de Airflow.
- **La prueba 4 no probaba eventos tardíos.** Insertaba filas con fecha de ayer, pero sus eventos llegaban a su hora. Ahora retiene 1.000 cambios, deja pasar otros más nuevos de las mismas filas y entrega los viejos al final. La marca de hace 24 h se pone a mano; el orden de llegada es real.
- **La gráfica de clientes que vuelven acababa en el 100 %.** Agrupaba por primera visita, y casi todos los clientes aparecen en las primeras semanas: los meses siguientes tenían uno o dos, o ninguno. Ahora mira a quienes vienen cada mes, más de 5.000.

Para saber si la prueba 4 sirve, se ejecutó también **sin la línea que protege el estado nuevo** (`n.lsn > t.lsn`): de 500 precios nuevos se conservaron 0. Con la línea, 500.

### Y un fallo que apareció al repetirla

**Si Kafka Connect se reiniciaba sin tráfico, no volvía a escribir en Bronze.** Todo salía en marcha, y cada 30 s guardaba «0 tablas».

El conector de Iceberg solo atiende a su coordinador cuando Connect lo despierta. Sin eventos, eso ocurre cada 60 s, y para entrar en su grupo tiene 45. Lo expulsaban siempre. Las pruebas no lo vieron porque reiniciaban con datos entrando.

Con `OFFSET_FLUSH_INTERVAL_MS=5000` entra y escribe a los 24 s de estar en marcha. Se ha comprobado una vez. **El nuevo control de salud no habría visto este fallo**: ninguna tarea estaba en `FAILED`. Lo que lo delata es la edad de los datos.

### Las tareas caídas no se levantaban solas

Aquel cierre de tapa dejó otro hallazgo. Al despertar, el conector había perdido su sesión con Kafka y sus tareas quedaron en `FAILED`. El control de salud nuevo lo vio, pero Kafka Connect nunca reinicia una tarea caída.

Ahora lo hace el propio control (`scripts/connect-health.sh`): reinicia solo las caídas y sigue marcando el fallo hasta que funcionan. Probado con esa avería: en marcha a los 20 s.

## Cuello de botella

A 200 cambios por segundo, **el retraso no viene del volumen, sino de la espera entre guardados**: 15 s por diseño, y hasta 30 s más cuando un trabajador no contesta a tiempo. Con la mitad de los cambios a menos de 9 s, el resto espera al siguiente guardado.

Tras los 10 minutos sin Kafka hubo que recuperar unos 60.000 cambios. Tardó 442 s en ponerse al día, y en ese tiempo varios guardados agotaron su plazo.

Guardar más a menudo bajaría el retraso, pero crearía más archivos pequeños. Unir 103 archivos en uno tardó 12 s con las cuatro tablas, y la misma consulta pasó de 0,93 a 0,24 s.

## Qué no se ha comprobado

- **10 millones de eventos.** Se ha llegado a 1 millón de filas y 2,3 millones de eventos en Bronze.
- **El retraso hasta Gold con 1 millón de filas.** Se ha medido con unas 100.000, una vez.
- **Una alerta por datos viejos.** No existe, y habría avisado de los dos fallos silenciosos.
- **Repeticiones.** Una ejecución por fallo con la versión final.
