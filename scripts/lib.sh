# shellcheck shell=bash
# Sourced by the other scripts.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
[ -f .env ] && { set -a; . ./.env; set +a; }
log() { printf '\033[1m[%s] %s\033[0m\n' "$(date +%H:%M:%S)" "$*" >&2; }
tools() { docker compose --profile tools run --rm -T tools "$@"; }
sql() { docker compose exec -T trino trino --output-format CSV_UNQUOTED --execute "$1" 2>/dev/null; }
src() { docker compose exec -T postgres psql -qAtX -v ON_ERROR_STOP=1 -U app -d reservas -c "$1"; }
connector() { curl -fsS -X PUT -H 'content-type: application/json' --data "$(python3 -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1]))["config"]))' "connect/config/$1.json")" "http://127.0.0.1:8083/connectors/$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["name"])' "connect/config/$1.json")/config" >/dev/null; }
# Events that are in Kafka but not yet in Bronze, comparing the last position of each partition.
# The lag of the consumer group is not enough: it reaches 0 before the last files are committed to the table.
pending() {
  local ends have
  ends=$(docker compose exec -T kafka /opt/kafka/bin/kafka-get-offsets.sh --bootstrap-server localhost:9092 --topic 'reservas\.public\..*' 2>/dev/null </dev/null)
  have=$(sql "$(for t in reservations businesses resources customers; do [ $t = reservations ] || echo "UNION ALL"; echo "SELECT '$t', _kafka_partition, max(_kafka_offset) FROM lake.bronze.$t GROUP BY 2"; done)")
  [ -n "$ends" ] && [ -n "$have" ] || { echo unknown; return; }
  { echo "$have"; echo "$ends" | sed 's/^reservas\.public\.//; s/:/ /g'; } |
    awk -F'[ ,]' '/,/{have[$1" "$2]=$3+1; next} {d=$3-have[$1" "$2]; if (d>0) s+=d} END{print s+0}'
}
# Waits until everything written so far in PostgreSQL can be read in Bronze.
drain() {
  local t0=$SECONDS lsn mark seen left
  lsn=$(src "SELECT pg_current_wal_lsn()")
  src "UPDATE businesses SET updated_at = clock_timestamp() WHERE id = 1" # a last change, as a marker
  mark=$(src "SELECT (pg_wal_lsn_diff('$lsn', '0/0'))::bigint")
  while :; do
    seen=$(sql "SELECT coalesce(max(__lsn), 0) FROM lake.bronze.businesses" || echo 0)
    # Debezium sends the changes in order: if the marker is in, everything before it is at least in Kafka.
    if [ "${seen:-0}" -ge "$mark" ]; then left=$(pending); [ "$left" = 0 ] && break; fi
    [ $((SECONDS - t0)) -lt "${DRAIN_TIMEOUT:-1200}" ] || { log "drain timeout: seen=$seen mark=$mark pending=${left:-?}"; return 1; }
    sleep 3
  done
  log "drained in $((SECONDS - t0)) s"
}
