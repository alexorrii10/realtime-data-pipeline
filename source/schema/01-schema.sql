-- Operational database: the application knows nothing about the pipeline.
CREATE TABLE businesses (
  id         bigint PRIMARY KEY,
  name       text NOT NULL,
  category   text NOT NULL,
  city       text NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE resources (
  id           bigint PRIMARY KEY,
  business_id  bigint NOT NULL REFERENCES businesses (id),
  name         text NOT NULL,
  slot_minutes int NOT NULL
);
CREATE TABLE customers (
  id         bigint PRIMARY KEY,
  segment    text NOT NULL,
  created_at timestamptz NOT NULL
);
CREATE TABLE reservations (
  id           bigint PRIMARY KEY,
  business_id  bigint NOT NULL REFERENCES businesses (id),
  resource_id  bigint NOT NULL REFERENCES resources (id),
  customer_id  bigint NOT NULL REFERENCES customers (id),
  starts_at    timestamptz NOT NULL,
  ends_at      timestamptz NOT NULL,
  status       text NOT NULL CHECK (status IN ('confirmed', 'cancelled', 'completed')),
  price_cents  int NOT NULL CHECK (price_cents >= 0),
  created_at   timestamptz NOT NULL,
  cancelled_at timestamptz,
  updated_at   timestamptz NOT NULL DEFAULT clock_timestamp()
);
-- A DELETE event must carry the whole old row, not only its key.
ALTER TABLE reservations REPLICA IDENTITY FULL;
