#!/usr/bin/env bash
# Does the reconciliation notice wrong rows? It changes one price in Silver and writes another row twice,
# reconciles, and rebuilds Silver from Bronze. A check that never fails proves nothing.
. "$(dirname "$0")/../scripts/lib.sh"
set +e
read_result() { python3 -c 'import json,sys; r=json.load(sys.stdin); print(r["differences"], r["tables"]["reservations"]["examples"])'; }
sql "UPDATE lake.silver.silver_reservations SET price_cents = price_cents + 1 WHERE id = 500" >/dev/null
sql "INSERT INTO lake.silver.silver_reservations SELECT * FROM lake.silver.silver_reservations WHERE id = 600" >/dev/null
wrong=$(tools python quality/reconcile.py | read_result)
log "after changing the price of reservation 500 and repeating 600: $wrong"
tools dbt build --quiet --full-refresh --select silver_reservations
right=$(tools python quality/reconcile.py | read_result)
log "after rebuilding: $right"
[ "$wrong" = "2 [500, 600]" ] && [ "$right" = "0 []" ]
