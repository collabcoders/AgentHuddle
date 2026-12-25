#!/bin/bash
# Installs a GitHub Actions self-hosted runner on this Mac for THIS repo's CI.
# No admin rights, no Homebrew: everything lives in ~/actions-runner-<repo> and runs as a
# per-user LaunchAgent (starts at login, runs while the Mac is awake). One runner per repo —
# collabcoders is a user account, so GitHub offers no shared/org runner.
#
# Usage:   bash Tools/install-ci-runner.sh                  (uses your saved GitHub token — see below)
#          bash Tools/install-ci-runner.sh <registration-token>  (manual: token from the repo's
#                                                                 Settings → Actions → Runners page, valid 1 hour)
#
# Saved token (one per Mac, every repo): the first run without an argument asks once for a GitHub
# personal access token (classic, scope "repo", expiration "No expiration") and stores it in the
# macOS login Keychain (service "github-ci-runner-pat"). Every later install, for any repo, mints its
# own short-lived registration token from it — nothing to copy from GitHub again.
# Forget it:  security delete-generic-password -s github-ci-runner-pat
# Remove:  cd ~/actions-runner-<repo> && ./svc.sh stop && ./svc.sh uninstall && ./config.sh remove --token <removal-token>
#
# Workflows pick this Mac with:  runs-on: [self-hosted, macOS, johnny-mac]
# and fall back to GitHub's paid macOS runners only when a manual run ticks "hosted".
set -euo pipefail
TOKEN="${1:-}"
VER=2.338.2
case "$(uname -m)" in
  arm64)  ARCH=arm64; SHA=25a065af409ffa317ab4d5a3b614dd15fc9c40f2172bc1b35a1b1258e919a388 ;;
  x86_64) ARCH=x64;   SHA=109fff505a34014a7e8d1acb850c33d404811102f572b8fb9788e2fff013cc49 ;;
  *) echo "Unsupported CPU: $(uname -m)"; exit 1 ;;
esac
REPO_URL="$(git -C "$(dirname "$0")" remote get-url origin | sed -E 's#\.git$##; s#^git@github\.com:#https://github.com/#')"
REPO="$(basename "$REPO_URL")"
OWNER_REPO="${REPO_URL#https://github.com/}"

KC_SERVICE="github-ci-runner-pat"
# Registration tokens always expire after 1 hour (GitHub rule), so mint a fresh one from the
# long-lived personal access token kept in the login Keychain.
mint_registration_token() {
  local pat resp tok
  pat="$(security find-generic-password -a "$USER" -s "$KC_SERVICE" -w 2>/dev/null || true)"
  if [ -z "$pat" ]; then
    echo "One-time setup: GitHub personal access token for CI runners (all repos, this Mac)." >&2
    echo "Create it at https://github.com/settings/tokens/new?scopes=repo&description=Mac%20CI%20runners" >&2
    echo "(classic token, scope 'repo', Expiration: No expiration), then paste it here — input is hidden." >&2
    read -r -s -p "Token: " pat; echo >&2
    [ -n "$pat" ] || { echo "No token entered — nothing installed." >&2; return 1; }
    security add-generic-password -U -a "$USER" -s "$KC_SERVICE" -w "$pat"
    echo "Saved in your login Keychain as \"$KC_SERVICE\" — future installs will not ask." >&2
  fi
  if ! resp="$(curl -fsS -X POST -H "Authorization: Bearer $pat" -H "Accept: application/vnd.github+json" \
        "https://api.github.com/repos/$OWNER_REPO/actions/runners/registration-token")"; then
    echo "GitHub refused the saved token for $OWNER_REPO (revoked, expired, or missing the 'repo' scope)." >&2
    echo "Reset it with:  security delete-generic-password -s $KC_SERVICE   then run this script again." >&2
    return 1
  fi
  tok="$(printf '%s\n' "$resp" | sed -n 's/.*"token"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -1)"
  [ -n "$tok" ] || { echo "Unexpected GitHub response: $resp" >&2; return 1; }
  printf '%s' "$tok"
}
if [ -z "$TOKEN" ]; then
  TOKEN="$(mint_registration_token)"
  echo "Got a fresh registration token for $OWNER_REPO from the saved GitHub token."
fi
SLUG="$(echo "$REPO" | tr 'A-Z' 'a-z' | tr -cs 'a-z0-9' '-' | sed 's/-$//')"
DIR="$HOME/actions-runner-$SLUG"
mkdir -p "$DIR"
cd "$DIR"
if [ ! -x ./config.sh ]; then
  echo "Downloading the GitHub Actions runner $VER ($ARCH)…"
  curl -fsSL -o runner.tgz "https://github.com/actions/runner/releases/download/v$VER/actions-runner-osx-$ARCH-$VER.tar.gz"
  GOT="$(shasum -a 256 runner.tgz | cut -d' ' -f1)"
  if [ "$GOT" != "$SHA" ]; then echo "Checksum mismatch ($GOT) — not installing."; rm -f runner.tgz; exit 1; fi
  tar xzf runner.tgz
  rm runner.tgz
fi
xattr -dr com.apple.quarantine . 2>/dev/null || true
if [ -f .service ]; then ./svc.sh stop >/dev/null 2>&1 || true; ./svc.sh uninstall >/dev/null 2>&1 || true; fi
NAME="$(scutil --get ComputerName 2>/dev/null | tr -cs 'A-Za-z0-9' '-' | sed 's/-$//')-$SLUG"
./config.sh --unattended --replace \
  --url "$REPO_URL" \
  --token "$TOKEN" --name "$NAME" --labels johnny-mac --work _work
./svc.sh install
./svc.sh start
echo ""
echo "$REPO CI runner installed as \"$NAME\" (label johnny-mac). CI builds now run on this Mac while it is awake."
echo "Xcode used: $(xcode-select -p)"
