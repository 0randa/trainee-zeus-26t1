#!/usr/bin/env bash
# Exercise migration startup and HTTP readiness against disposable PostgreSQL.
set -euo pipefail
cd "$(dirname "$0")/.."
cargo build --locked --target-dir target

server_log=$(mktemp)
database=
server_pid=
stop_server() {
    if [[ -n "$server_pid" ]]; then
        kill "$server_pid" 2>/dev/null || true
        wait "$server_pid" 2>/dev/null || true
        server_pid=
    fi
}
cleanup() {
    stop_server
    if [[ -n "$database" ]]; then
        docker rm -fv "$database" >/dev/null
    fi
    rm -f "$server_log"
}
trap cleanup EXIT

database=$(docker run -d -p 127.0.0.1::5432 -e POSTGRES_PASSWORD=readiness-test postgres:17-alpine)
db_address=$(docker port "$database" 5432/tcp)
# The image's temporary init server only listens on its Unix socket.
for ((attempt=0; attempt<100; attempt++)); do
    if docker exec "$database" pg_isready -q -h 127.0.0.1 -U postgres; then break; fi
    sleep 0.2
done
docker exec "$database" pg_isready -q -h 127.0.0.1 -U postgres

start_server() {
    : >"$server_log"
    BIND_ADDR=127.0.0.1:0 DATABASE_URL="postgres://postgres:readiness-test@$db_address/postgres" \
        ./target/debug/code-telephone >>"$server_log" 2>&1 &
    server_pid=$!

    # Read the OS-assigned port so concurrent runs can use the same host.
    for ((attempt=0; attempt<100; attempt++)); do
        base_url=$(sed -n 's/^Listening on //p' "$server_log")
        if [[ -n "$base_url" ]]; then return 0; fi
        if ! kill -0 "$server_pid" 2>/dev/null; then break; fi
        sleep 0.1
    done
    cat "$server_log" >&2
    return 1
}

run_psql() {
    docker exec -i "$database" psql -XqAt -U postgres -d postgres -v ON_ERROR_STOP=1 "$@"
}

expect_status() {
    local expected=$1 status
    for ((attempt=0; attempt<30; attempt++)); do
        status=$(curl --silent --max-time 4 --output /dev/null --write-out '%{http_code}' \
            "$base_url/api/ready") || status=000
        if [[ "$status" == "$expected" ]]; then
            echo "GET /api/ready returned $status"
            return 0
        fi
        sleep 0.2
    done
    echo "Expected HTTP $expected, last received $status" >&2
    return 1
}

start_server
expect_status 200
run_psql <tests/schema_checks.sql
migration_record=$(run_psql -c 'SELECT row_to_json(m) FROM _sqlx_migrations AS m')
[[ $(run_psql -c 'SELECT version, success FROM _sqlx_migrations') == '1|t' ]]
prompt_ids=$(run_psql -c "SELECT string_agg(id::text, ',' ORDER BY id) FROM prompts")

stop_server
start_server
expect_status 200
run_psql <tests/schema_checks.sql
[[ $(run_psql -c 'SELECT row_to_json(m) FROM _sqlx_migrations AS m') == "$migration_record" ]]
[[ $(run_psql -c "SELECT string_agg(id::text, ',' ORDER BY id) FROM prompts") == "$prompt_ids" ]]
echo "Migration record and prompt IDs preserved across restart"

docker pause "$database" >/dev/null
expect_status 503
docker unpause "$database" >/dev/null
expect_status 200
