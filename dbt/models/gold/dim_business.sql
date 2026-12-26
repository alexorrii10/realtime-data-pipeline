-- Type 2 history: one row per version. Built from Bronze, which keeps every change.
with changes as (
  select distinct id, name, category, city, __lsn as lsn, __source_ts_ms as ts, __op as op, coalesce(__deleted, 'false') = 'true' as is_deleted
  from {{ source('bronze', 'businesses') }}
),
compared as (
  select *, lag(row(name, category, city, is_deleted)) over (partition by id order by lsn) as previous from changes
),
versions as (
  -- A repeated event, or one that touches nothing of interest, does not open a new version.
  select * from compared where previous is null or previous is distinct from row(name, category, city, is_deleted)
),
dated as (
  select *, row_number() over (partition by id order by lsn) as version,
         lead(ts) over (partition by id order by lsn) as next_ts
  from versions
)
select to_hex(md5(to_utf8(cast(id as varchar) || ':' || cast(lsn as varchar)))) as business_key,
       id as business_id, name, category, city, version,
       -- The first version covers everything before the pipeline existed.
       case when version = 1 then timestamp '1970-01-01 00:00:00 UTC' else from_unixtime(ts / 1000e0) end as valid_from,
       coalesce(from_unixtime(next_ts / 1000e0), timestamp '9999-12-31 00:00:00 UTC') as valid_to,
       next_ts is null as is_current
from dated
where not is_deleted
