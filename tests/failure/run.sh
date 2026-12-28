#!/usr/bin/env bash
# tests/failure/run.sh <n>: starts the generator, causes the failure, waits for everything to be
# processed, transforms and reconciles. The only valid result is 0 differences.
. "$(dirname "$0")/../../scripts/lib.sh"
n=$1
RATE=${RATE:-200}
EVENTS=${EVENTS:-12000}
DOWN=${DOWN:-60}
mkdir -p results/raw
CONNECT=http://127.0.0.1:8083/connectors

stream() {
  tools python source/generator/generator.py stream --seed "$((n * 100 + RANDOM % 90))" \
    --rate "$RATE" --events "$EVENTS" >"results/raw/$n-stream.txt" 2>&1 &
  gen=$!
}
count() { sql "SELECT count(*) FROM lake.bronze.reservations"; }
groups() { docker compose exec -T kafka /opt/kafka/bin/kafka-consumer-groups.sh --bootstrap-server localhost:9092 "$@" </dev/null; }

extra=""
recovery=null
before=$(count)
case $n in
  1)
    title="Kill Kafka Connect in the middle of the load"
    stream
    sleep 25
    docker compose kill connect 2>/dev/null
    t=$SECONDS
    sleep 5
    docker compose up -d --wait connect 2>/dev/null
    recovery=$((SECONDS - t))
    wait "$gen"
    ;;
  2)
    title="Stop Kafka for $DOWN s"
    stream
    sleep 15
    docker compose stop kafka 2>/dev/null
    t=$SECONDS
    sleep "$DOWN"
    extra="rows written at the source while Kafka was down: $(src "SELECT count(*) FROM reservations WHERE updated_at > now() - interval '$DOWN seconds'")"
    docker compose up -d --wait kafka 2>/dev/null
    wait "$gen"
    recovery=$((SECONDS - t))
    ;;
  3)
    title="Process 100,000 events again"
    # Moves the sink back, which is what happens when its position is lost.
    curl -fsS -X PUT "$CONNECT/bronze/stop"
    sleep 8
    groups --group connect-bronze --topic reservas.public.reservations --reset-offsets --shift-by -34000 --execute >/dev/null
    curl -fsS -X PUT "$CONNECT/bronze/resume"
    sleep 5
    ;;
  4)
    title="1,000 events that arrive 24 hours late, after newer ones"
    # Late means: the change was made, its event is missing, newer events of the same rows get in, and then
    # the old one arrives. Taking the table out of the publication inside one transaction does the first part.
    # 500 new reservations and 500 changes of price are held back.
    first=$(src "SELECT max(id) + 1 FROM reservations")
    old="id IN (SELECT id FROM reservations WHERE id < $first ORDER BY id LIMIT 500)"
    last_old=$(src "SELECT max(id) FROM reservations WHERE $old")
    lsn=$(src "BEGIN;
      ALTER PUBLICATION pipeline DROP TABLE reservations;
      INSERT INTO reservations SELECT $first - 1 + g, 1 + g % 200, (g % 200) * 5 + 1, 1 + g, now() - interval '24 hours', now() - interval '23 hours', 'completed', 2500, now() - interval '26 hours', NULL, now() - interval '24 hours' FROM generate_series(1, 500) g;
      UPDATE reservations SET price_cents = 1111, updated_at = now() - interval '24 hours' WHERE $old;
      ALTER PUBLICATION pipeline ADD TABLE reservations;
      SELECT (pg_current_wal_insert_lsn() - '0/0')::bigint;
      COMMIT")
    # The events as Debezium would have written them 24 hours ago, with their real position in the log.
    iso="'YYYY-MM-DD\"T\"HH24:MI:SS.US\"Z\"'"
    src "SELECT '{\"id\":' || id || '}' || chr(9) || json_build_object('id', id, 'business_id', business_id, 'resource_id', resource_id, 'customer_id', customer_id,
        'starts_at', to_char(starts_at AT TIME ZONE 'UTC', $iso), 'ends_at', to_char(ends_at AT TIME ZONE 'UTC', $iso), 'status', status, 'price_cents', price_cents,
        'created_at', to_char(created_at AT TIME ZONE 'UTC', $iso), 'cancelled_at', to_char(cancelled_at AT TIME ZONE 'UTC', $iso), 'updated_at', to_char(updated_at AT TIME ZONE 'UTC', $iso),
        '__deleted', 'false', '__op', CASE WHEN id >= $first THEN 'c' ELSE 'u' END, '__table', 'reservations', '__lsn', $lsn,
        '__source_ts_ms', floor(extract(epoch FROM now() - interval '24 hours') * 1000)::bigint)::text
      FROM reservations WHERE id >= $first OR $old" >results/raw/4-late.txt
    [ "$(wc -l <results/raw/4-late.txt)" -eq 1000 ]
    # Newer changes of the same 500 rows, which do arrive on time.
    src "UPDATE reservations SET price_cents = 2222, updated_at = clock_timestamp() WHERE $old"
    sleep 2
    src "UPDATE reservations SET updated_at = clock_timestamp() WHERE id = $first - 1" # the newest arrival is another row
    drain
    tools scripts/pipeline.sh >"results/raw/4-build-before.txt" 2>&1
    missing=$(tools python quality/reconcile.py | python3 -c 'import json,sys; print(json.load(sys.stdin)["differences"])' || true)
    docker compose exec -T kafka /opt/kafka/bin/kafka-console-producer.sh --bootstrap-server localhost:9092 --topic reservas.public.reservations --reader-property parse.key=true <results/raw/4-late.txt 2>/dev/null
    drain
    # Without rereading the last hour, so that the newer event is not in the batch: only the comparison with
    # what Silver already has can stop the old price from coming back.
    tools scripts/pipeline.sh --vars '{lookback_minutes: 0}' >"results/raw/4-build-late.txt" 2>&1
    late=$(sql "SELECT count(*) FROM lake.bronze.reservations WHERE __lsn = $lsn AND _kafka_ts - __source_ts_ms >= 86400000")
    kept=$(sql "SELECT count(*) FROM lake.gold.fct_reservations WHERE price_cents = 2222 AND reservation_id <= $last_old")
    placed=$(sql "SELECT count(*) FROM lake.gold.fct_reservations WHERE reservation_id >= $first AND date_day = cast(starts_at AT TIME ZONE 'Europe/Madrid' AS date) AND starts_at < current_timestamp - interval '23' hour")
    extra="$missing differences before they arrived; $late arrived late; $placed new ones placed on their day, $kept newer prices kept"
    [ "$missing" = 500 ] && [ "$late" = 1000 ] && [ "$placed" = 500 ] && [ "$kept" = 500 ] || extra="$extra; NOT AS EXPECTED"
    ;;
  5)
    title="Add a column at the source"
    src "ALTER TABLE reservations ADD COLUMN IF NOT EXISTS channel text"
    src "UPDATE reservations SET channel = 'web', updated_at = clock_timestamp() WHERE id <= 300"
    stream
    wait "$gen"
    ;;
  6)
    title="Rename a column at the source"
    src "ALTER TABLE reservations RENAME COLUMN price_cents TO amount_cents"
    src "UPDATE reservations SET amount_cents = amount_cents + 1, updated_at = clock_timestamp() WHERE id <= 300"
    drain
    if tools scripts/pipeline.sh >"results/raw/6-build.txt" 2>&1; then
      extra="NOT detected"
    else
      extra="detected, nothing published"
    fi
    src "ALTER TABLE reservations RENAME COLUMN amount_cents TO price_cents"
    src "UPDATE reservations SET updated_at = clock_timestamp() WHERE id <= 300"
    ;;
  7)
    title="Rebuild Silver and Gold from Bronze"
    # Bronze is the only layer that cannot be recreated, and it is not touched.
    t=$SECONDS
    tools scripts/pipeline.sh --full-refresh >/dev/null
    recovery=$((SECONDS - t))
    ;;
  8)
    title="Debezium stopped while the source writes more than the limit"
    # The limit is lowered to 64 MB so that a laptop can exceed it in seconds. It is set when PostgreSQL
    # starts, and that wins over ALTER SYSTEM, so the source is restarted. It goes back to normal at the end.
    curl -fsS -X PUT "$CONNECT/source/stop"
    sleep 5
    trap 'docker compose up -d --wait postgres 2>/dev/null' EXIT
    SLOT_LIMIT=64MB docker compose up -d --wait postgres 2>/dev/null
    src "UPDATE reservations SET updated_at = clock_timestamp() WHERE id <= 150000"
    for _ in 1 2 3 4 5 6; do src "SELECT pg_switch_wal()" >/dev/null; done
    src "CHECKPOINT"
    extra="slot: $(src "SELECT wal_status FROM pg_replication_slots WHERE slot_name = 'reservas_slot'"); pg_wal: $(src "SELECT pg_size_pretty(sum(size)) FROM pg_ls_waldir()")"
    t=$SECONDS
    # The limit goes back to normal BEFORE recovering. Doing it at the end restarted PostgreSQL under a
    # working Debezium: its task failed after the result was written, and nobody saw it.
    docker compose up -d --wait postgres 2>/dev/null
    trap - EXIT
    tests/failure/recover-slot.sh
    recovery=$((SECONDS - t))
    case $extra in *lost*) ;; *) extra="$extra; THE LIMIT DID NOT ACT" ;; esac
    ;;
esac

t=$SECONDS
drain
drained=$((SECONDS - t))
tools scripts/pipeline.sh >"results/raw/$n-build.txt" 2>&1 || {
  tail -20 "results/raw/$n-build.txt" >&2
  extra="$extra; BUILD FAILED"
}
rec=$(tools python quality/reconcile.py || true)
after=$(count)
export n title extra recovery drained rec before after
python3 scripts/result.py | tee "results/raw/$n.json"
case $extra in *"NOT AS EXPECTED"* | *"DID NOT ACT"* | *"NOT detected"* | *"BUILD FAILED"*) log "the numbers match, but the test did not go as planned: $extra"; exit 1 ;; esac
# The test has to leave the pipeline working, not only the numbers right.
for c in source bronze; do
  curl -fsS "$CONNECT/$c/status" | python3 quality/connector_ok.py || { log "connector $c is not running after the test"; exit 1; }
done
