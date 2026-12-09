#!/bin/sh
# Regenerate api/ (Hetzner's API, library hetzner_api) from
# gen/spec/cloud.json and gen/spec/hetzner.json, then format it. The
# output is committed, so that building the packages needs neither the
# specifications nor the generator. gen/update-spec.sh fetches new
# specifications.
set -eu
cd "$(dirname "$0")/.."
dune build ./gen/src/hetzner_gen.exe
rm -rf _api.new
trap 'rm -rf _api.new' EXIT INT TERM
./_build/default/gen/src/hetzner_gen.exe gen/spec/cloud.json gen/spec/hetzner.json _api.new
JOBS=$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)
find _api.new \( -name '*.ml' -o -name '*.mli' \) -print0 | xargs -0 -P "$JOBS" -n 20 ocamlformat --enable-outside-detected-project -i
rm -rf api
mv _api.new api
