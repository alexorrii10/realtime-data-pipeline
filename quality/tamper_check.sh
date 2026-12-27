#!/usr/bin/env bash
# Does the reconciliation notice a wrong row? It changes one price in Silver by hand, reconciles,
# and rebuilds Silver from Bronze. A check that never fails proves nothing.
. "$(dirname "$0")/../scripts/lib.sh"
set +e
sql "UPDATE lake.silver.silver_reservations SET price_cents = price_cents + 1 WHERE id = 500" >/dev/null
wrong=$(tools python quality/reconcile.py | python3 -c 'import json,sys; r=json.load(sys.stdin); print(r["differences"], r["tables"]["reservations"]["examples"])')
log "after changing the price of reservation 500: $wrong"
tools dbt build --quiet --full-refresh --select silver_reservations
log "after rebuilding: $(tools python quality/reconcile.py | python3 -c 'import json,sys; print(json.load(sys.stdin)["differences"])')"
[ "$wrong" = "1 [500]" ]
