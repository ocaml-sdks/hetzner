#!/bin/sh
# gen/update-spec.sh: update gen/spec/cloud.json and gen/spec/hetzner.json
# to the specifications that Hetzner publishes now, at the URLs that
# gen/spec/VERSION names; regenerate the bindings (gen/gen-api.sh), and
# print what changed in their interfaces (openapi-gen-diff, from
# openapi-gen: modules, values and types removed or added). Review the
# changes with git diff, then commit gen/spec and api/ together.
#
# Hetzner's specifications have no version: VERSION records the day each
# was fetched and its SHA-256.
set -eu
cd "$(dirname "$0")/.."
NEW=$(mktemp -d)
OLD=$(mktemp -d)
trap 'rm -rf "$NEW" "$OLD"' EXIT INT TERM
TODAY=$(date -u +%Y-%m-%d)
changed=
: > "$NEW/VERSION"
while read -r kind name url date sha; do
  [ "$kind" = spec ] || continue
  curl -sfL "$url" > "$NEW/$name.json" || { echo "cannot download $url" >&2; exit 1; }
  python3 -I -c 'import json, sys; json.load(open(sys.argv[1]))' "$NEW/$name.json" ||
    { echo "$url: not JSON" >&2; exit 1; }
  new_sha=$(sha256sum "$NEW/$name.json" | cut -c1-64)
  if [ "$new_sha" = "$sha" ]; then
    echo "$name: unchanged since $date"
    echo "spec $name $url $date $sha" >> "$NEW/VERSION"
  else
    echo "$name: changed ($date -> $TODAY)"
    echo "spec $name $url $TODAY $new_sha" >> "$NEW/VERSION"
    changed=yes
  fi
done < gen/spec/VERSION
if [ -z "$changed" ]; then
  echo "The specifications have not changed."
  exit 0
fi
cp -r api "$OLD"
for f in "$NEW"/*.json; do cp "$f" gen/spec/; done
cp "$NEW/VERSION" gen/spec/VERSION
./gen/gen-api.sh
# openapi-gen-diff: from a checkout linked as openapi-gen (see README.md),
# or else installed.
if [ -d openapi-gen/gen/diff ]; then
  dune build ./openapi-gen/gen/diff/openapi_gen_diff.exe
  DIFF=./_build/default/openapi-gen/gen/diff/openapi_gen_diff.exe
else
  DIFF=openapi-gen-diff
fi
"$DIFF" -name API "$OLD/api" api
