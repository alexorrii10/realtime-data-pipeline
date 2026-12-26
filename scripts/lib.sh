# Sourced by the other scripts.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
[ -f .env ] && { set -a; . ./.env; set +a; }
log() { printf '\033[1m[%s] %s\033[0m\n' "$(date +%H:%M:%S)" "$*" >&2; }
tools() { docker compose --profile tools run --rm -T tools "$@"; }
sql() { docker compose exec -T trino trino --output-format CSV_UNQUOTED --execute "$1" 2>/dev/null; }
src() { docker compose exec -T postgres psql -qAtX -v ON_ERROR_STOP=1 -U app -d reservas -c "$1"; }
connector() { curl -fsS -X PUT -H 'content-type: application/json' --data "$(python3 -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1]))["config"]))' "connect/config/$1.json")" "http://127.0.0.1:8083/connectors/$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["name"])' "connect/config/$1.json")/config" >/dev/null; }
# Waits until everything written so far in PostgreSQL has reached Bronze.
drain() {
  local lsn; lsn=$(src "SELECT pg_current_wal_lsn()"); local t0=$SECONDS
  src "UPDATE businesses SET updated_at = clock_timestamp() WHERE id = 1" # a last change, as a marker
  local mark; mark=$(src "SELECT (pg_wal_lsn_diff('$lsn', '0/0'))::bigint")
  while :; do
    local seen lag
    seen=$(sql "SELECT coalesce(max(__lsn), 0) FROM lake.bronze.businesses" || echo 0)
    lag=$(docker compose exec -T kafka /opt/kafka/bin/kafka-consumer-groups.sh --bootstrap-server localhost:9092 --group connect-bronze --describe 2>/dev/null | awk '$6 ~ /^[0-9]+$/{s+=$6} END{print s+0}')
    [ "${seen:-0}" -ge "$mark" ] && [ "$lag" = 0 ] && break
    [ $((SECONDS - t0)) -lt "${DRAIN_TIMEOUT:-1200}" ] || { log "drain timeout: seen=$seen mark=$mark lag=$lag"; return 1; }
    sleep 3
  done
  log "drained in $((SECONDS - t0)) s"
}
