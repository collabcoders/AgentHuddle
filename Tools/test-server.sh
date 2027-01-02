#!/usr/bin/env bash
# Server gate: run the Python tests for the `huddle` dashboard plugin
# (Server/huddle/tests/), print ONE summary line the harness counts.
set -uo pipefail
cd "$(dirname "$0")/.."

VENV="Tools/.server-venv"
PY="python3"
if ! "$PY" -c "import fastapi, pytest" >/dev/null 2>&1; then
  if [ ! -x "$VENV/bin/python3" ]; then
    python3 -m venv "$VENV" || { echo "SUMMARY: 0 passed, 1 failed"; exit 1; }
    "$VENV/bin/pip" install --quiet fastapi httpx pytest || { echo "SUMMARY: 0 passed, 1 failed"; exit 1; }
  fi
  # Hermes' own redactor (imported by the tests where /opt/hermes exists) needs ruamel.yaml.
  if ! "$VENV/bin/python3" -c "import ruamel.yaml" >/dev/null 2>&1; then
    "$VENV/bin/pip" install --quiet ruamel.yaml || { echo "SUMMARY: 0 passed, 1 failed"; exit 1; }
  fi
  PY="$VENV/bin/python3"
fi

out=$("$PY" -m pytest Server/huddle/tests -q 2>&1)
status=$?
echo "$out" | tail -n 60
# pytest -q ends with a line like "3 passed in 0.12s" or "1 failed, 2 passed in 0.12s".
summary_line=$(echo "$out" | grep -E "^[0-9]+ (passed|failed|error)" | tail -1)
passed=$(echo "$summary_line" | grep -oE "[0-9]+ passed" | grep -oE "[0-9]+" || echo 0)
failed=$(echo "$summary_line" | grep -oE "[0-9]+ failed" | grep -oE "[0-9]+" || echo 0)
errored=$(echo "$summary_line" | grep -oE "[0-9]+ error" | grep -oE "[0-9]+" || echo 0)
passed=${passed:-0}
failed=${failed:-0}
errored=${errored:-0}
echo "SUMMARY: ${passed} passed, $((failed + errored)) failed"
exit $status
