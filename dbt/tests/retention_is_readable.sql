-- No missing months, no percentage over a handful of customers, and 90 days never below 30.
with months as (select *, lag(month) over (order by month) as previous from {{ ref('mart_retention') }})
select * from months
where previous + interval '1' month <> month
   or (complete_30d and customers < 100)
   or returned_90d < returned_30d
