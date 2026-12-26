#!/usr/bin/env bash
# Isolated Compose tests for PostgreSQL, MongoDB, and Redis.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PROJECT="devsetup-test-$$"
WORKDIR="$(mktemp -d)"
ENV_FILE="${WORKDIR}/db.env"

cleanup() {
  docker compose --project-name "$PROJECT" --env-file "$ENV_FILE" -f "$ROOT/compose.yaml" down -v >/dev/null 2>&1 || true
  rm -rf "$WORKDIR"
}
trap cleanup EXIT

if ! docker info >/dev/null 2>&1; then
  echo "Docker daemon is not reachable." >&2
  exit 1
fi

free_port() {
  python3 - <<'PY'
import socket
s = socket.socket()
s.bind(("127.0.0.1", 0))
print(s.getsockname()[1])
s.close()
PY
}

cat > "$ENV_FILE" <<EOF
DEV_DB_USER=dev
DEV_DB_PASSWORD=test-password
DEV_DB_NAME=dev
DEV_DB_POSTGRES_PORT=$(free_port)
DEV_DB_MONGO_PORT=$(free_port)
DEV_DB_REDIS_PORT=$(free_port)
EOF

docker compose --project-name "$PROJECT" --env-file "$ENV_FILE" -f "$ROOT/compose.yaml" up -d

wait_healthy() {
  local service="$1"
  local i
  for i in $(seq 1 30); do
    if docker compose --project-name "$PROJECT" --env-file "$ENV_FILE" -f "$ROOT/compose.yaml" ps "$service" | grep -q healthy; then
      return 0
    fi
    sleep 2
  done
  echo "Service ${service} did not become healthy" >&2
  docker compose --project-name "$PROJECT" --env-file "$ENV_FILE" -f "$ROOT/compose.yaml" ps
  return 1
}

wait_healthy postgres
wait_healthy mongo
wait_healthy redis

docker compose --project-name "$PROJECT" --env-file "$ENV_FILE" -f "$ROOT/compose.yaml" exec -T postgres \
  psql -U dev -d dev -c "CREATE TABLE persist(id int); INSERT INTO persist VALUES (1);"
docker compose --project-name "$PROJECT" --env-file "$ENV_FILE" -f "$ROOT/compose.yaml" exec -T mongo \
  mongosh -u dev -p test-password --authenticationDatabase admin --quiet --eval 'db.getSiblingDB("dev").persist.insertOne({id:1})'
docker compose --project-name "$PROJECT" --env-file "$ENV_FILE" -f "$ROOT/compose.yaml" exec -T redis \
  redis-cli -a test-password SET persist 1 >/dev/null

docker compose --project-name "$PROJECT" --env-file "$ENV_FILE" -f "$ROOT/compose.yaml" restart
wait_healthy postgres
wait_healthy mongo
wait_healthy redis

docker compose --project-name "$PROJECT" --env-file "$ENV_FILE" -f "$ROOT/compose.yaml" exec -T postgres \
  psql -U dev -d dev -tAc "SELECT id FROM persist" | grep -q 1
docker compose --project-name "$PROJECT" --env-file "$ENV_FILE" -f "$ROOT/compose.yaml" exec -T mongo \
  mongosh -u dev -p test-password --authenticationDatabase admin --quiet --eval 'db.getSiblingDB("dev").persist.countDocuments()' | grep -q 1
docker compose --project-name "$PROJECT" --env-file "$ENV_FILE" -f "$ROOT/compose.yaml" exec -T redis \
  redis-cli -a test-password GET persist | grep -q 1

echo "Compose database checks passed"
