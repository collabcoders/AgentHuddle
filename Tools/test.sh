#!/usr/bin/env bash
# Core gate: build the Swift package and run its tests, then print ONE summary line
# ("SUMMARY: N passed, M failed") that the dev-team harness counts. Works on Linux and macOS.
cd "$(dirname "$0")/.."
# A Linux build box may keep the swift.org toolchain under ~/.local/swift instead of on PATH.
if ! command -v swift >/dev/null 2>&1; then
  for dir in "$HOME"/.local/swift/*/usr/bin; do
    if [ -x "$dir/swift" ]; then PATH="$dir:$PATH"; break; fi
  done
  if [ -d "$HOME/.local/swift/shimlib" ]; then export LD_LIBRARY_PATH="$HOME/.local/swift/shimlib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"; fi
fi
if ! command -v swift >/dev/null 2>&1; then
  echo "swift was not found on PATH"
  echo "SUMMARY: 0 passed, 1 failed"
  exit 1
fi
out=$(swift test --package-path Tools/CorePackage 2>&1)
status=$?
echo "$out" | tail -n 80
line=$(echo "$out" | grep -E "Executed [0-9]+ tests?, with [0-9]+ failures?" | tail -1)
executed=$(echo "$line" | sed -E 's/.*Executed ([0-9]+) tests?.*/\1/')
failed=$(echo "$line" | sed -E 's/.*with ([0-9]+) failures?.*/\1/')
executed=${executed:-0}
failed=${failed:-0}
echo "SUMMARY: $((executed - failed)) passed, ${failed} failed"
exit $status
