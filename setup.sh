#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────
# One command to get the demo ready:
#   license -> .env -> 5M-row CSV -> MinIO -> warehouse -> Trino + Spark
# Idempotent: safe to re-run. Then follow DEMO.md.
# ─────────────────────────────────────────────────────────────────────────
set -euo pipefail

cd "$(dirname "$0")"

bold() { printf '\n\033[1;36m==> %s\033[0m\n' "$1"; }
warn() { printf '\033[1;33m    %s\033[0m\n' "$1"; }
die()  { printf '\n\033[1;31mERROR: %s\033[0m\n' "$1" >&2; exit 1; }

# ---------------------------------------------------------------- 1. preflight
bold "1/6  Checking prerequisites"
command -v docker >/dev/null 2>&1 || die "docker is not installed or not on PATH."
docker compose version >/dev/null 2>&1 || die "Docker Compose v2 is required (\`docker compose\`)."
command -v python3 >/dev/null 2>&1 || die "python3 is required to generate the demo CSV."
docker info >/dev/null 2>&1 || die "Cannot talk to the Docker daemon. Is it running?"

free_kb=$(df -Pk . | awk 'NR==2 {print $4}')
if [ "$free_kb" -lt 2097152 ]; then
  warn "Less than 2 GB free on this filesystem — the CSV alone is ~400 MB."
fi
echo "    docker $(docker version --format '{{.Server.Version}}' 2>/dev/null || echo '?'), $(python3 -V)"

# ---------------------------------------------------------------- 2. license
bold "2/6  MinIO AIStor license"
if [ -f minio.license ]; then
  echo "    ./minio.license present."
elif [ -f ../minio.license ]; then
  cp ../minio.license ./minio.license
  echo "    Copied ../minio.license -> ./minio.license"
else
  die "No ./minio.license found.
  MinIO AIStor needs a license file. Get a free one at https://min.io/pricing
  (AIStor FREE) and save it as:  $(pwd)/minio.license"
fi

# ---------------------------------------------------------------- 3. env
bold "3/6  Environment file"
if [ -f .env ]; then
  echo "    ./.env present."
else
  cp .env.example .env
  echo "    Created ./.env from .env.example"
fi
# shellcheck disable=SC1091
set -a; . ./.env; set +a
echo "    warehouse=${WAREHOUSE}  minio=${MINIO_API_PORT}/${MINIO_CONSOLE_PORT}  trino=${TRINO_PORT}  spark-ui=${SPARK_UI_PORT}"

# ---------------------------------------------------------------- 4. dataset
bold "4/6  Demo dataset (${ROWS} rows)"
python3 generate_trips.py "${ROWS}" "${CSV_PATH}"

# ---------------------------------------------------------------- 5. stack
bold "5/6  Starting the stack"
docker compose up -d minio
docker compose up mc-init
docker compose up -d trino spark

# ---------------------------------------------------------------- 6. wait
bold "6/6  Waiting for Trino to finish starting"
for i in $(seq 1 60); do
  if docker exec demo-trino curl -sf http://localhost:8080/v1/info 2>/dev/null | grep -q '"starting":false'; then
    echo "    Trino is ready."
    break
  fi
  [ "$i" -eq 60 ] && die "Trino did not become ready. Check: docker compose logs trino"
  sleep 2
done

docker compose ps

cat <<EOF

  ┌──────────────────────────────────────────────────────────────┐
  │  Lakehouse demo is up.                                       │
  ├──────────────────────────────────────────────────────────────┤
  │  MinIO console   http://localhost:${MINIO_CONSOLE_PORT}   ${MINIO_ROOT_USER} / ${MINIO_ROOT_PASSWORD}
  │  Trino UI        http://localhost:${TRINO_PORT}   (user: any name)
  │  Spark UI        http://localhost:${SPARK_UI_PORT}   (only during a query)
  │  Dataset         ${CSV_PATH}
  └──────────────────────────────────────────────────────────────┘

  Next:  open DEMO.md and paste your way down it.

  NOTE: the first spark-sql command downloads ~100 MB of Iceberg jars
        (cached afterwards). Give it a minute.

EOF
