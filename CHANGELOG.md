# Changelog

## v2026.12.30 (`ThinkBook Monitor v2.0` Control Center UI + Native `BOE0D32` HiDPI Override)

### Added
- **Redesigned `ThinkBookPerf` → `ThinkBook Monitor v2.0` (`tools/ThinkBookPerf/main.swift`)**:
  - Rebuilt UI using SwiftUI + AppKit `NSPopover` in macOS Control Center frosted-glass card style (zero third-party dependencies).
  - 2×2 quick control tiles: passwordless `120 Hz ↔ 60 Hz` toggle, `S0ix` lid-close sleep toggle (`disablesleep 0/1`), `caffeinate` Keep Awake toggle, and LaunchAgent auto-start toggle.
  - Battery & Power card with live percentage, smoothed wattage badge (`-W` / `+W` / `AC`), health %, cycle count, and gradient progress bar.
  - Performance & Arc 130T card with live CPU %, GPU clock (`act/min/max MHz`), live flip FPS, `RC6` badge, and live `S0ix` cycle/pm_ok telemetry.
  - Segmented pill controls for Turbo / Balanced / Eco presets and `debug.xegfx_gt_min` (`800 / 1400 / 2200 MHz`).
- **Native macOS HiDPI Display Override for `BOE0D32` (`config/DisplayProductID-d32`)**:
  - Unlocks crisp 16:10 true HiDPI @ 120 Hz modes (`1680×1050`, `1728×1080`, `1920×1200`, `2048×1280`) via native `/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-9e5/DisplayProductID-d32` without needing BetterDisplay Pro.

### Notes
- **Long overnight S0ix sleep**: Short-to-medium S0ix lid-close sleep works cleanly; after ~10 h overnight sleep, `WindowServer` may occasionally hit `SIGABRT` ~3 s after lid-open wake (pending upstream `XeGfxAccel` 15 s wake-grace latch hardening). Keep `!WindowServer` as the first rule in `/Library/GPUBundles/xemtl-allow.txt`.

## v2026.12.29 (S0ix Lid-Close Sleep Verified + Spotlight/Settings Yellow Icon Fix)

### Added
- **S0ix Lid-Close Sleep & Wake verified on `225H / R6CN27WW / 26.7.3`**:
  - Built `XeGfx.kext` (UUID `AEA61EE8`) with upstream `0039` + `0005` + `0008` + `0009` + `0040` (`drm-kmod` `intel_gt_pm.c`) + `0042` + `0030`/`0045` and all 4 firmware blobs including `mtl_dmc.bin`.
  - Built `XeGfxDisplay.kext` with `0038` + `0002` + `0034` + `0043`.
  - Verified full `Clamshell Sleep` → `DarkWake` → `Maintenance Sleep` → `ECWK/Lid Open` wake with `mode=3 / cycle=1 / pm_ok=1 / pm_fail=0 / d_susp=3 (D3hot) -> d_res=0 / wedged=0`.
- **Deployment script (`scripts/deploy-s0ix-gt1.sh`)**: Safe AuxKC deployment with refreshed golden snapshot and 90 s auto-rollback watchdog.

### Fixed
- **App Launcher Calendar & System Settings Family icons turning yellow**: Added `-Spotlight` and `-System Settings` to `config/xemtl-allow.txt` (keeping `!WindowServer` first so frosted glass remains GPU-accelerated).

### Tested / Known Boundaries
- **Media GT1 (`0030` + `0045`)**: Re-tested with all 4 blobs (`mtl_guc_70.bin`, `mtl_dmc.bin`, `mtl_huc_gsc.bin`, `mtl_gsc_1.bin`) and stock `intel_gt.c`/`intel_guc_slpc.c` excluded; `xegfx-media-gt=1` still triggers `WindowServer` crashes on `225H / 26.7.3`, confirming the upstream-suspected 225H/26.7.3 cache-flush edge case. Kept GT0-only (`xegfx-media-gt=%02%00%00%00`).

## v2026.12.17 (Auto Electron/CEF Flicker Immunity + Wildcard Allow-List + `ThinkBookPerf` Menu Bar Tool)

