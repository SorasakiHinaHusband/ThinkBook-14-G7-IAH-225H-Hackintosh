#!/usr/bin/env bash
# ThinkBook 14 G7+ IAH (21TK / Ultra 5 225H) — XeGfx + XeMTLDriver Installer (macOS Tahoe 26.0 / 26.7.3)
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Please run with sudo: sudo $0 [pkg_dir]"
  exit 1
fi

PKG_DIR="${1:-$(cd "$(dirname "$0")" && pwd)}"

echo "==> 1. Installing patched XeGfx.kext & XeGfxAccel.kext to /Library/Extensions/"
for kext in XeGfx.kext XeGfxAccel.kext; do
  if [[ -d "$PKG_DIR/$kext" ]]; then
    rm -rf "/Library/Extensions/$kext"
    cp -R "$PKG_DIR/$kext" "/Library/Extensions/$kext"
    chown -R root:wheel "/Library/Extensions/$kext"
    chmod -R 755 "/Library/Extensions/$kext"
    codesign --force --deep --sign - "/Library/Extensions/$kext"
  else
    echo "WARNING: $PKG_DIR/$kext not found, skipping kext copy."
  fi
done

echo "==> 2. Installing patched XeMTLDriver binary"
if [[ -f "$PKG_DIR/XeMTLDriver" && -d /Library/GPUBundles/XeMTLDriver.bundle ]]; then
  cp -f "$PKG_DIR/XeMTLDriver" /Library/GPUBundles/XeMTLDriver.bundle/Contents/MacOS/XeMTLDriver
  chown root:wheel /Library/GPUBundles/XeMTLDriver.bundle/Contents/MacOS/XeMTLDriver
  chmod 755 /Library/GPUBundles/XeMTLDriver.bundle/Contents/MacOS/XeMTLDriver
  codesign --force --deep --sign - /Library/GPUBundles/XeMTLDriver.bundle
else
  echo "WARNING: XeMTLDriver binary or /Library/GPUBundles/XeMTLDriver.bundle not found, skipping."
fi

echo "==> 3. Configuring XeMTL allow-list & screenshot page-off fix"
if [[ -f "$PKG_DIR/xemtl-allow.txt" ]]; then
  cp -f "$PKG_DIR/xemtl-allow.txt" /Library/GPUBundles/xemtl-allow.txt
else
  printf "# ArrowWhatever XeMTL allow-list\n-iconservicesagent\n-iconservicesd\n*\n" > /Library/GPUBundles/xemtl-allow.txt
fi
chmod 644 /Library/GPUBundles/xemtl-allow.txt
touch /Library/GPUBundles/.xemtl-no-pageoff
rm -f /Library/GPUBundles/.xemtl-pageoff-lazy

echo "==> 4. Installing WindowServer kickstart LaunchDaemon (for macOS 26.0 / 26.7.3)"
if [[ -f "$PKG_DIR/wskick.sh" && -f "$PKG_DIR/com.local.wskick.plist" ]]; then
  mkdir -p /usr/local/xegfx
  cp -f "$PKG_DIR/wskick.sh" /usr/local/xegfx/wskick.sh
  chown root:wheel /usr/local/xegfx/wskick.sh
  chmod 755 /usr/local/xegfx/wskick.sh
  cp -f "$PKG_DIR/com.local.wskick.plist" /Library/LaunchDaemons/com.local.wskick.plist
  chown root:wheel /Library/LaunchDaemons/com.local.wskick.plist
  chmod 644 /Library/LaunchDaemons/com.local.wskick.plist
fi

echo "==> 5. Disabling unsafe idle sleep (XeGfx 5a19a73 lacks S0ix suspend/resume)"
pmset -a sleep 0 displaysleep 0 standby 0 autopoweroff 0 powernap 0 hibernatemode 0 disksleep 0 tcpkeepalive 0 proximitywake 0

echo "==> 6. Rebuilding AuxiliaryKernelExtensions.kc (without requiring KDK)"
/usr/bin/kmutil create -n aux \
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
  -A /Library/KernelCollections/AuxiliaryKernelExtensions.kc

echo "==> Done! Please reboot to apply changes."
