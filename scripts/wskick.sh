#!/bin/sh
LOG="/tmp/wskick.log"
{
echo "=== [$(date)] wskick start ==="
READY=0
for i in $(seq 1 90); do
    st=$(/usr/sbin/sysctl -n debug.xegfxaccel_boot 2>/dev/null || echo 0)
    if [ "$st" = "2" ]; then
        READY=1
        break
    fi
    sleep 1
done
echo "boot_state=$st ready=$READY accelfb=$(/usr/sbin/sysctl -n debug.xegfxaccelfb 2>/dev/null) iop=$(/usr/sbin/sysctl -n debug.xegfxaccel_iop 2>/dev/null) iop_ok=$(/usr/sbin/sysctl -n debug.xegfxaccel_iop_ok 2>/dev/null)"
if [ "$READY" = "1" ]; then
    sleep 2
    ok=$(/usr/sbin/sysctl -n debug.xegfxaccel_iop_ok 2>/dev/null || echo 0)
    if [ "$ok" = "0" ]; then
        echo ">> iop_ok=0 after READY -> kickstarting WindowServer once..."
        /bin/launchctl kickstart -k system/com.apple.WindowServer 2>&1 || true
        sleep 10
        echo ">> after kickstart: ws_pid=$(pgrep -x WindowServer | tr '\n' ' ') iop_ok=$(/usr/sbin/sysctl -n debug.xegfxaccel_iop_ok 2>/dev/null) xe_flips=$(/usr/sbin/sysctl -n debug.xegfxaccel_iop_xe_flips 2>/dev/null)"
    fi
fi
echo "=== [$(date)] wskick done ==="
} > "$LOG" 2>&1
[ -d /Volumes/OC_TAHOE ] && cp -f "$LOG" /Volumes/OC_TAHOE/wskick.log 2>/dev/null || true