### Added
- **Native macOS menu bar performance & control utility (`tools/ThinkBookPerf/`)**:
  - Pure Swift + AppKit (`~129 KB`, zero third-party dependencies) displaying live CPU %, Intel Arc 130T GPU clock (`act/req/min/max` + live flip FPS), smoothed battery discharge wattage / AC passthrough status, and refresh rate.
  - One-click Turbo / Balanced / Eco presets, direct `debug.xegfx_gt_min` (`800 / 1400 / 2200 MHz`) control, passwordless `120 Hz ↔ 60 Hz` switching, `disablesleep` guard toggle, and LaunchAgent auto-start.
- **Automatic Electron / CEF anti-flicker & wildcard allow-list (`patches/xemtl-wildcard-and-electron-autofix.patch`)**:
  - Added POSIX `fnmatch` wildcard matching to `XeMTLDevice.m` allow-list parser (`config/xemtl-allow.txt`) and automatic detection of `Electron Framework.framework` / `Chromium Embedded Framework.framework` (overrideable via `XEMTL_ALLOW_ELECTRON=1`).
  - Explicitly keeps real Chromium browsers (`Chrome` / `Edge` / `Brave` / `Arc`), `WindowServer`, and native apps fully GPU-accelerated while automatically preventing cross-process `IOSurface` flicker on all current and future Electron/CEF apps without manual per-app configuration.
- **Privacy permission helper (`scripts/grant-tcc.sh`)**:
  - Added one-command `TCC.db` helper (`mic` / `cam` / `screen` / `all`) to grant permissions to remote-desktop & chat apps when `amfi_get_out_of_my_way=0x1` suppresses macOS TCC prompt dialogs.

### Known Issues
- **WPS Office for Mac (`QtOpenGLKso`)**: Renders content via Apple OpenGL-over-Metal (`NVMTLGL` bridge) and currently shows shadow/mask artifacts on cards/widgets; use Microsoft Office for Mac, Pages, or LibreOffice as workaround.

### Fixed
- Rebuilt `XeMTLDriver` with pure full `0036` (`-O2`, without uncoupled `0026` offscreen changes) to eliminate card/window washout while keeping popup/HUD Tile4 corruption fixed.

## v2026.12.16 (SDHC Reader + YogaSMC + Full `XeMTLDriver` `0036`)

### Added
- **BayHub O2Micro SDHC reader (`1217:8621`)**:
  - Added `EFI/OC/Kexts/CtlnaSDXC.kext` (v1.9.0) and `DeviceProperties` entry `PciRoot(0x0)/Pci(0x1C,0x1)/Pci(0x0,0x0)` with `compatible = pci14e4,16bc`; enabled in `EFI/OC/config.plist`.
  - Verified SD card detection and read on macOS Tahoe `26.7.3 (25G342)`.
- **Lenovo IdeaVPC (`VPC2004`) battery/thermal control**:
  - Added `EFI/OC/Kexts/YogaSMC.kext` (v1.5.3) and enabled it after `ECEnabler.kext`; verified it loads on `26.7.3`. Use the YogaSMC menu-bar app for the 80% charge limit and performance modes.
- **Archived `0036` patch (adapted for the `0026` base)**: Added `patches/0036-xemtl-tile4-scanout-id-guard-and-retire-order.patch`; the `nvmtl_cmd_retire` / `nvmtl_keep_verdict` ordering hunks are already present in `0026` and are omitted so the patch applies cleanly after `0026`.
- Documented the BE200/AWDL Sidecar limitation and Photos crash workaround in `README.md`.

### Fixed
- **Partial-window corruption (volume HUD, bilibili popups, WeChat/QQ single windows)**:
  - Applied the full `0036` patch on top of the `0026` `-O2` build: Tile4/CCS state is keyed by `(IOSurfaceID, w, h, row)`, `nvmtl_roots_has_tile4()` protects read-only wrappers, and `nvmtl_cmd_retire()` hoists `nvmtl_keep_verdict`.
  - Verified normal rendering on `26.7.3`.
- **App-list text clipping**:
  - Root-caused to the `0026` `initStandin` reuse pool without the matching `Mesa ANV 0027`; verified that `touch /private/tmp/xemtl-no-standin-pool` removes the clipping. Permanent compile-time disable is tracked in the README TODO.

