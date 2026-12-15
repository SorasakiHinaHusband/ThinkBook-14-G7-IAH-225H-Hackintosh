#!/usr/bin/env bash
set -u

BASE="/Library/Application Support/GfxRollback"
ARMED="$BASE/armed"
GOLDEN="$BASE/golden"
LOG="/var/log/gfx-watchdog.log"

log() {
  printf '%s [gfx-watchdog] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG"
}

if [ ! -f "$ARMED" ]; then
  exit 0
fi

log "Armed detected — starting 90s display health check..."

DEADLINE=$(( $(date +%s) + 90 ))
STABLE_COUNT=0
LAST_WS_PID=""

while [ "$(date +%s)" -lt "$DEADLINE" ]; do
  BOOT_OK="$(sysctl -n debug.xegfxaccel_boot 2>/dev/null || echo 0)"
  FLIPS="$(sysctl -n debug.xegfxaccel_iop_xe_flips 2>/dev/null || echo 0)"
  WS_PID="$(pgrep -x WindowServer 2>/dev/null | head -n 1 || echo "")"

  if [ "$BOOT_OK" = "2" ] && [ -n "$WS_PID" ] && [ "${FLIPS:-0}" -gt 0 ] 2>/dev/null; then
    if [ "$WS_PID" = "$LAST_WS_PID" ]; then
      STABLE_COUNT=$((STABLE_COUNT + 1))
    else
      LAST_WS_PID="$WS_PID"
      STABLE_COUNT=1
    fi
    log "Check ok: boot=$BOOT_OK ws_pid=$WS_PID flips=$FLIPS stable=$STABLE_COUNT/3"
    if [ "$STABLE_COUNT" -ge 3 ]; then
      rm -f "$ARMED"
      log "HEALTHY: display active and WindowServer stable. Watchdog disarmed."
      exit 0
    fi
  else
    STABLE_COUNT=0
    LAST_WS_PID=""
    log "Waiting: boot=$BOOT_OK ws_pid=${WS_PID:-none} flips=${FLIPS:-0}"
  fi
  sleep 3
done

log "TIMEOUT (90s): display failed to come up! Triggering automatic rollback from $GOLDEN..."
rm -f "$ARMED"

if [ ! -d "$GOLDEN" ]; then
  log "ERROR: golden backup directory missing at $GOLDEN — cannot rollback!"
  exit 1
fi

# 1. Restore XeMTLDriver.bundle
if [ -d "$GOLDEN/XeMTLDriver.bundle" ]; then
  rm -rf /Library/GPUBundles/XeMTLDriver.bundle
  cp -a "$GOLDEN/XeMTLDriver.bundle" /Library/GPUBundles/XeMTLDriver.bundle
  chown -R root:wheel /Library/GPUBundles/XeMTLDriver.bundle
  log "Restored /Library/GPUBundles/XeMTLDriver.bundle"
fi

# 2. Restore xemtl runtime dylibs if backed up
if [ -d "$GOLDEN/xemtl-dylibs" ]; then
  for f in "$GOLDEN/xemtl-dylibs"/*.dylib; do
    [ -f "$f" ] || continue
    cp -a "$f" "/Library/GPUBundles/xemtl/$(basename "$f")"
    chown root:wheel "/Library/GPUBundles/xemtl/$(basename "$f")"
  done
  log "Restored /Library/GPUBundles/xemtl/*.dylib"
fi

# 3. Restore XeGfx*.kext
if [ -d "$GOLDEN/Extensions" ]; then
  for k in "$GOLDEN/Extensions"/XeGfx*.kext; do
    [ -d "$k" ] || continue
    dst="/Library/Extensions/$(basename "$k")"
    rm -rf "$dst"
    cp -a "$k" "$dst"
    chown -R root:wheel "$dst"
  done
  log "Restored /Library/Extensions/XeGfx*.kext"
fi

# 4. Restore AuxKC and CurrentAuxKC metadata
if [ -f "$GOLDEN/AuxiliaryKernelExtensions.kc" ]; then
  cp -a "$GOLDEN/AuxiliaryKernelExtensions.kc" /Library/KernelCollections/AuxiliaryKernelExtensions.kc
  chown root:wheel /Library/KernelCollections/AuxiliaryKernelExtensions.kc
  log "Restored /Library/KernelCollections/AuxiliaryKernelExtensions.kc"
fi

if [ -d "$GOLDEN/CurrentAuxKC" ]; then
  rm -rf /private/var/db/KernelExtensionManagement/AuxKC/CurrentAuxKC
  cp -a "$GOLDEN/CurrentAuxKC" /private/var/db/KernelExtensionManagement/AuxKC/CurrentAuxKC
  chown -R root:wheel /private/var/db/KernelExtensionManagement/AuxKC/CurrentAuxKC
  log "Restored CurrentAuxKC metadata"
fi

log "ROLLBACK COMPLETE — rebooting system now."
sync
/sbin/reboot
