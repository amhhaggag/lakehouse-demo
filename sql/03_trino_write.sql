-- ─────────────────────────────────────────────────────────────────────────
-- STEP 3 — Trino WRITES into the table Spark created, including row-level
-- UPDATE and DELETE (Iceberg v2 merge-on-read). Then Spark reads it back.
--
-- Run with:
--   docker exec -i demo-trino trino --server http://localhost:8080 \
--     --catalog iceberg --schema nyc < sql/03_trino_write.sql
-- ─────────────────────────────────────────────────────────────────────────

-- 1. Append three new trips, tagged so we can tell who wrote what.
INSERT INTO trips VALUES
  (9000001, 'MetroRide', 'JFK Airport', 'Midtown',     2, 18.40, DECIMAL '58.20', DECIMAL '11.60', 'card', TIMESTAMP '2026-05-04 07:45:00', 'trino'),
  (9000002, 'CityCab',   'Midtown',     'Harlem',      1,  5.10, DECIMAL '19.35', DECIMAL '3.90',  'card', TIMESTAMP '2026-05-04 18:12:00', 'trino'),
  (9000003, 'BoroTaxi',  'Williamsburg','Astoria',     3,  7.60, DECIMAL '25.80', DECIMAL '0.00',  'cash', TIMESTAMP '2026-05-04 21:03:00', 'trino');

-- 2. Row-level UPDATE on a 5M-row table — Iceberg writes a delete file plus a
--    new data file; nothing is rewritten wholesale.
UPDATE trips
SET tip_amount = DECIMAL '15.00'
WHERE trip_id = 9000001;

-- 3. Row-level DELETE.
DELETE FROM trips WHERE trip_id = 9000003;

-- 4. What Trino left behind.
SELECT written_by, count(*) AS rows
FROM trips
GROUP BY written_by
ORDER BY written_by;

SELECT trip_id, pickup_zone, dropoff_zone, fare_amount, tip_amount, written_by
FROM trips
WHERE written_by = 'trino'
ORDER BY trip_id;
