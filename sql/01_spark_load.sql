-- ─────────────────────────────────────────────────────────────────────────
-- STEP 1 — Spark loads the 5,000,000-row CSV into an Iceberg table.
--
-- Run with:  docker exec demo-spark /opt/spark/bin/spark-sql -f /sql/01_spark_load.sql
-- ─────────────────────────────────────────────────────────────────────────

CREATE NAMESPACE IF NOT EXISTS demo.nyc;

DROP TABLE IF EXISTS demo.nyc.trips;

-- One physical table in MinIO, partitioned by pickup day (~90 partitions).
CREATE TABLE demo.nyc.trips (
  trip_id          BIGINT,
  vendor           STRING,
  pickup_zone      STRING,
  dropoff_zone     STRING,
  passenger_count  INT,
  trip_distance    DOUBLE,
  fare_amount      DECIMAL(10,2),
  tip_amount       DECIMAL(10,2),
  payment_type     STRING,
  pickup_ts        TIMESTAMP,
  written_by       STRING
)
USING iceberg
PARTITIONED BY (days(pickup_ts));

-- The raw CSV, read straight off the mounted volume. inferSchema is off, so
-- Spark makes exactly one pass over the file and we CAST explicitly below.
CREATE OR REPLACE TEMPORARY VIEW raw_trips
USING csv
OPTIONS (
  path      '/data/trips_5m.csv',
  header    'true',
  inferSchema 'false'
);

INSERT INTO demo.nyc.trips
SELECT
  CAST(trip_id         AS BIGINT),
  vendor,
  pickup_zone,
  dropoff_zone,
  CAST(passenger_count AS INT),
  CAST(trip_distance   AS DOUBLE),
  CAST(fare_amount     AS DECIMAL(10,2)),
  CAST(tip_amount      AS DECIMAL(10,2)),
  payment_type,
  CAST(pickup_ts       AS TIMESTAMP),
  'spark'
FROM raw_trips;

SELECT '--- rows now in demo.nyc.trips ---' AS marker;

SELECT
  count(*)                              AS row_count,
  round(sum(fare_amount), 2)            AS total_fares,
  round(sum(tip_amount), 2)             AS total_tips,
  min(pickup_ts)                        AS first_pickup,
  max(pickup_ts)                        AS last_pickup
FROM demo.nyc.trips;
