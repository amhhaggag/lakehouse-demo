#!/usr/bin/env bash
# Tear the demo down.
#   ./teardown.sh         stop containers, delete volumes (data + Ivy jar cache)
#   ./teardown.sh --all   also delete the generated CSV
set -euo pipefail

cd "$(dirname "$0")"

printf '\n\033[1;36m==> Stopping the demo stack and removing its volumes\033[0m\n'
docker compose down -v --remove-orphans

if [ "${1:-}" = "--all" ]; then
  printf '\n\033[1;36m==> Removing the generated CSV\033[0m\n'
  rm -fv data/*.csv
fi

printf '\n    Done. Only this stack (compose project "lakehouse-demo") was touched.\n'
printf '    Bring the demo back with: ./setup.sh\n\n'
