#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BASE="/Library/Application Support/GfxRollback"
GOLDEN="$BASE/golden"
PLIST="/Library/LaunchDaemons/com.local.gfx-watchdog.plist"

echo "[1/3] Installing gfx-watchdog LaunchDaemon..."
mkdir -p /usr/local/libexec "$BASE"
cp "$SCRIPT_DIR/gfx-watchdog.sh" /usr/local/libexec/gfx-watchdog.sh
chown root:wheel /usr/local/libexec/gfx-watchdog.sh
chmod 755 /usr/local/libexec/gfx-watchdog.sh

launchctl bootout system/com.local.gfx-watchdog 2>/dev/null || true
cp "$REPO_ROOT/config/com.local.gfx-watchdog.plist" "$PLIST"
chown root:wheel "$PLIST"
chmod 644 "$PLIST"
launchctl bootstrap system "$PLIST"

echo "[2/3] Creating golden snapshot of current working GPU + AuxKC stack..."
rm -rf "$GOLDEN"
mkdir -p "$GOLDEN/Extensions" "$GOLDEN/xemtl-dylibs"

cp -a /Library/GPUBundles/XeMTLDriver.bundle "$GOLDEN/XeMTLDriver.bundle"
for f in /Library/GPUBundles/xemtl/*.dylib; do
  [ -f "$f" ] || continue
  cp -a "$f" "$GOLDEN/xemtl-dylibs/"
done
for k in /Library/Extensions/XeGfx*.kext; do
  [ -d "$k" ] || continue
  cp -a "$k" "$GOLDEN/Extensions/"
done
cp -a /Library/KernelCollections/AuxiliaryKernelExtensions.kc "$GOLDEN/AuxiliaryKernelExtensions.kc"
if [ -d /private/var/db/KernelExtensionManagement/AuxKC/CurrentAuxKC ]; then
  cp -a /private/var/db/KernelExtensionManagement/AuxKC/CurrentAuxKC "$GOLDEN/CurrentAuxKC"
fi
chown -R root:wheel "$GOLDEN"

echo "[3/3] Snapshot summary:"
ls -la "$GOLDEN" "$GOLDEN/Extensions"
echo "Watchdog installed and golden snapshot saved! (Currently DISARMED until a new GPU build is deployed.)"
