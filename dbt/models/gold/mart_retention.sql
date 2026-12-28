-- Question 3: of the customers who visit in a month, how many come back within 30 and 90 days.
-- By month of visit and not by month of FIRST visit: almost every customer appears in the first weeks,
-- so later months had one or two new customers, or none, and their percentages meant nothing.
with visits as (
  select customer_id, date_day from {{ ref('fct_reservations') }}
  where status <> 'cancelled' and date_day <= current_date -- a future booking is not a visit yet
  group by 1, 2
),
following as (
  select customer_id, date_day, lead(date_day) over (partition by customer_id order by date_day) as next_day,
         row_number() over (partition by customer_id, date_trunc('month', date_day) order by date_day) as visit_of_month
  from visits
),
last_day as (select max(date_day) as d from visits)
select date_trunc('month', f.date_day) as month, count(*) as customers,
       count_if(f.next_day <= f.date_day + interval '30' day) / cast(count(*) as double) as returned_30d,
       count_if(f.next_day <= f.date_day + interval '90' day) / cast(count(*) as double) as returned_90d,
       -- Until every customer of the month has had the whole period, the figure would look worse than it is.
       last_day_of_month(date_trunc('month', f.date_day)) + interval '30' day <= max(l.d) as complete_30d,
       last_day_of_month(date_trunc('month', f.date_day)) + interval '90' day <= max(l.d) as complete_90d
from following f cross join last_day l
where f.visit_of_month = 1
group by date_trunc('month', f.date_day)
