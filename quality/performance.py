"""Delay of each change until Bronze, and size of the lake.

usage: performance.py [minutes] [until]     changes made at the source in the N minutes (default 10) before `until` (Unix time, default now)
The delay ends when the Iceberg snapshot that contains the change is committed: only then can it be read.
Run it before compact.py, which rewrites the files into new snapshots.
"""

import json
import os
import sys
import time

import trino

minutes = float(sys.argv[1]) if len(sys.argv) > 1 else 10
cur = trino.dbapi.connect(host=os.environ.get("TRINO_HOST", "trino"), port=8080, user="quality", catalog="lake", schema="bronze").cursor()
until = float(sys.argv[2]) if len(sys.argv) > 2 else time.time()
since = int((until - minutes * 60) * 1000)


def one(sql):
    cur.execute(sql)
    return cur.fetchone()


lag = one(f"""
with files as (
  select e.data_file.file_path as path, s.committed_at
  from "reservations$entries" e join "reservations$snapshots" s on s.snapshot_id = e.snapshot_id
),
delays as (
  select to_unixtime(f.committed_at) - r.__source_ts_ms / 1000e0 as s, r.__source_ts_ms / 1000e0 as at, to_unixtime(f.committed_at) as done
  from reservations r join files f on f.path = r."$path" where r.__source_ts_ms between {since} and {int(until * 1000)}
)
select count(*), approx_percentile(s, 0.5), approx_percentile(s, 0.95), max(s), max(at) - min(at), max(done) - min(at) from delays""")
result = {
    "changes": lag[0],
    "delay_p50_s": lag[1] and round(lag[1], 1),
    "delay_p95_s": lag[2] and round(lag[2], 1),
    "delay_max_s": lag[3] and round(lag[3], 1),
    "written_in_s": lag[4] and round(lag[4], 1),
    "changes_per_s_to_bronze": lag[5] and round(lag[0] / lag[5]),
}
for schema, table in (("bronze", "reservations"), ("silver", "silver_reservations"), ("gold", "fct_reservations")):
    try:
        files, size, rows = one(
            f'select count(*), coalesce(sum(file_size_in_bytes), 0), coalesce(sum(record_count), 0) from lake.{schema}."{table}$files" where content = 0'
        )
        result[schema] = {"rows": rows, "files": files, "mb": round(size / 1e6, 1)}
    except trino.exceptions.TrinoUserError:
        result[schema] = None  # not built yet
print(json.dumps(result))
