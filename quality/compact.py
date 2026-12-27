"""Joins the small files that the sink leaves every 15 seconds, and measures a query before and after.

It does not delete old snapshots: that is what allows going back. In production, expire them after 7 days.
"""

import json
import os
import statistics
import time

import trino

TABLES = ["reservations", "businesses", "resources", "customers"]
cur = trino.dbapi.connect(host=os.environ.get("TRINO_HOST", "trino"), port=8080, user="maintenance", catalog="lake", schema="bronze").cursor()


def run(sql):
    started = time.monotonic()
    cur.execute(sql)
    return cur.fetchall(), time.monotonic() - started


def state():
    files, size, rows = run('select count(*), sum(file_size_in_bytes), sum(record_count) from "reservations$files" where content = 0')[0][0]
    times = [run("select __op, count(*), sum(price_cents) from reservations group by 1")[1] for _ in range(6)][1:]
    return {"files": files, "mb": round(size / 1e6, 1), "rows": rows, "query_s": round(statistics.median(times), 2)}


before, started = state(), time.monotonic()
for table in TABLES:
    run(f"ALTER TABLE {table} EXECUTE optimize(file_size_threshold => '64MB')")
print(json.dumps({"before": before, "compaction_s": round(time.monotonic() - started, 1), "after": state()}))
