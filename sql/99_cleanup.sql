-- ─────────────────────────────────────────────────────────────────────────
-- Drop the demo table and namespace, leaving the warehouse in place.
--
-- Run with:  docker exec demo-spark /opt/spark/bin/spark-sql -f /sql/99_cleanup.sql
-- ─────────────────────────────────────────────────────────────────────────

DROP TABLE IF EXISTS demo.nyc.trips;
DROP NAMESPACE IF EXISTS demo.nyc;

SHOW NAMESPACES IN demo;
