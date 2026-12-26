-- Question 1: occupancy of each business by day and hour.
with capacity as (
  select business_id, count(*) * 60 as minutes_per_hour from {{ ref('silver_resources') }} where not is_deleted group by business_id
)
select f.business_id, f.date_day, f.start_hour, count(*) as reservations, sum(f.minutes) as reserved_minutes, c.minutes_per_hour as available_minutes,
       -- Above 1 is possible: the synthetic source does not forbid overlaps, and long ones spill into the next hour.
       sum(f.minutes) / cast(c.minutes_per_hour as double) as occupancy
from {{ ref('fct_reservations') }} f join capacity c on c.business_id = f.business_id
where f.status <> 'cancelled'
group by f.business_id, f.date_day, f.start_hour, c.minutes_per_hour
