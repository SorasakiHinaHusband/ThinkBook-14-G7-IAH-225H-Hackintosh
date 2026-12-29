#!/usr/bin/env bash
set -euo pipefail

BUILD="/Users/teto/.gemini/antigravity/scratch/XeGfx-S0ix-GT1"
NEW_XEGFX="$BUILD/gpu/xegfx/out/XeGfx.kext"
NEW_DISP="$BUILD/XeGfxDisplay/out/XeGfxDisplay.kext"
BASE="/Library/Application Support/GfxRollback"
GOLDEN="$BASE/golden"

if [ "$(id -u)" -ne 0 ]; then
  echo "ERROR: Please run with sudo."
  exit 1
fi

echo "[1/5] Refreshing golden snapshot of current working stack & watchdog..."
bash /Users/teto/.gemini/antigravity/scratch/GfxRollback/install-watchdog-and-snapshot.sh

install_kext() {
  local src="$1" dst="$2"
  rm -rf "$dst"
  ditto "$src" "$dst"
  chown -R root:wheel "$dst"
  chmod -R 755 "$dst"
  codesign --force --deep --sign - "$dst" >/dev/null
}

echo "[2/5] Installing new XeGfx.kext (S0ix 0039/0005/0008/0009/0040/0042 + GT1 0030/0045 + 4 blobs incl. mtl_dmc.bin)..."
install_kext "$NEW_XEGFX" /Library/Extensions/XeGfx.kext

echo "[3/5] Installing new XeGfxDisplay.kext (S0ix 0038 + B1 0002/0034 + 7d51 0043)..."
install_kext "$NEW_DISP" /Library/Extensions/XeGfxDisplay.kext

echo "[4/5] Rebuilding AuxiliaryKernelExtensions.kc (kmutil create -n aux --allow-missing-kdk)..."
if ! /usr/bin/kmutil create -n aux \
  --volume-root / \
  --allow-missing-kdk \
  --bundle-identifier org.watchthelight.XeGfx \
  --bundle-identifier org.watchthelight.XeGfxAccel \
  --bundle-identifier org.watchthelight.XeGfxDisplay \
  --bundle-identifier org.watchthelight.XeGfxAGDC \
  --bundle-identifier org.watchthelight.XeGfxIntelFB \
  -r /Library/Extensions \
  -B /System/Library/KernelCollections/BootKernelExtensions.kc \
  -S /System/Library/KernelCollections/SystemKernelExtensions.kc \
  -A /Library/KernelCollections/AuxiliaryKernelExtensions.kc; then
  echo "ERROR: kmutil failed! Restoring golden XeGfx.kext, XeGfxDisplay.kext & AuxiliaryKernelExtensions.kc..."
  rm -rf /Library/Extensions/XeGfx.kext /Library/Extensions/XeGfxDisplay.kext
  cp -a "$GOLDEN/Extensions/XeGfx.kext" /Library/Extensions/XeGfx.kext
  cp -a "$GOLDEN/Extensions/XeGfxDisplay.kext" /Library/Extensions/XeGfxDisplay.kext
  cp -a "$GOLDEN/AuxiliaryKernelExtensions.kc" /Library/KernelCollections/AuxiliaryKernelExtensions.kc
  rm -f "$BASE/armed"
  exit 1
fi

echo "[5/5] Arming 90s auto-rollback watchdog & keeping GT1 off for first S0ix boot..."
nvram xegfx-media-gt=%02%00%00%00
date -u +"%Y-%m-%dT%H:%M:%SZ deploy-s0ix-gt1" > "$BASE/armed"
chown root:wheel "$BASE/armed"
chmod 644 "$BASE/armed"
sync

echo ""
echo "=== DONE! Ready to reboot ==="
echo "Watchdog is ARMED (90s auto-rollback to golden snapshot if desktop fails)."
echo "Next steps after reboot:"
echo "  1) Confirm desktop loads normally & watchdog disarms (/var/log/gfx-watchdog.log)"
echo "  2) Test S0ix sleep: sudo pmset -a disablesleep 0 && pmset sleepnow"
echo "  3) Then test Media GT1 one-shot: sudo nvram xegfx-media-gt=%01%00%00%00 && sudo reboot"
