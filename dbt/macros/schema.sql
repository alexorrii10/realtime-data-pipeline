{# Use the name as written, without the "silver_" prefix dbt adds. #}
{% macro generate_schema_name(custom, node) %}{{ custom or target.schema }}{% endmacro %}

{# Last state of each key from Bronze. The order is the position in PostgreSQL's log (LSN), never a clock:
   two changes may share a millisecond, and a retried event keeps its LSN. #}
{% macro last_state(source_table, columns) %}
with events as (
  select {{ columns | join(', ') }}, __op as op, __lsn as lsn, __source_ts_ms as source_ts_ms, _kafka_ts, _kafka_offset,
         coalesce(__deleted, 'false') = 'true' as is_deleted
  from {{ source('bronze', source_table) }}
  {% if var('from') %}
  where _kafka_ts >= to_unixtime(timestamp '{{ var("from") }} 00:00:00 UTC') * 1000
    and _kafka_ts <  to_unixtime(timestamp '{{ var("to") }} 00:00:00 UTC') * 1000
  {% elif is_incremental() %}
  where _kafka_ts >= (select coalesce(max(kafka_ts), 0) - {{ var('lookback_minutes') }} * 60000 from {{ this }})
  {% endif %}
),
ranked as (
  select *, row_number() over (partition by id order by lsn desc, _kafka_offset desc) as rn from events
)
select {% for c in columns %}n.{{ c }}, {% endfor %}
       n.is_deleted, n.op, n.lsn, n.source_ts_ms, n._kafka_ts as kafka_ts
from ranked n
{% if is_incremental() %}
{# An old event sent again must not overwrite a newer state. #}
left join {{ this }} t on t.id = n.id
where n.rn = 1 and (t.id is null or n.lsn > t.lsn)
{% else %}
where n.rn = 1
{% endif %}
{% endmacro %}
