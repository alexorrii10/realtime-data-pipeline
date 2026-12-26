"""Synthetic reservations with believable patterns. The same seed produces the same data.

seed      loads businesses, resources and customers plus N historical reservations (COPY, fast)
stream    applies inserts, updates, cancellations and deletes at a constant pace
"""

import argparse
import hashlib
import math
import os
import random
import time
from datetime import UTC, datetime, timedelta

import psycopg

EPOCH = datetime(2026, 1, 1, tzinfo=UTC)
CATEGORIES = {"restaurant": 2800, "hairdresser": 3200, "gym": 1500, "clinic": 6000}
CITIES = ["Barcelona", "Badalona", "Girona", "Sabadell", "Tarragona"]
HOURS = [9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20]
HOUR_WEIGHT = [2, 3, 4, 6, 9, 8, 3, 3, 5, 8, 10, 9]  # midday and evening peaks
DAY_WEIGHT = [0.7, 0.7, 0.8, 1.0, 1.5, 1.8, 1.1]  # weekends are busier
BUSINESSES, RESOURCES, CUSTOMERS = 200, 5, 20_000


def dimensions(rng):
    names = list(CATEGORIES)
    # Few big businesses and many small ones.
    weights = [1 / (i + 1) ** 0.6 for i in range(BUSINESSES)]
    businesses = [(i + 1, f"Business {i + 1}", rng.choice(names), rng.choice(CITIES)) for i in range(BUSINESSES)]
    resources = [
        (b * RESOURCES + r + 1, b + 1, f"Resource {r + 1}", rng.choice([30, 45, 60]))
        for b in range(BUSINESSES)
        for r in range(RESOURCES)
    ]
    customers = [
        (i + 1, rng.choices(["regular", "occasional", "new"], [2, 5, 3])[0], EPOCH - timedelta(days=rng.randrange(700)))
        for i in range(CUSTOMERS)
    ]
    return businesses, resources, customers, weights


def reservation(rng, rid, businesses, resources, cumulative, days):
    business = businesses[rng.choices(range(BUSINESSES), cum_weights=cumulative)[0]]
    resource = resources[(business[0] - 1) * RESOURCES + rng.randrange(RESOURCES)]
    while True:
        day = rng.randrange(days)
        if rng.random() < DAY_WEIGHT[(EPOCH + timedelta(days=day)).weekday()] / 1.8:
            break
    start = EPOCH + timedelta(days=day, hours=rng.choices(HOURS, HOUR_WEIGHT)[0], minutes=rng.choice([0, 30]))
    created = start - timedelta(hours=min(rng.expovariate(1 / 72), 24 * 60))
    # Regular customers come back: a fifth of the customers makes most of the reservations.
    customer = int(CUSTOMERS * rng.random() ** 2.5) + 1
    price = int(CATEGORIES[business[2]] * rng.lognormvariate(0, 0.35))
    cancelled = None
    if rng.random() < 0.14:
        cancelled = created + (start - created) * rng.random()
    status = "cancelled" if cancelled else "completed"
    end = start + timedelta(minutes=resource[3])
    return (rid, business[0], resource[0], customer, start, end, status, price, created, cancelled, cancelled or created)


COLUMNS = "id, business_id, resource_id, customer_id, starts_at, ends_at, status, price_cents, created_at, cancelled_at, updated_at"


def cumulative(weights):
    total, out = 0.0, []
    for w in weights:
        total += w
        out.append(total)
    return out


def seed(conn, args):
    rng = random.Random(args.seed)
    businesses, resources, customers, weights = dimensions(rng)
    cum = cumulative(weights)
    digest, started = hashlib.sha256(), time.monotonic()
    with conn.cursor() as cur:
        cur.execute("TRUNCATE reservations, customers, resources, businesses")
        for table, columns, rows in (
            ("businesses", "id, name, category, city, updated_at", [(*b, EPOCH) for b in businesses]),
            ("resources", "id, business_id, name, slot_minutes", resources),
            ("customers", "id, segment, created_at", customers),
        ):
            with cur.copy(f"COPY {table} ({columns}) FROM STDIN") as copy:
                for row in rows:
                    copy.write_row(row)
        # In blocks: one transaction of millions of rows would reach the pipeline as a single lump.
        for first in range(1, args.rows + 1, 100_000):
            with cur.copy(f"COPY reservations ({COLUMNS}) FROM STDIN") as copy:
                for rid in range(first, min(first + 100_000, args.rows + 1)):
                    row = reservation(rng, rid, businesses, resources, cum, args.days)
                    digest.update(repr(row).encode())
                    copy.write_row(row)
            conn.commit()
    conn.commit()
    print(f"seeded rows={args.rows} seconds={time.monotonic() - started:.1f} fingerprint={digest.hexdigest()[:16]}", flush=True)


def stream(conn, args):
    rng = random.Random(args.seed + 1)
    businesses, resources, _, weights = dimensions(random.Random(args.seed))
    cum = cumulative(weights)
    next_id = conn.execute("SELECT coalesce(max(id), 0) + 1 FROM reservations").fetchone()[0]
    conn.commit()
    batch = max(1, math.ceil(args.rate / 20))
    done, started = 0, time.monotonic()
    while done < args.events:
        size = min(batch, args.events - done)
        with conn.cursor() as cur:
            for _ in range(size):
                dice = rng.random()
                target = rng.randrange(1, next_id) if next_id > 1 else 1
                if dice < 0.60 or next_id == 1:
                    row = list(reservation(rng, next_id, businesses, resources, cum, args.days))
                    if row[6] == "completed":
                        row[6] = "confirmed"
                    cur.execute(f"INSERT INTO reservations ({COLUMNS}) VALUES ({','.join(['%s'] * 10)}, clock_timestamp())", row[:10])
                    next_id += 1
                elif dice < 0.80:
                    cur.execute(
                        "UPDATE reservations SET price_cents = %s, updated_at = clock_timestamp() WHERE id = %s",
                        (rng.randrange(1000, 9000), target),
                    )
                elif dice < 0.95:
                    cur.execute(
                        "UPDATE reservations SET status = 'cancelled', cancelled_at = greatest(created_at, starts_at - interval '1 day'), "
                        "updated_at = clock_timestamp() WHERE id = %s AND status <> 'cancelled'",
                        (target,),
                    )
                elif dice < 0.99:
                    cur.execute("DELETE FROM reservations WHERE id = %s", (target,))
                else:
                    cur.execute(
                        "UPDATE businesses SET category = %s, updated_at = clock_timestamp() WHERE id = %s",
                        (rng.choice(list(CATEGORIES)), rng.randrange(1, BUSINESSES + 1)),
                    )
        conn.commit()
        done += size
        ahead = done / args.rate - (time.monotonic() - started)
        if ahead > 0:
            time.sleep(ahead)
    elapsed = time.monotonic() - started
    print(f"streamed operations={done} seconds={elapsed:.1f} per_second={done / elapsed:.0f}", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=["seed", "stream"])
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--rows", type=int, default=100_000)
    parser.add_argument("--days", type=int, default=365)
    parser.add_argument("--rate", type=float, default=200, help="operations per second")
    parser.add_argument("--events", type=int, default=10_000)
    arguments = parser.parse_args()
    with psycopg.connect(os.environ["SOURCE_URL"]) as connection:
        {"seed": seed, "stream": stream}[arguments.command](connection, arguments)
