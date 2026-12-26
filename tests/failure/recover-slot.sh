#!/usr/bin/env bash
# What to do when PostgreSQL has invalidated the replication slot: the missing changes are no longer in
# its log, so Debezium needs a new slot and a new initial copy.
# Limitation: rows deleted at the source meanwhile are not in that copy, so Silver would keep them alive.
# The reconciliation finds them, and docs/informes explains how to mark them.
. "$(dirname "$0")/../../scripts/lib.sh"
CONNECT=http://127.0.0.1:8083/connectors/source
curl -fsS -X PUT "$CONNECT/stop"
sleep 3
src "SELECT pg_drop_replication_slot('reservas_slot')" >/dev/null || true
curl -fsS -X DELETE "$CONNECT/offsets" >/dev/null
curl -fsS -X PUT "$CONNECT/resume"
for _ in $(seq 60); do
  [ "$(src "SELECT count(*) FROM pg_replication_slots WHERE slot_name = 'reservas_slot' AND active")" = 1 ] && break
  sleep 2
done
log "new initial copy in progress"
