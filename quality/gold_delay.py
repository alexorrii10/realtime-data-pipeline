"""Delay of each change until it can be read in Gold, measured from the history of the published tables.

usage: gold_delay.py [from] [to]     Unix times in seconds (default: the last hour)
Each publication leaves an Iceberg snapshot. A change arrives with the first snapshot of fct_reservations that
contains it, and counts as readable when the last table of that publication (mart_freshness) is replaced too.
A change that was overwritten by a newer one before being published is not counted: nobody ever saw it.
"""

import itertools
import json
import os
import sys
import time

import trino

start = float(sys.argv[1]) if len(sys.argv) > 1 else time.time() - 3600
end = float(sys.argv[2]) if len(sys.argv) > 2 else time.time()
cur = trino.dbapi.connect(host=os.environ.get("TRINO_HOST", "trino"), port=8080, user="quality", catalog="lake", schema="gold").cursor()
since = int(start * 1000)


def query(sql):
    cur.execute(sql)
    return cur.fetchall()


def snapshots(table):
    return query(f'select snapshot_id, to_unixtime(committed_at) from "{table}$snapshots" where to_unixtime(committed_at) between {start} and {end} order by 2')


finished = [at for _, at in snapshots("mart_freshness")]
runs = []
for snapshot, at in snapshots("fct_reservations"):
    done = next((f for f in finished if f >= at), None)
    if done is not None:
        rows = query(f"select reservation_id, source_ts_ms from fct_reservations for version as of {snapshot} where source_ts_ms >= {since}")
        runs.append((done, {tuple(r) for r in rows}))
if len(runs) < 3:
    sys.exit(f"only {len(runs)} publications in that time; at least 3 are needed")
seen, delays = set(), []
for done, rows in runs:
    delays += [done - ts / 1000 for _, ts in rows - seen]
    seen |= rows
delays.sort()
gaps = [b[0] - a[0] for a, b in itertools.pairwise(runs)]
print(
    json.dumps(
        {
            "changes": len(delays),
            "publications": len(runs),
            "between_publications_s": [round(g) for g in gaps],
            "delay_p50_s": round(delays[len(delays) // 2]),
            "delay_p95_s": round(delays[int(len(delays) * 0.95)]),
            "delay_max_s": round(delays[-1]),
        }
    )
)
