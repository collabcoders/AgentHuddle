#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

if [ "$(uname)" != "Darwin" ]; then
  echo "make-installer.sh needs macOS with Xcode."
  exit 1
fi

adhoc=0
no_open=0
for arg in "$@"; do
  case "$arg" in
    --adhoc) adhoc=1 ;;
    --no-open) no_open=1 ;;
    *)
      echo "Unknown argument: $arg (expected --adhoc and/or --no-open)"
      exit 1
      ;;
  esac
done

echo "Building Agent Huddle (Release, universal)… this takes a few minutes."

mkdir -p .build
BUILD_LOG=".build/make-installer.log"
if ! xcodebuild -project "Agent Huddle.xcodeproj" -scheme "Agent Huddle" \
    -configuration Release -destination 'generic/platform=macOS' \
    -derivedDataPath .build/installer \
    ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
    CODE_SIGNING_ALLOWED=NO \
    build > "$BUILD_LOG" 2>&1; then
  echo "Build failed — the errors are below; full log: $BUILD_LOG"
  grep -E "error:|BUILD FAILED" "$BUILD_LOG" | sort -u | head -40
  exit 1
fi

APP=".build/installer/Build/Products/Release/Agent Huddle.app"
BIN="$APP/Contents/MacOS/Agent Huddle"
if [ ! -e "$APP" ]; then
  echo "Build finished but the app was not found at $APP"
  exit 1
fi

# --- Signing -----------------------------------------------------------------
# Same identity choice as run-app.sh: the first installed "Apple Development" identity, falling
# back to ad hoc. `--options runtime` (hardened runtime) either way, since `codesign --verify
# --deep --strict` is checked below. `--adhoc` skips the Keychain lookup entirely (CI uses this —
# the runner is Johnny's own Mac and must never touch his Keychain).
identity=""
if [ "$adhoc" -eq 0 ]; then
  identity=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 "Apple Development" | sed -E 's/.*"(.+)".*/\1/' || true)
fi

if [ -n "$identity" ]; then
  if ! codesign --force --deep --options runtime --sign "$identity" "$APP"; then
    echo "Signing with \"$identity\" failed."
    exit 1
  fi
  echo "Signed with: $identity"
else
  if ! codesign --force --deep --options runtime --sign - "$APP"; then
    echo "Ad hoc signing failed."
    exit 1
  fi
  echo "Signed ad hoc (no Apple Development identity installed, or --adhoc was passed)."
fi

# --- Checks before packing, fail loudly ---------------------------------------
archs=$(lipo -archs "$BIN")
for want in arm64 x86_64; do
  case " $archs " in
    *" $want "*) ;;
    *)
      echo "Built binary is missing architecture '$want' (has: $archs)"
      exit 1
      ;;
  esac
done
echo "Architectures: $archs"

if ! codesign --verify --deep --strict "$APP"; then
  echo "codesign --verify --deep --strict failed on $APP"
  exit 1
fi
echo "Signature verified."

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist" 2>/dev/null || true)
if [ -z "$VERSION" ]; then
  echo "Could not read CFBundleShortVersionString from $APP/Contents/Info.plist"
  exit 1
fi
echo "Version: $VERSION"

icon_file=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIconFile" "$APP/Contents/Info.plist" 2>/dev/null || true)
icon_name=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIconName" "$APP/Contents/Info.plist" 2>/dev/null || true)
if [ -z "$icon_file" ] && [ -z "$icon_name" ]; then
  echo "Info.plist has neither CFBundleIconFile nor CFBundleIconName — the app icon didn't wire up."
  exit 1
fi
if ! find "$APP/Contents/Resources" -maxdepth 1 -name "*.icns" -print -quit | grep -q .; then
  echo "No .icns found in $APP/Contents/Resources — the app icon didn't compile."
  exit 1
fi
echo "App icon present (CFBundleIconFile=$icon_file CFBundleIconName=$icon_name)."

# --- Background image: combine @1x/@2x into one retina TIFF if possible ------
BG_DIR="Tools/installer"
BG_TIFF="$BG_DIR/background.tiff"
rm -f "$BG_TIFF"
if command -v tiffutil >/dev/null 2>&1; then
  tiffutil -cathidpicheck "$BG_DIR/background.png" "$BG_DIR/background@2x.png" -out "$BG_TIFF" >/dev/null
else
  echo "tiffutil not found; the DMG background will be non-retina (background.png only)."
fi

# --- DMG via dmgbuild, through uv, pinned ------------------------------------
UV_BIN="$(command -v uv || true)"
if [ -z "$UV_BIN" ] && [ -x "$HOME/.local/bin/uv" ]; then
  UV_BIN="$HOME/.local/bin/uv"
fi
if [ -z "$UV_BIN" ]; then
  echo "uv is required to build the DMG (pinned dmgbuild, no system install)."
  echo "Install it: curl -LsSf https://astral.sh/uv/install.sh | sh"
  exit 1
fi

mkdir -p dist
OUT="dist/Agent-Huddle-$VERSION.dmg"
rm -f "$OUT"

echo "Building $OUT with dmgbuild…"
"$UV_BIN" run --no-project --with dmgbuild==1.6.7 -- dmgbuild \
  -s "$BG_DIR/dmg_settings.py" \
  -D app="$APP" \
  -D installer_dir="$(cd "$BG_DIR" && pwd)" \
  "Agent Huddle" "$OUT"

rm -f "$BG_TIFF"

if [ ! -e "$OUT" ]; then
  echo "dmgbuild finished but $OUT was not found."
  exit 1
fi

echo "$OUT"
echo "Drag Agent Huddle to Applications"

if [ "$no_open" -eq 0 ]; then
  # The app has no Quit command, and Finder refuses to replace an app that is running.
  if pkill -x "Agent Huddle"; then
    echo "Quit the running copy of Agent Huddle so it can be replaced."
  fi
  open "$OUT"
fi
