#!/usr/bin/env bash
# Instalează XcodeGen în CI fără Homebrew (brew pică uneori pe imaginea macOS cu
# „Homebrew's files could not be checked inside the macOS sandbox").
#
# Pași:
#   1. descarcă release-ul oficial pinned (xcodegen.zip) cu retry;
#   2. dezarhivează în $RUNNER_TEMP (sau un dir temporar) — păstrăm structura
#      zip-ului (bin/ + share/), pentru că binarul își caută SettingPresets în ../share;
#   3. verifică că binarul rulează (`xcodegen --version`);
#   4. adaugă bin/ la $GITHUB_PATH (și la PATH-ul curent);
#   5. fallback: dacă ceva de mai sus eșuează -> `brew install xcodegen`.
#
# SHA-256: pentru versiunea implicită (2.44.1) checksum-ul e pinned mai jos (calculat
# pe xcodegen.zip descărcat din release-ul oficial). Pentru altă versiune setează
# XCODEGEN_VERSION + XCODEGEN_SHA256.
set -uo pipefail

VERSION="${XCODEGEN_VERSION:-2.44.1}"
if [ "$VERSION" = "2.44.1" ]; then
  XCODEGEN_SHA256="${XCODEGEN_SHA256:-a2e905fb68446e9bb4008cdfe2e13e3f176d0cbcca828b71770f8e53fca91b73}"
fi
URL="https://github.com/yonaskolb/XcodeGen/releases/download/${VERSION}/xcodegen.zip"
BASE="${RUNNER_TEMP:-$(mktemp -d)}"
DEST="$BASE/xcodegen-$VERSION"

download_install() {
  rm -rf "$DEST"; mkdir -p "$DEST" || return 1
  curl -fsSL --retry 3 --retry-delay 2 --retry-all-errors -o "$DEST/xcodegen.zip" "$URL" || return 1
  if [ -n "${XCODEGEN_SHA256:-}" ]; then
    echo "${XCODEGEN_SHA256}  $DEST/xcodegen.zip" | shasum -a 256 -c - || return 1
  fi
  unzip -q -o "$DEST/xcodegen.zip" -d "$DEST" || return 1
  local bin="$DEST/xcodegen/bin"
  [ -x "$bin/xcodegen" ] || chmod +x "$bin/xcodegen" 2>/dev/null || return 1
  # Binarul descărcat poate purta atributul de carantină; nu e fatal dacă lipsește.
  xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true
  "$bin/xcodegen" --version || return 1
  export PATH="$bin:$PATH"
  [ -n "${GITHUB_PATH:-}" ] && echo "$bin" >> "$GITHUB_PATH"
  return 0
}

if download_install; then
  echo "XcodeGen $VERSION instalat din release oficial."
  exit 0
fi

echo "::warning::Descărcarea XcodeGen $VERSION a eșuat; fallback la Homebrew."
HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_CLEANUP=1 brew install xcodegen
xcodegen --version
