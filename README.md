# ThinkBook 14 G7+ IAH (`21TK` / Core Ultra 5 225H) — macOS Tahoe 26.0 / 26.7.3 Hackintosh

基于 OpenCore 1.0.8 + `WTLIntelGfx` (`XeGfx` / `XeMTLDriver`) 的 **Lenovo ThinkBook 14 G7+ IAH（`21TK`，Core Ultra 5 225H / Intel Arc 130T / BOE `BOE0D32` 3K 120 Hz）** 黑苹果配置与驱动修复仓库，支持 **macOS Tahoe 26.0 (`25A354`)** 与 **macOS Tahoe 26.7.3 (`25G342`)** 双版本自动兼容。

> [!WARNING]
> - 仓库中的 `EFI/OC/config.plist` 已对 SMBIOS 三码（`SystemSerialNumber`、`MLB`、`SystemUUID`、`ROM`）脱敏，使用前请用 GenSMBIOS 生成你自己的 `MacBookPro16,2` 三码。
> - **跨版本升级或全新安装 macOS 26.7.3 (`25G342`) 时**：需先部署 `XeGfx` 全家桶、`/private/var/db/KernelExtensionManagement/AuxKC/CurrentAuxKC/` 授权记录、`com.local.wskick.plist` 并通过 `kmutil create -n aux --allow-missing-kdk` 重建 `AuxiliaryKernelExtensions.kc`（详见下方《macOS 26.7.3 适配要点》）。

---

## 硬件配置基线

| 组件 | 型号 / 规格 |
| :--- | :--- |
| 机型 / BIOS | Lenovo ThinkBook 14 G7+ IAH (`21TK`), BIOS `R6CN27WW` |
| CPU | Intel Core Ultra 5 225H (Arrow Lake-H, 4P + 8E + 2LPE, 14 核) |
| 核显 | Intel Arc 130T (`8086:7D51`, rev `0x03`) |
| 屏幕面板 | 京东方 `BOE0D32` (`NS145F8M-N62`), `3072×1920 @ 60/120 Hz` (非 DSC, 4-lane HBR3) |
| 无线 / 蓝牙 | Intel BE200 Wi-Fi 7 (`8086:272B`) + Bluetooth (`8087:0036`)（`26.0` / `26.4+` 双版本 `AirportItlwm` 自动切换） |
| 声卡 / 扬声器 | Realtek ALC257 (`alcid=18`, 机身底部 2×2W 立体声扬声器) |
| 触控板 | ELAN `ACPI\ELAN06FA` (I2C 轮询 `-vi2c-force-polling`) |
| 系统 / 引导 | macOS Tahoe 26.0 (`25A354`) & 26.7.3 (`25G342`), OpenCore 1.0.8 (`MacBookPro16,2`) |

---

## 功能状态总览

### 已修复 / 正常工作
- **随机内核崩溃 (`pmap_recycle_page: page 0x1800XXXXX is referenced`)**：引入 `WTLLegionCbmrFix` (`LegionCbmrFix.efi`)，开机前自动卸载联想 BIOS 驻留于 `0x180000000`（41 页 / 164 KiB）的微软云恢复驱动 `cbmr_driver.efi` 并保留该内存区间，彻底根治高频随机死机重启。
- **静置黑屏卡死**：通过 `pmset` 禁用不安全空闲睡眠/息屏（当前 `XeGfx 5a19a73` 源码基线未包含 S0ix 挂起恢复处理）。
- **原生 3K 120 Hz 刷新率切换**：修复 `xg_display_hook.c` 中 `xg_kms_set_mode` 超过 60 Hz 时无条件强制开启 DSC 的问题，针对无 DSC 的 `BOE0D32` 面板改为先检测 `drm_dp_sink_supports_dsc`，解决切换 120 Hz 自动回弹 60 Hz 问题，实测 `3072×1920`（HiDPI `1536×960`）`@ 120.00 Hz` 稳定运行。
- **核显硬件加速与流畅度优化**：
  - `OpenCore` 设置 `ResizeAppleGpuBars = -1` 并清理冲突的 `amfi=0x80`。
  - `XeGfx.kext` 接入 `xegfx.irqoff_check=0` / `xegfx.spin_panic` 启动参数，消除 20 ms 调试定时唤醒。
  - `XeMTLDriver` 移植补丁 `0017`（沙盒着色器磁盘缓存 + 原子 `.tmp + rename` 落盘）、`0023`（`NVMTL_HC_SLOTS` 扩容 `96 -> 512` + LRU 驱逐 + 客户端 `IOSurface` 提交即时刷入内核 `XEMTL_FLUSH_APP_SURFACE`）、`0024`（描述符集哈希缓存 + 动态 SSBO，描述符集复用率从 ~36% 提升至 ~92%，描述符写入减少 ~94%）、`0026`（`WindowServer` 私有离屏 `CCS_E`、`initStandin` 复用池、`VkFramebuffer` 缓存、热路径去锁与 ARC 瘦身，配合 `-O2` 编译实测单次 execbuf buffer 数 `296.7 -> 154.7` **`-47.9%`**、最大 GPU 同步等待峰值 `58.1 -> 44.4 ms` **`-23.6%`**、最大 Mark 等待峰值 `61.2 -> 47.8 ms` **`-21.8%`**）、`0036`（`nvmtl_cmd_retire` 提前 `nvmtl_keep_verdict`）与 `0037`（客户端分级显存池）。
