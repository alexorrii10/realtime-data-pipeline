#!/usr/bin/env bash
. "$(dirname "$0")/lib.sh"
if [ ! -f secrets/app_password ]; then
  log "generating passwords"; mkdir -p secrets; umask 077
  gen() { openssl rand -hex 16; }
  app=$(gen) dbz=$(gen) cat=$(gen) key=$(openssl rand -hex 10) sec=$(gen) enc=$(gen)
  printf %s "$app" >secrets/app_password; printf %s "$dbz" >secrets/debezium_password; printf %s "$cat" >secrets/catalog_password
  printf '{"identities":[{"name":"lake","credentials":[{"accessKey":"%s","secretKey":"%s"}],"actions":["Admin","Read","Write","List","Tagging"]}]}' "$key" "$sec" >secrets/s3_config
  printf 'debezium.password=%s\ns3.access=%s\ns3.secret=%s\n' "$dbz" "$key" "$sec" >secrets/connect.properties
  printf 'S3_ACCESS_KEY=%s\nS3_SECRET_KEY=%s\n' "$key" "$sec" >secrets/trino.env
  printf 'LAKEKEEPER__PG_DATABASE_URL_READ=postgresql://catalog:%s@catalog-db:5432/catalog\nLAKEKEEPER__PG_DATABASE_URL_WRITE=postgresql://catalog:%s@catalog-db:5432/catalog\nLAKEKEEPER__PG_ENCRYPTION_KEY=%s\nLAKEKEEPER__AUTHZ_BACKEND=allowall\n' "$cat" "$cat" "$enc" >secrets/catalog.env
  printf 'SOURCE_URL=postgresql://app:%s@postgres:5432/reservas\n' "$app" >secrets/tools.env
  chmod 644 secrets/*  # read by unprivileged users inside the containers; the folder itself stays private
fi
log "building images"; docker compose --profile tools build -q
docker compose up -d --quiet-pull --wait --wait-timeout 300
log "storage and catalog"
. secrets/trino.env
docker compose exec -T storage sh -c 'echo "s3.bucket.create -name lake" | weed shell' >/dev/null
api=http://127.0.0.1:8181/management/v1
if ! curl -fsS "$api/info" | grep -q '"bootstrapped":true'; then
  # The catalog asks a person to accept its terms the first time. The script does not do it for you.
  if [ "${ACCEPT_LAKEKEEPER_TERMS:-}" != yes ]; then
    log "Lakekeeper needs you to accept its terms of use: https://docs.lakekeeper.io/docs/latest/bootstrap/ (license: https://docs.lakekeeper.io/about/license/)"
    log "If you agree, run: ACCEPT_LAKEKEEPER_TERMS=yes make up"; exit 3
  fi
  curl -fsS -X POST "$api/bootstrap" -H 'content-type: application/json' -d '{"accept-terms-of-use":true}'
fi
curl -fsS "$api/warehouse" | grep -q '"name":"lake"' || curl -fsS -X POST "$api/warehouse" -H 'content-type: application/json' -d '{
  "warehouse-name":"lake","project-id":"00000000-0000-0000-0000-000000000000",
  "storage-profile":{"type":"s3","bucket":"lake","key-prefix":"wh","endpoint":"http://storage:8333","region":"us-east-1","path-style-access":true,"flavor":"s3-compat","sts-enabled":false,"remote-signing-enabled":false},
  "storage-credential":{"type":"s3","credential-type":"access-key","aws-access-key-id":"'"$S3_ACCESS_KEY"'","aws-secret-access-key":"'"$S3_SECRET_KEY"'"}}' >/dev/null
for i in $(seq 60); do sql "SELECT 1" >/dev/null && break; sleep 2; done
docker compose exec -T trino trino --execute "$(cat scripts/bronze.sql)" >/dev/null 2>&1
docker compose exec -T kafka /opt/kafka/bin/kafka-topics.sh --bootstrap-server localhost:9092 --create --if-not-exists --topic control-iceberg --partitions 1 >/dev/null
for t in reservations businesses resources customers; do docker compose exec -T kafka /opt/kafka/bin/kafka-topics.sh --bootstrap-server localhost:9092 --create --if-not-exists --topic reservas.public.$t --partitions 3 --config compression.type=lz4 >/dev/null; done
log "ready. Next: make seed"
