# Data Lakehouse — Quick Demo

A self-contained, ~2-minute-to-start lakehouse demo on Docker:

**MinIO AIStor** (object store **and** Iceberg REST catalog) + **Apache Spark** + **Trino**,
loading **5,000,000 rows** of generated NYC-style taxi trips into one Apache Iceberg table
that both engines read and write.

Everything you need is in this repository. The stack uses its own compose project, network,
volumes and `4xxxx` host ports, so it won't collide with anything else you have running.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/architecture-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="docs/architecture-light.svg">
    <img alt="Spark loads a 5M-row CSV into one Apache Iceberg table on MinIO AIStor; Trino reads and writes the same table through the same Iceberg REST catalog." src="docs/architecture-light.svg" width="900">
  </picture>
</p>

All the figures in that diagram are measured, not aspirational — see
[`DEMO.md`](./DEMO.md) for the run that produced them.

---

## Quick start

```bash
git clone https://github.com/amhhaggag/lakehouse-demo.git
cd lakehouse-demo
./setup.sh
```

Then open **[`DEMO.md`](./DEMO.md)** and paste your way down it.

`setup.sh` is idempotent: it checks prerequisites, puts the AIStor license in place, writes
`.env`, generates the CSV, starts MinIO, creates the Iceberg warehouse, and starts Trino and
Spark. Re-running it skips whatever is already done.

Tear it down with `./teardown.sh` (add `--all` to also delete the generated CSV).

---

## Prerequisites

- **Docker** + **Docker Compose v2**
- **Python 3** (standard library only — nothing to `pip install`)
- **A MinIO AIStor license file.** Get a free one (AIStor FREE) at <https://min.io/pricing>
  and save it as `minio.license` in the repository root. It is deliberately git-ignored —
  you must supply your own. (`setup.sh` will also pick up `../minio.license` if you happen
  to have one alongside.)
- **~1 GB free disk** (407 MB CSV + ~64 MB Parquet + images)
- **Internet on first run** — Docker images, plus ~100 MB of Iceberg jars that Spark pulls
  via Ivy and then caches in a volume

---

## Ports

All on the `4xxxx` scheme so they never collide with the parent stack's `3xxxx`.

| Service | URL | Login |
|---|---|---|
| MinIO console | http://localhost:49001 | `minioadmin` / `minioadmin123` |
| MinIO S3 API + Iceberg REST catalog | http://localhost:49000 | same |
| Trino Web UI | http://localhost:48090 | any username, no password |
| Spark UI | http://localhost:44040 | only live during a query |

Change any of them in `.env` and re-run `./setup.sh`.

---

## What's in here

```
lakehouse-demo/
├── DEMO.md                    ← the demo script: copy-paste, with explanations
├── README.md                  ← you are here
├── setup.sh                   ← one command to get demo-ready (idempotent)
├── teardown.sh                ← docker compose down -v  [--all also drops the CSV]
├── generate_trips.py          ← stdlib-only generator, deterministic, 5M rows in ~14 s
├── docker-compose.yml         ← minio + mc-init + trino + spark
├── .env.example               ← ports, credentials, image tags, row count
├── scripts/init-warehouse.sh  ← one-shot: creates the "demo" Iceberg warehouse
├── spark/spark-defaults.conf  ← Spark → Iceberg REST catalog (SigV4) + S3
├── trino/etc/catalog/iceberg.properties   ← Trino → the same catalog
├── sql/
│   ├── 01_spark_load.sql      ← Spark: CSV → partitioned Iceberg table
│   ├── 02_trino_analytics.sql ← Trino: aggregations over the same 5M rows
│   ├── 03_trino_write.sql     ← Trino: INSERT / UPDATE / DELETE
│   ├── 04_spark_features.sql  ← Spark: read back + snapshots, files, schema evolution
│   └── 99_cleanup.sql         ← drop table + namespace
└── data/trips_5m.csv          ← generated (git-ignored, 407 MB)
```

## The dataset

`generate_trips.py` writes `trip_id, vendor, pickup_zone, dropoff_zone, passenger_count,
trip_distance, fare_amount, tip_amount, payment_type, pickup_ts` for 5,000,000 trips across
90 days (2026-04-01 → 2026-06-29) and 15 NYC zones.

It's shaped so the demo queries actually say something: zones are Pareto-weighted, airport
trips are long and expensive, card riders tip ~10–30% while cash riders essentially never
do, and pickups follow a rush-hour curve. The seed is fixed, so **every run produces
byte-identical data and the numbers quoted in `DEMO.md` always match**.

```bash
python3 generate_trips.py                 # 5,000,000 rows -> data/trips_5m.csv
python3 generate_trips.py 500000 --force  # smaller, faster demo
```

## Naming

| | Spark | Trino |
|---|---|---|
| Catalog | `demo` | `iceberg` |
| Table | `demo.nyc.trips` | `iceberg.nyc.trips` |

Same physical table in `s3://demo/` — that's the whole point of the demo.

---

## Notes

- Credentials are sandbox defaults and appear in three places that must stay in sync:
  `.env`, `spark/spark-defaults.conf`, `trino/etc/catalog/iceberg.properties`.
- Everything is plain HTTP on a private Docker network. Not a production configuration.
- Trino **477+** is required — `iceberg.rest-catalog.security=SIGV4` was introduced there.
- A "MinIO Community License" banner in the MinIO logs is expected.
