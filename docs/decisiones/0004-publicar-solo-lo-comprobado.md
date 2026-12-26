# 0004: construir aparte, comprobar y publicar

- **Fecha:** 2026-12-26
- **Estado:** aceptada

## Problema

Si una transformación sale mal, el panel no puede enseñar datos incorrectos.

## Opciones

| Opción | A favor | En contra |
|---|---|---|
| Escribir en Gold y comprobar después | Simple | El error se ve antes de detectarlo |
| Construir en `gold_next`, comprobar y copiar a `gold` | El panel solo ve lo que ha pasado las pruebas | El doble de espacio, y un paso más |
| Ramas de Iceberg | Sin copia | Peor soporte en dbt y en el panel |

## Decisión

`gold_next` y luego `gold`. Cada tabla se sustituye de forma atómica.

## Consecuencias

- El cambio es atómico **por tabla**, no para el conjunto. Durante un par de segundos el panel puede mezclar una tabla nueva con otra anterior.
- Si fallan las pruebas, los datos se quedan antiguos. Por eso el panel muestra la frescura.
