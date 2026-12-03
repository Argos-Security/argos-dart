#!/usr/bin/env bash
# Boot the Shelf demo against the repo's mock Argos gateway, then run the
# shared smoke + BLOCK probes. This is exactly what the `Integration · Shelf
# demo` CI job runs, and it behaves the same on a laptop.
#
# Why the mock gateway instead of the real one: the middleware awaits a
# blocklist lookup on *every* request. Pointed at `https://api.argossecops.com`
# from a runner with no egress, the first request waits for the SDK's 30 s
# timeout x 3 retries (x2 lookups) before failing open — far longer than
# `smoke.sh`'s 5 s curl deadline — so `/` is reported as 000 and the job fails
# while later requests (circuit now open) pass. The mock answers instantly and
# deterministically: 403 BLOCK for `<script>`, 200 ALLOW otherwise.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

APP_PORT="${APP_PORT:-18801}"
MOCK_PORT="${MOCK_PORT:-18802}"
APP_LOG="${APP_LOG:-/tmp/argos-shelf-demo.log}"
MOCK_LOG="${MOCK_LOG:-/tmp/argos-mock-gateway.log}"

app_pid=""
mock_pid=""

cleanup() {
  local code=$?
  [[ -n "$app_pid" ]] && kill "$app_pid" 2>/dev/null || true
  [[ -n "$mock_pid" ]] && kill "$mock_pid" 2>/dev/null || true
  [[ -n "$app_pid" ]] && wait "$app_pid" 2>/dev/null || true
  [[ -n "$mock_pid" ]] && wait "$mock_pid" 2>/dev/null || true

  if (( code != 0 )); then
    echo "::group::demo log ($APP_LOG)"
    tail -n 40 "$APP_LOG" 2>/dev/null || echo "(no demo log)"
    echo "::endgroup::"
    echo "::group::mock gateway log ($MOCK_LOG)"
    tail -n 40 "$MOCK_LOG" 2>/dev/null || echo "(no mock log)"
    echo "::endgroup::"
  fi
  exit "$code"
}
trap cleanup EXIT

wait_for() { # url label pid log
  local url=$1 label=$2 pid=$3 log=$4
  for _ in $(seq 1 60); do
    if curl -fsS -o /dev/null --max-time 2 "$url" 2>/dev/null; then
      return 0
    fi
    if ! kill -0 "$pid" 2>/dev/null; then
      echo "::error::$label exited during startup (see $log)"
      return 1
    fi
    sleep 0.5
  done
  echo "::error::$label never answered on $url (see $log)"
  return 1
}

echo "== mock Argos gateway on :$MOCK_PORT"
dart run "$ROOT/tool/mock_argos_server.dart" --port "$MOCK_PORT" >"$MOCK_LOG" 2>&1 &
mock_pid=$!

echo "== Shelf demo on :$APP_PORT (ARGOS_BASE_URL=http://127.0.0.1:$MOCK_PORT)"
(
  cd "$ROOT/todo"
  exec env \
    PORT="$APP_PORT" \
    ARGOS_BASE_URL="http://127.0.0.1:$MOCK_PORT" \
    ARGOS_API_KEY="${ARGOS_API_KEY:-demo-key}" \
    dart run bin/server.dart
) >"$APP_LOG" 2>&1 &
app_pid=$!

wait_for "http://127.0.0.1:$MOCK_PORT/api/v1/me" "mock gateway" "$mock_pid" "$MOCK_LOG"
wait_for "http://127.0.0.1:$APP_PORT/api/todos" "Shelf demo" "$app_pid" "$APP_LOG"

bash "$ROOT/test-apps/_scripts/smoke.sh" "$APP_PORT" "dart/shelf"
bash "$ROOT/test-apps/_scripts/block-fresh.sh" "$APP_PORT" "dart/shelf"

# The BLOCK probe only passes if the demo actually reached the mock gateway.
if ! grep -q "POST /api/v1/ingest" "$MOCK_LOG"; then
  echo "::error::demo never called the mock gateway — check ARGOS_BASE_URL wiring"
  exit 1
fi
echo "== demo <-> mock gateway wiring verified"
