"""Copies the tested tables from gold_next to gold. Runs only if every test passed.

Each replacement is atomic in Iceberg: whoever is reading sees the old table or the new one, never half.
"""

import os

import trino

TABLES = ["dim_date", "dim_customer", "dim_business", "fct_reservations", "mart_occupancy", "mart_cancellations", "mart_retention", "mart_freshness"]
cur = trino.dbapi.connect(host=os.environ.get("TRINO_HOST", "trino"), port=8080, user="publish", catalog="lake").cursor()


def run(sql):
    cur.execute(sql)
    return cur.fetchall()


run("CREATE SCHEMA IF NOT EXISTS lake.gold")
for table in TABLES:
    run(f"CREATE OR REPLACE TABLE lake.gold.{table} AS SELECT * FROM lake.gold_next.{table}")
print("published", len(TABLES), "tables")
