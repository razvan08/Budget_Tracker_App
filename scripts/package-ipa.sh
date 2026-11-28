#!/usr/bin/env bash
# Împachetează un .xcarchive nesemnat într-un .ipa pentru SideStore.
# Aplică entitlements (App Group) cu `ldid -S` ca SideStore să le vadă și să le înregistreze la semnare.
# Usage: scripts/package-ipa.sh <archive> <output.ipa>
set -euo pipefail
ARCHIVE="$1"; OUT="$2"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ARCHIVE/Products/Applications/Budget.app"
[[ -d "$APP" ]] || { echo "Nu găsesc $APP"; exit 1; }

STAGE="$(mktemp -d)"
mkdir -p "$STAGE/Payload"
cp -R "$APP" "$STAGE/Payload/"
APP_COPY="$STAGE/Payload/Budget.app"

sign() { # <bundle> <entitlements>
  local bundle="$1" ent="$2" exe
  exe="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$bundle/Info.plist")"
  ldid -S"$ent" "$bundle/$exe"
  echo "== entitlements $bundle/$exe"; ldid -e "$bundle/$exe"
  ldid -e "$bundle/$exe" | grep -q "application-groups" || { echo "Lipsesc entitlements în $bundle"; exit 1; }
}

# Extensiile întâi, apoi aplicația.
for appex in "$APP_COPY"/PlugIns/*.appex; do
  [[ -e "$appex" ]] || continue
  sign "$appex" "$ROOT/Widgets/Supporting/BudgetWidgets.entitlements"
done
# Framework-urile nu au nevoie de entitlements, dar trebuie să aibă o semnătură ad-hoc validă.
for fw in "$APP_COPY"/Frameworks/*.framework; do
  [[ -e "$fw" ]] || continue
  exe="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$fw/Info.plist")"
  ldid -S "$fw/$exe"
done
sign "$APP_COPY" "$ROOT/App/Supporting/Budget.entitlements"

mkdir -p "$(dirname "$OUT")"
OUT_ABS="$(cd "$(dirname "$OUT")" && pwd)/$(basename "$OUT")"
rm -f "$OUT_ABS"
(cd "$STAGE" && zip -qry "$OUT_ABS" Payload)
rm -rf "$STAGE"
ls -lh "$OUT_ABS"
