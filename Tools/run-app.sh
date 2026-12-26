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

# Round-2 item 7: the build above is unsigned (CODE_SIGNING_ALLOWED=NO, same as CI — CI keeps
# building unsigned on purpose), so macOS treats every rebuild as a brand-new app: Keychain asks
# for the password again and notification permission may be silently refused. Sign it now with
# Johnny's own Apple Development identity when one is installed — that one IS stable across
# rebuilds, so macOS stops re-asking. Round-3 item 6 (PM correction): an AD HOC signature is NOT
# a stable identity — it is derived from the binary's own contents, which change with every
# build, so macOS still treats each ad hoc rebuild as new and may ask again regardless. Ad hoc is
# only ever the fallback when no real identity is installed; it still identifies the binary for
# THIS run, just not across the next rebuild. Never fails the run either way: `set -e` doesn't
# apply inside an `if` condition, so a codesign failure here just falls through to "continuing
# unsigned".
identity=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 "Apple Development" | sed -E 's/.*"(.+)".*/\1/' || true)
if [ -n "$identity" ]; then
  if codesign --force --deep --sign "$identity" "$APP" >/dev/null 2>&1; then
    echo "Signed with: $identity"
  else
    echo "Signing with \"$identity\" failed; continuing unsigned."
  fi
else
  if codesign --force --deep --sign - "$APP" >/dev/null 2>&1; then
    echo "Signed ad hoc: macOS may ask for Keychain access again after each build."
  else
    echo "Ad hoc signing failed; continuing unsigned."
  fi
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
  open_args+=(-g -j --env "HUDDLE_BACKGROUND=1" "$APP")
else
  open_args+=("$APP")
fi

open "${open_args[@]}"
if [ -n "$variant" ]; then
  echo "Agent Huddle is open (HUDDLE_DEMO=$variant)."
else
  echo "Agent Huddle is open."
fi