### Known Issues
- Photos (`NeutrinoCore` / `IOSurface` assertion) still crashes; `-Photos` in `/Library/GPUBundles/xemtl-allow.txt` is an unverified workaround.
- Sidecar / AirDrop / Handoff remain unavailable because AirportItlwm does not implement AWDL (no `awdl0`).
- S0ix sleep/wake still requires an upstream `xg_i915_pm.c`.

## v2026.12.15.2 (Built-in PDM Microphone `ArlDmic` + `XeMTLDriver` `0026 -O2` + 90s Auto-Rollback Watchdog)

### Added
- **Built-in PDM digital microphone array (`ArlDmic v1.0.0`, full-duplex)**:
  - Added compiled `ArlDmic.kext` to `EFI/OC/Kexts/` and enabled it in `EFI/OC/config.plist` immediately after `SimpleHDA.kext` (`MinKernel=25.0.0`, supports `-arldmicoff` kill-switch).
  - Verified full-duplex capture (`Internal Microphone (DMIC)`) alongside ALC257 speaker playback on macOS Tahoe `26.7.3 (25G342)` with Intel production-signed SOF IPC4 firmware (`sof-bin v2026.09.2`).
- **90-second boot auto-rollback watchdog (`com.local.gfx-watchdog`)**:
  - Added `scripts/gfx-watchdog.sh`, `scripts/install-watchdog-and-snapshot.sh`, and `config/com.local.gfx-watchdog.plist`.
  - Automatically backs up golden `XeMTLDriver.bundle`, `xemtl/*.dylib`, `XeGfx*.kext`, and `AuxiliaryKernelExtensions.kc` before graphics updates and rolls back + reboots if display flips fail to stabilize within 90 s.
- **Archived verified `0026` patch**: Added `patches/0026-xemtl-stagemgr-60fps-ccs-standin-pool-and-zero-arc.patch`.

### Improved
- **`XeMTLDriver` rendering throughput (`0026` + `-O2` build)**:
  - Ported offscreen `CCS_E`, `initStandin` pooling, `VkFramebuffer` caching, lock/ARC hot-path reductions and switched compiler optimization to `-O2`.
  - Verified live `sysctl` improvements on `26.7.3`: average buffers per execbuf dropped **`296.7 -> 154.7` (`-47.9%`)**, max GPU surface sync wait dropped **`58.1 ms -> 44.4 ms` (`-23.6%`)**, max mark wait dropped **`61.2 ms -> 47.8 ms` (`-21.8%`)**.

## v2026.12.15 (macOS Tahoe 26.0 / 25A354 & 26.7.3 / 25G342 Dual-Version Support)

### Added
- **macOS Tahoe 26.7.3 (`25G342`) full support & dual-boot EFI**:
  - Added `AirportItlwm-Tahoe-BE200.kext` (`FIX31-20261109`) alongside `25A354`'s `AirportItlwm.kext` in `EFI/OC/Kexts/`, automatically switching by Darwin kernel version in `config.plist` (`25.0.0`–`25.3.99` for `26.0`, `25.4.0`–`25.99.99` for `26.4+` / `26.7.3`).
  - Verified full ABI compatibility of all 5 `XeGfx` kexts (`453/453` kernel symbols matched) and `XeMTLDriver` on `26.7.3 (25G342)` with native 3K `3072×1920 @ 120 Hz`, Metal acceleration, Wi-Fi 7, Bluetooth, and Audio.
  - Included `scripts/wskick.sh` and `config/com.local.wskick.plist` (`WindowServer` kickstart LaunchDaemon) and updated `config/xemtl-allow.txt` (`-iconservicesagent`, `-iconservicesd`, `*`).

### Improved
- **120 Hz desktop smoothness (`XeMTLDriver` `sha 8db1770da85d`)**: Tightened `WindowServer` non-scanout / `IOSurface` completion wait latency to `0.15 ms` with 100% scheduled completion, keeping both full-scene screenshots and 120 Hz UI animations fluid.

## v2026.12.14.2 (macOS Tahoe 26.0 / 25A354)

