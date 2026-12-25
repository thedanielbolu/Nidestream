#!/usr/bin/env bash
# Runs the unit tests, plus the integration tests against a local test server.
#   scripts/test.sh          unit + integration tests
#   scripts/test.sh --unit   unit tests only
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh

EXTRA=()
if [[ -n "${TESTING_PLUGINS:-}" ]]; then
  EXTRA=(-Xswiftc -plugin-path -Xswiftc "$TESTING_PLUGINS")
fi

if [[ "${1:-}" == "--unit" ]]; then
  swift test ${EXTRA[@]+"${EXTRA[@]}"}
  exit
fi

FILES="$(mktemp -d)"
trap 'kill "${SERVER:-0}" 2>/dev/null || true; rm -rf "$FILES"' EXIT
head -c 41943040 /dev/urandom > "$FILES/big.bin"
head -c 5000000 /dev/urandom > "$FILES/disposition.bin"
head -c 100663296 /dev/urandom > "$FILES/huge.bin"
# A free port: on a fixed one the tests could end up talking to another program's server.
PORT=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
python3 scripts/test-server.py "$PORT" "$FILES" &
SERVER=$!
until nc -z 127.0.0.1 "$PORT" 2>/dev/null; do
  kill -0 "$SERVER" 2>/dev/null || { echo "The test server didn't start"; exit 1; }
  sleep 0.1
done
NIDESTREAM_TEST_SERVER="http://127.0.0.1:$PORT" swift test ${EXTRA[@]+"${EXTRA[@]}"}
