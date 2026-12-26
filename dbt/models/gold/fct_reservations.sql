select r.id as reservation_id, b.business_key, r.business_id, r.resource_id, r.customer_id,
       cast(r.starts_at at time zone 'Europe/Madrid' as date) as date_day,
       hour(r.starts_at at time zone 'Europe/Madrid') as start_hour,
       r.starts_at, date_diff('minute', r.starts_at, r.ends_at) as minutes,
       r.status, r.price_cents, r.created_at, r.cancelled_at,
       date_diff('second', r.cancelled_at, r.starts_at) / 3600e0 as cancelled_hours_before,
       r.source_ts_ms, r.kafka_ts
from {{ ref('silver_reservations') }} r
-- The version of the business that was valid when the reservation was made.
left join {{ ref('dim_business') }} b on b.business_id = r.business_id and r.created_at >= b.valid_from and r.created_at < b.valid_to
where not r.is_deleted
