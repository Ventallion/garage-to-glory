#!/usr/bin/env bash
# Runs the headless tests and fails if any check or script error happens.
# Usage: GODOT=/path/to/godot tests/run.sh
set -u
GODOT="${GODOT:-godot}"
cd "$(dirname "$0")/.."
"$GODOT" --headless --path . --import >/dev/null 2>&1
out="$("$GODOT" --headless --path . --script res://tests/run_tests.gd 2>&1)"
code=$?
echo "$out" | grep -E "PASS|FAIL|failed|checks|SCRIPT ERROR|Parse Error|at: " 
if [ $code -ne 0 ] || echo "$out" | grep -q "SCRIPT ERROR"; then
  echo "TESTS FAILED"; exit 1
fi
echo "ALL TESTS PASSED"
