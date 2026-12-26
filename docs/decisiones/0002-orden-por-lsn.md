# 0002: ordenar por posición en el registro (LSN), no por hora

- **Fecha:** 2026-12-26
- **Estado:** aceptada

## Problema

Kafka puede entregar un evento dos veces, y tras un fallo se releen eventos antiguos. Hay que saber cuál es el último estado de cada reserva.

## Opciones

| Opción | A favor | En contra |
|---|---|---|
| Hora del evento | Se entiende sola | Dos cambios caben en el mismo milisegundo y los relojes retroceden |
| Posición en Kafka | Siempre crece | Un evento repetido recibe una posición nueva y parecería más reciente |
| LSN de PostgreSQL | Orden real de los cambios, y el repetido conserva el suyo | Solo sirve dentro de una misma base de datos |

## Decisión

LSN, con la posición en Kafka solo para desempatar. Además, el `MERGE` descarta cualquier evento cuyo LSN no supere al que ya hay en Silver.

## Consecuencias

- Procesar lo mismo dos veces no cambia el resultado. **No es "exactamente una vez"**: los eventos sí se repiten en Bronze. Lo que se garantiza es el resultado.
- Si se restaura PostgreSQL desde una copia, el LSN puede retroceder. Habría que reconstruir Silver.
