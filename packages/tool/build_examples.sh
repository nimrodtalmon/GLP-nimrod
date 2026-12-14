#!/bin/bash
# Builds the example packages written in Rust (examples/*/Cargo.toml) for
# wasm32-unknown-unknown and copies each module to test/fixtures/packages/,
# where the tests read them.  With --check, builds into a scratch copy and
# fails if a committed module differs from what the sources build.
# Needs cargo with the wasm32-unknown-unknown target.
set -e
cd "$(dirname "$0")/.."
OUT=test/fixtures/packages
mkdir -p "$OUT"
status=0
for dir in sinsq vectors chess-board tictactoe tictactoe-board standard-ui; do
  (cd "examples/$dir" && cargo build --quiet --release --target wasm32-unknown-unknown)
  crate=$(echo "$dir" | tr '-' '_')
  built="examples/$dir/target/wasm32-unknown-unknown/release/$crate.wasm"
  if [ "$1" = "--check" ]; then
    if ! cmp -s "$built" "$OUT/$dir.wasm"; then
      echo "differs: $OUT/$dir.wasm"; status=1
    fi
  else
    cp "$built" "$OUT/$dir.wasm"
    cp "examples/$dir/manifest.json" "$OUT/$dir.json"
  fi
done
cp examples/chess/manifest.json "$OUT/chess.json"
exit $status
