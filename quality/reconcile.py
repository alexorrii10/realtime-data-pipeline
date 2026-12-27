"""Compares Silver with the source, row by row. The only valid result is 0 differences.

Each row becomes a fingerprint; fingerprints are added up in 1,024 groups. If a group does not match,
its rows are compared one by one and the ids are printed.
"""

import json
import os
import sys
import time
from collections import Counter

import psycopg
import trino

BUCKETS = 1024
TABLES = {
    "reservations": ["business_id", "resource_id", "customer_id", "@starts_at", "@ends_at", "status", "price_cents", "@created_at", "@cancelled_at"],
    "businesses": ["name", "category", "city"],
    "resources": ["business_id", "name", "slot_minutes"],
    "customers": ["segment", "@created_at"],
}


def text(columns, millis):
    # NULL needs its own mark: otherwise it would be the same as an empty string.
    parts = ["cast(id as varchar)"]
    parts += [f"coalesce(cast({millis(c[1:]) if c[0] == '@' else c} as varchar), '~')" for c in columns]
    return " || '|' || ".join(parts)


def pg_hash(columns):
    expr = text(columns, lambda c: f"floor(extract(epoch from {c}) * 1000)::bigint")
    return f"('x' || substr(md5({expr}), 1, 12))::bit(48)::bigint"


def trino_hash(columns):
    expr = text(columns, lambda c: f"date_diff('millisecond', timestamp '1970-01-01 00:00:00 UTC', {c})")
    return f"from_base(substr(lower(to_hex(md5(to_utf8({expr})))), 1, 12), 16)"


def main():
    pg = psycopg.connect(os.environ["SOURCE_URL"])
    lake = trino.dbapi.connect(host=os.environ.get("TRINO_HOST", "trino"), port=8080, user="quality", catalog="lake", schema="silver").cursor()
    started, total, report = time.monotonic(), 0, {}
    for table, columns in TABLES.items():
        query = "SELECT id % {b}, count(*), sum(cast({h} as decimal(38,0))) FROM {t} {w} GROUP BY 1"
        source = {r[0]: (r[1], int(r[2])) for r in pg.execute(query.format(b=BUCKETS, h=pg_hash(columns), t=table, w="").replace("%", "%%"), ())}
        lake.execute(query.format(b=BUCKETS, h=trino_hash(columns), t=f"silver_{table}", w="WHERE NOT is_deleted"))
        target = {r[0]: (r[1], int(r[2])) for r in lake.fetchall()}
        wrong = [b for b in source.keys() | target.keys() if source.get(b) != target.get(b)]
        ids = []
        if wrong:
            some = ",".join(map(str, wrong))
            left = Counter(pg.execute(f"SELECT id, {pg_hash(columns)} FROM {table} WHERE mod(id, {BUCKETS}) IN ({some})").fetchall())
            lake.execute(f"SELECT id, {trino_hash(columns)} FROM silver_{table} WHERE NOT is_deleted AND mod(id, {BUCKETS}) IN ({some})")
            right = Counter(map(tuple, lake.fetchall()))
            # Counter and not dict: a row that is twice in Silver is a difference too.
            ids = sorted({row[0] for row in (left - right) + (right - left)})
        rows = sum(v[0] for v in source.values())
        assert not wrong or ids, f"{table}: the groups do not match, but no row explains it"
        total += len(ids)
        report[table] = {"source": rows, "silver": sum(v[0] for v in target.values()), "differences": len(ids), "examples": ids[:5]}
    print(json.dumps({"differences": total, "seconds": round(time.monotonic() - started, 1), "tables": report}))
    return 1 if total else 0


if __name__ == "__main__":
    sys.exit(main())
