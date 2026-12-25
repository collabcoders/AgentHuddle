#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

if [ "$(uname)" != "Darwin" ]; then
  echo "run-app.sh needs macOS with Xcode."
  exit 1
fi

echo "Building Agent Huddle… (the first build takes a minute or two)"

mkdir -p .build
if ! xcodebuild -project "Agent Huddle.xcodeproj" -scheme "Agent Huddle" \
    -configuration Debug -destination 'platform=macOS' -derivedDataPath .build/xcode \
    CODE_SIGNING_ALLOWED=NO build > .build/run-app.log 2>&1; then
  echo "Build failed — the errors are below; full log: .build/run-app.log"
  grep -E "error:|BUILD FAILED" .build/run-app.log | sort -u | head -40
  exit 1
fi

APP=".build/xcode/Build/Products/Debug/Agent Huddle.app"
if [ ! -e "$APP" ]; then
  echo "Build finished but the app was not found at $APP"
  exit 1
fi

# Quit an already running copy first so the fresh build opens (otherwise `open` just brings
# the old one forward).
pkill -x "Agent Huddle" || true
sleep 1

# Round-2 defect 16: pass a HUDDLE_DEMO variant as a plain argument, e.g.
#   bash Tools/run-app.sh question
#   bash Tools/run-app.sh permission --background
# --background still works on its own (no variant) and in any position.
background=0
variant=""
for arg in "$@"; do
  if [ "$arg" = "--background" ]; then
    background=1
  else
    variant="$arg"
  fi
done

open_args=()
if [ -n "$variant" ]; then
  open_args+=(--env "HUDDLE_DEMO=$variant")
fi
if [ "$background" = "1" ]; then
  open_args+=(-g -j "$APP")
else
  open_args+=("$APP")
fi

open "${open_args[@]}"
if [ -n "$variant" ]; then
  echo "Agent Huddle is open (HUDDLE_DEMO=$variant)."
else
  echo "Agent Huddle is open."
fi
