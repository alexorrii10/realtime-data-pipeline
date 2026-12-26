-- Question 3: which customers come back within 30 and 90 days of their first visit.
with visits as (select customer_id, date_day from {{ ref('fct_reservations') }} where status <> 'cancelled' group by 1, 2),
firsts as (select customer_id, min(date_day) as first_day from visits group by 1),
last_day as (select max(date_day) as d from visits),
back as (
  select f.customer_id, f.first_day,
         coalesce(bool_or(v.date_day <= f.first_day + interval '30' day), false) as d30,
         coalesce(bool_or(v.date_day <= f.first_day + interval '90' day), false) as d90
  from firsts f left join visits v on v.customer_id = f.customer_id and v.date_day > f.first_day group by 1, 2
)
select date_trunc('month', first_day) as cohort, count(*) as customers,
       count_if(d30) / cast(count(*) as double) as returned_30d, count_if(d90) / cast(count(*) as double) as returned_90d,
       -- Recent cohorts have not had 90 days yet: their figure would look worse than it is.
       max(first_day) + interval '90' day <= max(l.d) as complete
from back cross join last_day l group by 1
