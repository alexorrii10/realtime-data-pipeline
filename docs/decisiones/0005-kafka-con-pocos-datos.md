# 0005: Kafka, aunque con estos datos sobra

- **Fecha:** 2026-12-26
- **Estado:** aceptada

## Problema

Debezium puede escribir sin Kafka. ¿Compensa mantenerlo?

## Opciones

| Opción | A favor | En contra |
|---|---|---|
| Debezium Server, sin Kafka | Menos piezas y memoria | Si el destino se para, solo queda el registro de PostgreSQL |
| Kafka | Guarda los eventos 7 días y separa origen y destino | Una pieza más, y no pequeña |

## Decisión

Kafka. Permite parar el lado analítico sin que crezca el disco de la base de datos de producción, y releer eventos.

## La respuesta honesta

Un restaurante con unas cientos de reservas al día **no necesita nada de esto**. Una consulta nocturna sobre una réplica bastaría. Compensa con muchos cambios por segundo, varios consumidores o decisiones que dependan de datos de hace minutos.

## Consecuencias

- Un solo nodo de Kafka sirve para probar caídas, no para sobrevivir a la pérdida de su disco.
