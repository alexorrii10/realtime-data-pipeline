CREATE SCHEMA IF NOT EXISTS lake.bronze;
CREATE TABLE IF NOT EXISTS lake.bronze.reservations (
  id bigint, business_id bigint, resource_id bigint, customer_id bigint,
  starts_at timestamp(6) with time zone, ends_at timestamp(6) with time zone, status varchar, price_cents integer,
  created_at timestamp(6) with time zone, cancelled_at timestamp(6) with time zone, updated_at timestamp(6) with time zone,
  __op varchar, __table varchar, __lsn bigint, __source_ts_ms bigint, __deleted varchar,
  _kafka_partition integer, _kafka_offset bigint, _kafka_ts bigint
) WITH (format = 'PARQUET');
CREATE TABLE IF NOT EXISTS lake.bronze.businesses (
  id bigint, name varchar, category varchar, city varchar, updated_at timestamp(6) with time zone,
  __op varchar, __table varchar, __lsn bigint, __source_ts_ms bigint, __deleted varchar,
  _kafka_partition integer, _kafka_offset bigint, _kafka_ts bigint
) WITH (format = 'PARQUET');
CREATE TABLE IF NOT EXISTS lake.bronze.resources (
  id bigint, business_id bigint, name varchar, slot_minutes integer,
  __op varchar, __table varchar, __lsn bigint, __source_ts_ms bigint, __deleted varchar,
  _kafka_partition integer, _kafka_offset bigint, _kafka_ts bigint
) WITH (format = 'PARQUET');
CREATE TABLE IF NOT EXISTS lake.bronze.customers (
  id bigint, segment varchar, created_at timestamp(6) with time zone,
  __op varchar, __table varchar, __lsn bigint, __source_ts_ms bigint, __deleted varchar,
  _kafka_partition integer, _kafka_offset bigint, _kafka_ts bigint
) WITH (format = 'PARQUET');