### Fixed
- **Pure-desktop & third-party app screenshots (WeChat, QQ, ScreenCaptureKit, `CGWindowListCreateImage`)**: Fixed `XeMTLDriver` (`NVMTLObjects.m` `commitAndWaitUntilSubmitted`) skipping `[self waitUntilCompleted]` when `nvmtl_ws_kernel_waits()` is enabled for WindowServer command buffers writing exclusively to non-scanout `IOSurface`s (`has_non_scanout_surf && !has_scanout_surf`), eliminating blank/transparent/half-rendered screenshots while keeping normal display composites 100% asynchronous.
- **QQ (Electron/Chromium) & video player control flickering**:
  - `0022` (`XeGfxAccel.kext` `nvrm-accel.cpp`): Enabled `sel=11` zero-copy `IOSurface` GEM tickets for non-WindowServer client apps.
  - `0021` (`XeGfx.kext` `xg_i915_map.c` & `i915_gem_execbuffer.c`): Added kernel-level cross-process `IOSurface` implicit GPU fencing (`xg_surf_sync_exec_eb`) via `i915_sw_fence_await_dma_fence` (zero HW semaphores, cycle-free).
  - `0023` (`XeMTLDriver` `NVMTLEventSync.m` & `NVMTLObjects.h`): Added `XEMTL_FLUSH_APP_SURFACE` to enqueue `EXECBUFFER2` synchronously on client `IOSurface` commits before returning to CoreAnimation.
- **UI scrolling & list smoothness**: Ported `0024` (`XeMTLDriver` `nvmtl_vk.c` descriptor set hash cache + dynamic SSBO), increasing descriptor set reuse from ~36% to ~92% and cutting descriptor writes by ~94%.

### Known Issues
- Built-in PDM digital microphone array (`ArlDmic`) not yet integrated; "Hey Siri" hands-free trigger unsupported without Apple T2.
- S0ix sleep/wake not yet supported on `XeGfx 5a19a73` baseline.

## v2026.12.14 (macOS Tahoe 26.0 / 25A354)

### Fixed
- **Random `pmap_recycle_page` kernel panics (`0x180003000`–`0x180028000`)**: Added `LegionCbmrFix.efi` (`WTLLegionCbmrFix v1.0.0`) to `EFI/OC/Drivers/` and enabled it in `config.plist`; verified `cbmr found and unloaded` and `0x180000000` (41 pages / 164 KiB) reserved on boot.
- **Idle black-screen freeze**: Disabled unsafe idle/display sleep via `pmset` (`XeGfx 5a19a73` has no S0ix suspend/resume handler).
- **120 Hz reverting to 60 Hz on `BOE0D32` (`NS145F8M-N62`)**: Patched `xg_display_hook.c` (`xg_kms_set_mode`) to only enable DSC above 60 Hz when the sink actually advertises DSC support. Verified `3072×1920` (HiDPI `1536×960`) `@ 120.00 Hz`.
- **Desktop smoothness & shader stutter**:
  - Updated `ResizeAppleGpuBars` to `-1` and removed conflicting `amfi=0x80` in `config.plist`.
  - Wired `xegfx.irqoff_check` and `xegfx.spin_panic` boot-arg parsing in `xg_kext.cpp`.
  - Ported sandbox shader disk cache (`0017`), `NVMTL_HC_SLOTS=512` with LRU eviction (`0023`), and `nvmtl_keep_verdict` retire ordering (`0036`) to `XeMTLDriver`.
- **Solid-yellow third-party app icons**: Excluded `-iconservicesagent` in `/Library/GPUBundles/xemtl-allow.txt`.
- **Built-in macOS screenshots (`Cmd+Shift+4`)**: Enabled `/Library/GPUBundles/.xemtl-no-pageoff` and kept `replayd` allowed in `xemtl-allow.txt`.

### Known Issues
- Third-party app screenshots (WeChat, QQ) still show blank/white screen.
- Built-in PDM digital microphone array (`ArlDmic`) not yet integrated; "Hey Siri" hands-free trigger unsupported without Apple T2.
- S0ix sleep/wake not yet supported on `XeGfx 5a19a73` baseline.
