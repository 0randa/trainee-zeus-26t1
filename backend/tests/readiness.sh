#!/usr/bin/env bash
# Exercise the HTTP endpoint against a private, disposable PostgreSQL instance.
set -euo pipefail
cd "$(dirname "$0")/.."
cargo build --locked --target-dir target

server_log=$(mktemp)
database=
server_pid=
cleanup() {
    if [[ -n "$server_pid" ]]; then
        kill "$server_pid" 2>/dev/null || true
        wait "$server_pid" 2>/dev/null || true
    fi
    if [[ -n "$database" ]]; then
        docker rm -fv "$database" >/dev/null
    fi
    rm -f "$server_log"
}
trap cleanup EXIT

database=$(docker run -d -p 127.0.0.1::5432 -e POSTGRES_PASSWORD=readiness-test postgres:17-alpine)
db_address=$(docker port "$database" 5432/tcp)
BIND_ADDR=127.0.0.1:0 DATABASE_URL="postgres://postgres:readiness-test@$db_address/postgres" \
    ./target/debug/code-telephone >"$server_log" 2>&1 &
server_pid=$!

# Read the OS-assigned port so concurrent runs can use the same host.
base_url=
for ((attempt=0; attempt<50; attempt++)); do
    base_url=$(sed -n 's/^Listening on //p' "$server_log")
    if [[ -n "$base_url" ]]; then break; fi
    if ! kill -0 "$server_pid" 2>/dev/null; then break; fi
    sleep 0.1
done
if [[ -z "$base_url" ]]; then
    cat "$server_log" >&2
    exit 1
fi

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

expect_status 200
docker pause "$database" >/dev/null
expect_status 503
docker unpause "$database" >/dev/null
expect_status 200