- **机身内置 PDM 阵列麦克风 (`ArlDmic v1.0.0` 全双工)**：集成 `ArlDmic.kext`（`EFI/OC/Kexts/`，排在 `SimpleHDA.kext` 之后，`MinKernel=25.0.0`，支持 `-arldmicoff` 紧急禁用）+ `arldmicd`（Intel 官方签名 SOF IPC4 固件 `sof-bin v2026.09.2` + 动态 `SD10` 扬声器直通桥接）+ `ArlDmic.driver` CoreAudio HAL 插件，在 macOS Tahoe `26.7.3` 上已实测全双工录音与扬声器同时播放正常。
- **90 秒自动回滚看门狗 (`com.local.gfx-watchdog`)**：新增 `scripts/gfx-watchdog.sh`、`scripts/install-watchdog-and-snapshot.sh` 与 `config/com.local.gfx-watchdog.plist`，替换图形组件前自动备份黄金套件（`XeMTLDriver.bundle`、`XeGfx*.kext`、`AuxiliaryKernelExtensions.kc`），重启 90 秒内未检测到画面输出（`debug.xegfxaccel_iop_xe_flips > 0` 且 `WindowServer` 稳定）则自动回滚并重启。
- **QQ（Electron/Chromium）与视频控件闪烁**：配套合入 `0022`（`XeGfxAccel.kext` 允许非 WindowServer 客户端使用零拷贝 `IOSurface` GEM Ticket）+ `0021`（`XeGfx.kext` 内核级跨进程 `IOSurface` 隐式 GPU 围栏 `xg_surf_sync_exec_eb`）+ `0023`（`XEMTL_FLUSH_APP_SURFACE`），彻底消除跨进程竞态导致的画面疯狂闪烁。
- **第三方应用图标纯黄色异常**：在 `/Library/GPUBundles/xemtl-allow.txt` 中排除 `-iconservicesagent`，恢复 Tahoe Liquid Glass 图标正常渲染。
- **全场景截屏正常（系统原生 `Cmd+Shift+4`、纯桌面、微信、QQ 等第三方截屏）**：
  - 启用 `/Library/GPUBundles/.xemtl-no-pageoff` 并保留 `replayd` 在 `xemtl-allow.txt` 中正常使用 GPU。
  - 修复 `XeMTLDriver`（`NVMTLObjects.m` `commitAndWaitUntilSubmitted`）：当 `WindowServer` 命令缓冲区**仅写入非 scanout `IOSurface`**（截屏/离屏捕获）时等待 GPU 完成，而正常显示合成帧继续保持 `nvmtl_ws_kernel_waits()` 异步路径，彻底解决纯桌面/微信/QQ 截屏白屏与半截画面问题。
- **基础硬件**：BE200 Wi-Fi 7（`EFI/OC/config.plist` 按内核版本自动加载：`25.0.0`–`25.3.99` 使用 `AirportItlwm.kext`，`25.4.0`–`25.99.99` 使用 `AirportItlwm-Tahoe-BE200.kext` `FIX31-20261109`）、蓝牙、ALC257 扬声器、ELAN 触控板、键盘、电池电量、USB 定制映射均在 `26.0` 与 `26.7.3` 下工作正常。

### 未修复 / 硬件限制
- **免提 “Hey Siri”**：黑苹果无真 Mac 的 T2 芯片，免提语音唤醒 “Hey Siri” 受限于硬件机制不可用（内置 `ArlDmic` 麦克风已可用，可手动点击或快捷键触发 Siri）。
- **S0ix 深度睡眠 / 息屏唤醒**：当前 `XeGfx` (`5a19a73`) 缺少 `xg_i915_pm.c` 电源管理挂起/恢复路径，暂以禁用空闲睡眠规避。
- **机身扬声器数量说明**：本机物理上仅配备底部 2 个立体声扬声器（2W×2），键盘面开孔非独立发声单元，属正常硬件设计。

