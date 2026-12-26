#!/bin/sh
# Transform, test, publish and reconcile. Stops at the first failure: what is published stays as it was.
# Runs inside the tools container. Airflow executes these same steps (airflow/dags/reservations.py).
set -eu
dbt build --quiet "$@"
python scripts/publish.py
