#!/usr/bin/env bash
# Loads the synthetic data, starts the connectors and builds the tables. ROWS=100000 by default.
. "$(dirname "$0")/lib.sh"
tools python source/generator/generator.py seed --rows "${ROWS:-100000}"
log "starting connectors"
connector source
connector bronze
for _ in $(seq 60); do
  [ "$(src "SELECT count(*) FROM pg_replication_slots WHERE active")" = 1 ] && break
  sleep 2
done
drain
log "building Silver and Gold"
tools scripts/pipeline.sh
tools python quality/reconcile.py
