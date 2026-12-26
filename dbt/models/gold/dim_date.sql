select d as date_day, year(d) as year, month(d) as month, day_of_week(d) as weekday, day_of_week(d) >= 6 as is_weekend
from unnest(sequence(date '2025-01-01', date '2025-12-31')) as a(d)
union all
select d, year(d), month(d), day_of_week(d), day_of_week(d) >= 6
from unnest(sequence(date '2026-01-01', date '2028-12-31')) as b(d)
