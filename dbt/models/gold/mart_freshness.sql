-- Question 4: how long a change takes to appear. Measured, not assumed.
select current_timestamp as built_at, from_unixtime(max(source_ts_ms) / 1000e0) as last_source_change,
       to_unixtime(current_timestamp) - max(source_ts_ms) / 1000e0 as seconds_behind,
       count(*) as reservations
from {{ ref('silver_reservations') }}
