#!/bin/bash
# Minimum permissions for Debezium: replication and SELECT on the published tables. No superuser.
set -euo pipefail
password=$(cat /run/secrets/debezium_password)
psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" -v pw="$password" <<'SQL'
CREATE ROLE debezium WITH LOGIN REPLICATION PASSWORD :'pw';
GRANT USAGE ON SCHEMA public TO debezium;
GRANT SELECT ON businesses, resources, customers, reservations TO debezium;
-- Created here, by the owner, so that Debezium does not need permission to create it.
CREATE PUBLICATION pipeline FOR TABLE businesses, resources, customers, reservations;
SQL