### 待修复 / 后续计划 (TODO)
- [x] 彻底定位并修复纯桌面 / 微信 / QQ 截屏白屏与半截渲染问题（`v2026.12.14.2` 已修复）。
- [x] 修复 QQ（Electron/Chromium）与视频控件闪烁（`v2026.12.14.2` 合入 `0021` + `0022` + `0023` 已修复）。
- [x] 移植并验证 `ArlDmic` 三层全双工驱动栈（`ArlDmic.kext` + `arldmicd` + `ArlDmic.driver`），打通机身内建 PDM 阵列麦克风（`v2026.12.15.2` 已在 `26.7.3` 实测通过）。
- [x] 移植 `0026`（`-O2` 编译）优化 `XeMTLDriver` 渲染吞吐与同步等待峰值，并配套 90 秒开机自动回滚看门狗（`v2026.12.15.2` 已实测通过）。
- [ ] 升级 `XeGfx` / `XeMTLDriver` 至更新的上游 `WTLIntelGfx` 基线，以完整合入 `fromnowon` 的 S0ix 睡眠唤醒、动态 PSR1 + DMC DC5 省电、Media GT1 视频硬解（H.264 / HEVC / AV1 / VP9，注：`5a19a73` 旧基线实测拉起 `xegfx-media-gt` 会启动失败）与 `0028`/`0035` 连续多页 shmem 优化。
- [x] 适配 **macOS Tahoe 26.7.3 (`25G342`)** 双版本通用 EFI（`AirportItlwm` `MinKernel`/`MaxKernel` 自动切换）与 `XeGfx` / `XeMTLDriver` 验证（`v2026.12.15` 已完成）。

---

## 本期改动清单 (`v2026.12.14`)

1. **OpenCore EFI (`EFI/OC/`)**：
   - 新增并启用 `EFI/OC/Drivers/LegionCbmrFix.efi`（`WTLLegionCbmrFix v1.0.0`），卸载联想 `cbmr_driver.efi` 并保留 `0x180000000` 164 KiB 区间。
   - `Booter -> Quirks -> ResizeAppleGpuBars`：`0` → `-1`。
   - `boot-args`：移除与 `amfi_get_out_of_my_way=0x1` 冲突的 `amfi=0x80`。
2. **`XeGfx.kext` (`NvGfx-5a19a73`)**：
   - `gpu/xegfx/shim/src/xnu/xg_kext.cpp`：接入 `PE_parse_boot_argn` 解析 `xegfx.irqoff_check` 与 `xegfx.spin_panic`。
   - `gpu/xkpi/src/i915/xg_display_hook.c`：修复 `xg_kms_set_mode` 仅在面板实际支持 DSC 时才启用 `+dsc`，解锁 `BOE0D32` 原生 120 Hz。
   - 完整保留本机 5 项必需硬件适配（`kobj.h`、`BOE0D32` DTD、`3072x1920`、`gBootArmDelayMs=200`、`0x7d51`）。
3. **`XeMTLDriver` (`NvGfx-497d521`)**：
   - `plugin/NVMTLLibraryLoad.m` & `plugin/nvmtl_vk.c`：合入沙盒着色器磁盘缓存与原子写盘（`0017`）、`NVMTL_HC_SLOTS` 扩容至 `512` 与 LRU 立即驱逐（`0023`）、`nvmtl_cmd_retire` 提前 `nvmtl_keep_verdict`（`0036`）。
4. **用户态配置 (`config/` & `scripts/`)**：
   - `/Library/GPUBundles/xemtl-allow.txt` 排除 `-iconservicesagent`。
   - `/Library/GPUBundles/.xemtl-no-pageoff` 禁用私有 Tile4 `page-off` 拷贝以修复系统截屏。
   - `pmset` 关闭不安全空闲睡眠。

---

## macOS 26.7.3 (`25G342`) 跨卷安装 / 适配要点

