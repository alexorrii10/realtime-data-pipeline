-- Question 2: what share is cancelled and how far in advance.
select b.category, date_trunc('month', f.date_day) as month, count(*) as reservations,
       count_if(f.status = 'cancelled') as cancelled,
       count_if(f.status = 'cancelled') / cast(count(*) as double) as cancellation_rate,
       approx_percentile(f.cancelled_hours_before, 0.5) filter (where f.status = 'cancelled') as median_hours_before,
       count_if(f.status = 'cancelled' and f.cancelled_hours_before < 24) as cancelled_last_day
from {{ ref('fct_reservations') }} f join {{ ref('dim_business') }} b on b.business_key = f.business_key
group by 1, 2
