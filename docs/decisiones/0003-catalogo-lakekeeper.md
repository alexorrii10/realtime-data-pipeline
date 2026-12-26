# 0003: Lakekeeper como catálogo de Iceberg

- **Fecha:** 2026-12-26
- **Estado:** aceptada

## Problema

Kafka Connect escribe y Trino lee las mismas tablas. Necesitan un catálogo común que diga cuál es la versión actual.

## Opciones

| Opción | A favor | En contra |
|---|---|---|
| Apache Polaris | Proyecto de Apache | Java: varios cientos de MB más |
| Lakekeeper | Un binario pequeño, mantenido, API REST estándar | Menos conocido, y necesita su PostgreSQL |
| Imagen de prueba de Iceberg REST | Mínima | Pensada para pruebas, no para conservar datos |

## Decisión

Lakekeeper. La API REST es la misma en los tres, así que cambiar de catálogo es cambiar una dirección.

## Consecuencias

- Su base de datos es crítica: sin ella, los archivos siguen ahí pero nadie sabe qué tablas forman. Va aparte de la base de datos de origen.