若在独立 APFS 卷上全新安装 `macOS Tahoe 26.7.3`（无需破坏现有 `26.0`）：
1. **双版本 Wi-Fi 7 自动切换**：本仓库 `v2026.12.15` EFI 已内置 `26.0` 与 `26.4+/26.7.3` 两份 `AirportItlwm`，通过 `MinKernel`/`MaxKernel` 自动分流，无需手动切换配置文件。
2. **跨卷构建 `AuxKC` 的三项关键条件**：
   - 使用 `kmutil create -a x86_64 -z -n aux --volume-root / --allow-missing-kdk` 并通过 `-B` / `-S` 指向目标卷的 `BootKernelExtensions.kc` 与 `SystemKernelExtensions.kc`，确保 `AuxKC` 内记录的 kext 路径为 `/Library/Extensions/XeGfx*.kext`；
   - 目标 Data 卷必须包含 `/private/var/db/KernelExtensionManagement/AuxKC/CurrentAuxKC/`（`com.apple.kcgen.instructions.plist` 仅保留 5 个 `org.watchthelight.XeGfx*` + `com.apple.kcgen.uakl.plist` + `StashedExtensions/`），否则首次启动时 `kernelmanagerd` 会将 `AuxiliaryKernelExtensions.kc` 覆盖为空；
   - 部署 `config/com.local.wskick.plist` + `scripts/wskick.sh`，确保 `XeGfxAccel` 就绪（`debug.xegfxaccel_boot == 2`）后自动 kickstart `WindowServer`。

---

## Release 成品使用说明

在 [Releases](../../releases) 页面下载本次成品：
1. **`ThinkBook-14-G7-IAH-225H-EFI-v2026.12.15.zip`**：
   - 兼容 **macOS Tahoe `26.0 (25A354)` & `26.7.3 (25G342)`**，解压后修改 `EFI/OC/config.plist` 中的 SMBIOS 三码，放入独立 macOS EFI 分区（**切勿覆盖 Windows 原厂 ESP**）。
2. **`ThinkBook-14-G7-IAH-225H-XeGfx-XeMTL-Tahoe-v2026.12.15.zip`**：
   - 适用于已安装基础 ArrowWhatever / `XeGfx` + `XeMTLDriver.bundle` 环境的 Tahoe `26.0` / `26.7.3` 系统（内含 `0.15 ms` 120 Hz 优化版 `XeMTLDriver`、全场景截屏修复、`wskick` LaunchDaemon）。
   - 解压后执行：
     ```bash
     chmod +x install_gfx.sh
     sudo ./install_gfx.sh
     ```
   - 脚本会自动替换 `XeGfx.kext`、`XeGfxAccel.kext` 与 `XeMTLDriver`、重签名、写入 `xemtl-allow.txt` / `.xemtl-no-pageoff`、安装 `com.local.wskick.plist`、配置 `pmset` 并调用 `kmutil create -n aux --allow-missing-kdk` 重建 `AuxiliaryKernelExtensions.kc`，完成后重启即可。

---

## 鸣谢 (Credits & Acknowledgments)

本项目离不开以下开源项目与社区开发者的启发、代码与排错支持，谨致诚挚感谢：

- **[Fromnowon/ThinkBook-14-G7-IAH-Hackintosh](https://github.com/Fromnowon/ThinkBook-14-G7-IAH-Hackintosh)**：提供了同模具 ThinkBook 14 G7+ IAH (`21TK`) 的关键 EFI 参考、`config.plist` 配置思路以及 `0001`–`0037` 系列图形/性能/稳定性补丁（本次直接参考并移植了 `0009`、`0017`、`0023`、`0036` 及 `LegionCbmrFix` 集成方案）。
- **[watchthelight-labs/WTLIntelGfx](https://github.com/watchthelight-labs)**（原 ArrowWhatever / `XeGfx` / `XeMTLDriver`）：让 Meteor Lake / Arrow Lake Intel Arc 核显在 macOS Tahoe 上实现原生 Metal/Vulkan 硬件加速与高刷显示的核心驱动栈。
- **[watchthelight-labs/WTLLegionCbmrFix](https://github.com/watchthelight-labs/WTLLegionCbmrFix)**：精准定位并彻底解决联想笔记本 BIOS `cbmr_driver.efi` 导致的 `0x180000000` `pmap_recycle_page` 随机内核崩溃问题。
- **[acidanthera/OpenCorePkg](https://github.com/acidanthera/OpenCorePkg)**、`Lilu`、`VirtualSMC`、`AppleALC`、`RestrictEvents`、`NVMeFix`、`BrightnessKeys`、`CpuTscSync`、`VoodooPS2`、`VoodooI2C` 等 Acidanthera 及社区核心驱动团队。
- **[OpenIntelWireless](https://github.com/OpenIntelWireless)** 及 **Eric-AirportItlwm** 贡献者：为 Intel BE200 Wi-Fi 7 与蓝牙提供 macOS Tahoe 26.0 (`25A354`) 驱动支持。
- **SimpleHDA / S0ixStandby / USBToolBox** 等社区项目作者。
