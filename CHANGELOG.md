# Changelog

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
