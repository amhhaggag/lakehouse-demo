-- ─────────────────────────────────────────────────────────────────────────
-- STEP 4 — Back in Spark: see Trino's writes, then explore what Iceberg
-- gives you for free — snapshots, file layout, schema evolution.
--
-- Run with:  docker exec demo-spark /opt/spark/bin/spark-sql -f /sql/04_spark_features.sql
-- ─────────────────────────────────────────────────────────────────────────

SELECT '--- who wrote what (Spark sees Trino rows) ---' AS marker;
SELECT written_by, count(*) AS rows FROM demo.nyc.trips GROUP BY written_by ORDER BY written_by;

SELECT '--- the rows Trino inserted, read by Spark ---' AS marker;
SELECT trip_id, pickup_zone, dropoff_zone, fare_amount, tip_amount, written_by
FROM demo.nyc.trips WHERE written_by = 'trino' ORDER BY trip_id;

SELECT '--- snapshot history: one snapshot per commit, either engine ---' AS marker;
SELECT snapshot_id, committed_at, operation FROM demo.nyc.trips.snapshots ORDER BY committed_at;

SELECT '--- partitions: ~90 daily partitions from days(pickup_ts) ---' AS marker;
SELECT count(*) AS partition_count, sum(record_count) AS records, sum(file_count) AS data_files
FROM demo.nyc.trips.partitions;

SELECT '--- physical files: Parquet under s3://demo/<table-id>/data/ ---' AS marker;
SELECT
  count(*)                                        AS data_files,
  sum(record_count)                               AS records,
  round(sum(file_size_in_bytes) / 1024.0 / 1024.0, 1) AS total_mb
FROM demo.nyc.trips.files;

SELECT '--- schema evolution: add a column to a 5M-row table ---' AS marker;
ALTER TABLE demo.nyc.trips ADD COLUMN surge_multiplier DOUBLE;

-- Instant: metadata-only change. No data file is touched or rewritten.
DESCRIBE demo.nyc.trips;

SELECT '--- existing rows simply read back NULL for the new column ---' AS marker;
SELECT trip_id, fare_amount, surge_multiplier FROM demo.nyc.trips LIMIT 3;
