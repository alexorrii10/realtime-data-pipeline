# Diccionario de datos

Tablas del esquema `gold`. Todas se construyen desde Silver, salvo `dim_business`, que sale de Bronze porque necesita cada cambio. Las horas locales son de Europe/Madrid.

## fct_reservations

- **Qué representa una fila:** una reserva que existe hoy en el origen, sea cual sea su estado.
- **Frescura esperada:** menos de 15 minutos.
- **Origen:** `silver_reservations`

| Columna | Tipo | Significado | Puede ser nula | Ejemplo |
|---|---|---|---|---|
| reservation_id | bigint | Identificador en el origen | No | 48213 |
| business_key | varchar | Versión del negocio vigente al reservar | No | 9A0F... |
| business_id | bigint | Negocio | No | 17 |
| resource_id | bigint | Mesa, silla o sala | No | 83 |
| customer_id | bigint | Cliente | No | 5120 |
| date_day | date | Día de la cita, hora local | No | 2026-05-09 |
| start_hour | bigint | Hora de inicio, hora local | No | 13 |
| starts_at | timestamp | Inicio exacto | No | 2026-05-09 11:30 UTC |
| minutes | bigint | Duración | No | 45 |
| status | varchar | confirmed, cancelled o completed | No | completed |
| price_cents | integer | Precio en céntimos | No | 2750 |
| created_at | timestamp | Cuándo se reservó | No | 2026-05-07 18:02 UTC |
| cancelled_at | timestamp | Cuándo se canceló | Sí, si no se canceló | |
| cancelled_hours_before | double | Horas entre la cancelación y la cita | Sí, si no se canceló | 26.4 |
| source_ts_ms | bigint | Hora del cambio en PostgreSQL | No | 1798300000000 |
| kafka_ts | bigint | Hora de llegada a Kafka | No | 1798300000120 |

## dim_business

- **Qué representa una fila:** una versión de un negocio. Si cambia de categoría, se abre otra.
- **Origen:** `bronze.businesses`

| Columna | Tipo | Significado | Puede ser nula | Ejemplo |
|---|---|---|---|---|
| business_key | varchar | Identificador de la versión | No | 9A0F... |
| business_id | bigint | Negocio | No | 17 |
| name, category, city | varchar | Datos en esa versión | No | gym |
| version | bigint | 1 es la primera conocida | No | 2 |
| valid_from, valid_to | timestamp | Periodo de validez, con el final excluido | No | |
| is_current | boolean | Versión vigente | No | true |

## dim_customer y dim_date

- **dim_customer:** un cliente por fila: `customer_id`, `segment` y `customer_since`.
- **dim_date:** un día por fila, de 2025 a 2028: `date_day`, `year`, `month`, `weekday` (1 es lunes) e `is_weekend`.

## mart_occupancy

- **Qué representa una fila:** un negocio, un día y una hora con alguna reserva. **Las horas vacías no aparecen.**

| Columna | Tipo | Significado | Puede ser nula |
|---|---|---|---|
| business_id, date_day, start_hour | | Clave | No |
| reservations | bigint | Reservas no canceladas que empiezan en esa hora | No |
| reserved_minutes, available_minutes | bigint | Minutos reservados y ofrecidos | No |
| occupancy | double | Reservados entre ofrecidos | No |

## mart_cancellations

- **Qué representa una fila:** una categoría y un mes: `reservations`, `cancelled`, `cancellation_rate`, `median_hours_before` y `cancelled_last_day`.

## mart_retention

- **Qué representa una fila:** los clientes con alguna visita en ese mes. Se mira si vuelven después de su primera visita del mes.
- **No agrupa por primera visita de la historia:** casi todos los clientes aparecen en las primeras semanas, y los meses siguientes se quedaban con uno o dos.

| Columna | Tipo | Significado | Puede ser nula |
|---|---|---|---|
| month | date | Mes de la visita | No |
| customers | bigint | Clientes con alguna visita ese mes | No |
| returned_30d, returned_90d | double | Parte que vuelve en 30 o 90 días | No |
| complete_30d, complete_90d | boolean | Si ya ha pasado el plazo entero para todos. Si es falso, la cifra sale más baja de lo real | No |

## mart_freshness

- **Qué representa una fila:** la última construcción: `built_at`, `last_source_change`, `seconds_behind` y `reservations`.

## Métricas

| Métrica | Fórmula | Qué excluye |
|---|---|---|
| Ocupación | Minutos reservados entre 60 minutos por recurso | Canceladas. Puede pasar de 1: el origen sintético permite solapes |
| Tasa de cancelación | Canceladas entre todas las reservas | Las borradas en el origen |
| Clientes que repiten | Los que vuelven en 30 o 90 días tras su primera visita del mes, entre todos los que vinieron ese mes | Canceladas y reservas futuras |
