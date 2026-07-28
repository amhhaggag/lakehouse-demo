-- ─────────────────────────────────────────────────────────────────────────
-- STEP 2 — Trino queries the very same table Spark just wrote.
-- No copy, no import, no ETL: one table, one catalog, a second engine.
--
-- Run with:
--   docker exec -i demo-trino trino --server http://localhost:8080 \
--     --catalog iceberg --schema nyc < sql/02_trino_analytics.sql
-- ─────────────────────────────────────────────────────────────────────────

-- How much data are we actually talking about?
SELECT count(*) AS trips FROM trips;

-- Busiest pickup zones (the generator skews these on purpose).
SELECT
  pickup_zone,
  count(*)                                       AS trips,
  round(avg(trip_distance), 2)                   AS avg_miles,
  round(sum(fare_amount + tip_amount), 2)        AS revenue
FROM trips
GROUP BY pickup_zone
ORDER BY trips DESC
LIMIT 10;

-- Do riders tip differently depending on how they pay?
SELECT
  payment_type,
  count(*)                                                 AS trips,
  round(avg(tip_amount), 2)                                AS avg_tip,
  round(100.0 * sum(tip_amount) / sum(fare_amount), 1)     AS tip_pct_of_fare
FROM trips
GROUP BY payment_type
ORDER BY trips DESC;

-- Fare distribution — approximate percentiles over 5M rows.
SELECT
  round(approx_percentile(CAST(fare_amount AS DOUBLE), 0.50), 2) AS p50_fare,
  round(approx_percentile(CAST(fare_amount AS DOUBLE), 0.90), 2) AS p90_fare,
  round(approx_percentile(CAST(fare_amount AS DOUBLE), 0.99), 2) AS p99_fare
FROM trips;

-- Rush hour, measured.
SELECT
  hour(pickup_ts) AS pickup_hour,
  count(*)        AS trips
FROM trips
GROUP BY hour(pickup_ts)
ORDER BY trips DESC
LIMIT 5;

-- A partition-pruned query: only 7 of the ~90 daily partitions are touched.
SELECT
  date(pickup_ts)                          AS day,
  count(*)                                 AS trips,
  round(sum(fare_amount + tip_amount), 2)  AS revenue
FROM trips
WHERE pickup_ts >= TIMESTAMP '2026-05-01 00:00:00'
  AND pickup_ts <  TIMESTAMP '2026-05-08 00:00:00'
GROUP BY date(pickup_ts)
ORDER BY day;
