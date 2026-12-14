#!/bin/bash
# The tic-tac-toe toy of the package manager: prints, beside the contract
# programs/gce/tictactoe/Tic-Tac-Toe.txt, what the contract's functions need
# from the logic package tictactoe:
#   Tic-Tac-Toe-functions.glp   the GLP procedures that call the package
#   Tic-Tac-Toe.packages.json   the program's package map: core, name, version, hash
#   store/packages/<hash>.gpkg  the package the map pins
# from packages/examples/tictactoe (its module built into
# test/fixtures/packages/ by tool/build_examples.sh).  With --check, prints into
# a scratch directory and fails if what is committed differs.
set -e
cd "$(dirname "$0")/.."
DART=${DART:-dart}
OWNER=../programs/gce/tictactoe
OUT=$OWNER
[ "${1:-}" = "--check" ] && OUT=$(mktemp -d)
mkdir -p "$OUT/store"
P=$(mktemp -d)
$DART run bin/gpm.dart pack test/fixtures/packages/tictactoe.json test/fixtures/packages/tictactoe.wasm "$P/tictactoe.gpkg" > /dev/null
$DART run bin/gpm.dart add "$OUT/store" "$P/tictactoe.gpkg" > /dev/null
echo '[{"name": "tictactoe", "min": "1.0.0"}]' > "$P/requires.json"
$DART run bin/gpm.dart map "$OUT/store" "$P/requires.json" > "$OUT/Tic-Tac-Toe.packages.json"
$DART run bin/gpm.dart functions "$P/tictactoe.gpkg" "$OUT/Tic-Tac-Toe-functions.glp"
if [ "${1:-}" = "--check" ]; then
  status=0
  for f in Tic-Tac-Toe-functions.glp Tic-Tac-Toe.packages.json; do
    cmp -s "$OUT/$f" "$OWNER/$f" || { echo "differs: $OWNER/$f"; status=1; }
  done
  for f in "$OUT"/store/packages/*.gpkg; do
    cmp -s "$f" "$OWNER/store/packages/$(basename "$f")" || { echo "differs: $OWNER/store/packages/$(basename "$f")"; status=1; }
  done
  exit $status
fi
