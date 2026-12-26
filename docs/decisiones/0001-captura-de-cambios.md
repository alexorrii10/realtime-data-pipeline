# 0001: leer el registro de PostgreSQL en lugar de preguntar cada poco

- **Fecha:** 2026-12-26
- **Estado:** aceptada

## Problema

Hay que llevar cada cambio de las reservas al almacén analítico sin cargar la aplicación.

## Opciones

| Opción | A favor | En contra |
|---|---|---|
| Consultar por `updated_at` | Muy simple, sin piezas nuevas | No ve los borrados ni los estados intermedios |
| Disparadores que copian a otra tabla | Lo ve todo | Cada escritura de la aplicación cuesta el doble |
| Debezium sobre el registro (WAL) | Lo ve todo sin tocar la aplicación | Kafka, y una ranura de replicación que vigilar |

## Decisión

Debezium. La tasa de cancelación necesita los cambios de estado, y un borrado que no se ve deja reservas fantasma.

## Consecuencias

- Si Debezium se para, PostgreSQL guarda registro para él. `max_slot_wal_keep_size` pone el límite: antes de llenar el disco, se pierde la ranura y hay que copiar de nuevo.
- La tabla usa `REPLICA IDENTITY FULL`: un borrado trae la fila entera, a cambio de más registro.
