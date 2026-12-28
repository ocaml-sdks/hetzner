#!/bin/sh
# checks/local/run.sh [PORT]: pages, retries and actions through the Lwt,
# Eio and Async runners, against server.py, a local stand-in
# for Hetzner's API. Each runner's output must be expected.txt. The
# stand-in keeps state (a conflict answered once), so it is started again
# for each runner.
set -eu
cd "$(dirname "$0")/../.."
PORT=${1:-8789}
dune build ./checks/local/check_lwt.exe ./checks/local/check_eio.exe ./checks/local/check_async.exe
TMP=$(mktemp -d)
SERVER=
trap 'if [ -n "$SERVER" ]; then kill $SERVER 2>/dev/null || true; fi; rm -rf "$TMP"' EXIT INT TERM
export HCLOUD_BASE_URL="http://127.0.0.1:$PORT" HCLOUD_TOKEN=test
for v in lwt eio async; do
  python3 checks/local/server.py "$PORT" > "$TMP/server.log" 2>&1 &
  SERVER=$!
  sleep 1
  # A stand-in that could not start, such as when another holds the
  # port, has exited: the checks would reach that other one.
  if ! kill -0 "$SERVER" 2>/dev/null; then
    echo "the stand-in did not start: is port $PORT taken?" >&2
    cat "$TMP/server.log" >&2
    exit 1
  fi
  echo "== $v"
  ./_build/default/checks/local/check_$v.exe > "$TMP/$v.txt"
  cat "$TMP/$v.txt"
  kill $SERVER; wait $SERVER 2>/dev/null || true; SERVER=
  diff checks/local/expected.txt "$TMP/$v.txt"
done
echo "expected output: lwt eio async"
