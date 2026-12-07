#!/usr/bin/env bash
# Bootstrap a private, empty PostgreSQL with backend/migrations and check the result.
set -euo pipefail
cd "$(dirname "$0")/.."

database=
cleanup() {
    if [[ -n "$database" ]]; then
        docker rm -fv "$database" >/dev/null
    fi
}
trap cleanup EXIT

database=$(docker run -d -e POSTGRES_PASSWORD=schema-test postgres:17-alpine)
# The image's init server listens only on a socket, so wait for TCP.
for ((attempt=0; attempt<100; attempt++)); do
    if docker exec "$database" pg_isready -q -h 127.0.0.1 -U postgres; then break; fi
    sleep 0.2
done

run_psql() {
    docker exec -i "$database" psql -q -X -U postgres -d postgres -v ON_ERROR_STOP=1 "$@"
}

shopt -s nullglob
for migration in migrations/*.sql; do
    echo "Applying $migration"
    run_psql --single-transaction <"$migration"
done
run_psql <tests/schema_checks.sql
echo "Schema checks passed"
