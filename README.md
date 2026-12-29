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
| 读卡器 | BayHub O2Micro SDHC (`1217:8621`) → `CtlnaSDXC` v1.9.0（`compatible = pci14e4,16bc` 原生仿冒） |
| EC / 电源 | Lenovo IdeaVPC (`VPC2004`) → `YogaSMC` v1.5.3（电池养护 / 性能模式） |
| 系统 / 引导 | macOS Tahoe 26.0 (`25A354`) & 26.7.3 (`25G342`), OpenCore 1.0.8 (`MacBookPro16,2`) |

---

## 功能状态总览

### 已修复 / 正常工作
- **随机内核崩溃 (`pmap_recycle_page: page 0x1800XXXXX is referenced`)**：引入 `WTLLegionCbmrFix` (`LegionCbmrFix.efi`)，开机前自动卸载联想 BIOS 驻留于 `0x180000000`（41 页 / 164 KiB）的微软云恢复驱动 `cbmr_driver.efi` 并保留该内存区间，彻底根治高频随机死机重启。
- **S0ix 合盖真睡眠与掀盖唤醒（`v2026.12.29` 已打通）**：基于 `Fromnowon` 最新导出的 `0038`（`XeGfxDisplay` 3-state PM + `'pwrs'` 唤醒）、`0039`（`XeGfx` 6 阶段 `i915_pm_ops` + `xg_sleep_sm.h` 默认 `mode=3` + `PCI_POWERSTATE_D3_HOT=3` + `mtl_dmc.bin`）、`0040`（`drm-kmod` `intel_gt_pm.c` s2idle 保活 RC6）并配合 `0005`/`0007`/`0008`/`0009`/`0042` 与 EFI 中 `SSDT-DEEPIDLE` + `SSDT-ECWAKE-ThinkBook` + `SSDT-GPRW-ThinkBook` + `S0ixStandby` + `ThinkBookECWake`，在 `225H / R6CN27WW / 26.7.3` 上已实测 `pmset -a disablesleep 0` 完整合盖睡眠（`Clamshell Sleep` → `DarkWake` → `Maintenance Sleep` → `ECWK/Lid Open` 掀盖唤醒），遥测全绿：`mode=3 / cycle=1 / pm_ok=1 / pm_fail=0 / pm_st=6 / d_susp=3 (D3hot) -> d_res=0 / wedged=0`，`rc6_en=1 / dc_en=0x2 / dc_st=0x2`，唤醒后 Wi-Fi、声音与 `ELAN06FA` 触控板全部正常。
- **原生 3K 120 Hz 刷新率切换**：修复 `xg_display_hook.c` 中 `xg_kms_set_mode` 超过 60 Hz 时无条件强制开启 DSC 的问题，针对无 DSC 的 `BOE0D32` 面板改为先检测 `drm_dp_sink_supports_dsc`，解决切换 120 Hz 自动回弹 60 Hz 问题，实测 `3072×1920`（HiDPI `1536×960`）`@ 120.00 Hz` 稳定运行。
- **核显硬件加速与流畅度优化**：
  - `OpenCore` 设置 `ResizeAppleGpuBars = -1` 并清理冲突的 `amfi=0x80`。
  - `XeGfx.kext` 接入 `xegfx.irqoff_check=0` / `xegfx.spin_panic` 启动参数，消除 20 ms 调试定时唤醒。
  - `XeMTLDriver` 移植补丁 `0017`（沙盒着色器磁盘缓存 + 原子 `.tmp + rename` 落盘）、`0023`（`NVMTL_HC_SLOTS` 扩容 `96 -> 512` + LRU 驱逐 + 客户端 `IOSurface` 提交即时刷入内核 `XEMTL_FLUSH_APP_SURFACE`）、`0024`（描述符集哈希缓存 + 动态 SSBO，描述符集复用率从 ~36% 提升至 ~92%，描述符写入减少 ~94%）、`0026`（`WindowServer` 私有离屏 `CCS_E`、`initStandin` 复用池、`VkFramebuffer` 缓存、热路径去锁与 ARC 瘦身，配合 `-O2` 编译实测单次 execbuf buffer 数 `296.7 -> 154.7` **`-47.9%`**、最大 GPU 同步等待峰值 `58.1 -> 44.4 ms` **`-23.6%`**、最大 Mark 等待峰值 `61.2 -> 47.8 ms` **`-21.8%`**）、`0036`（Tile4/CCS 状态按 `(IOSurfaceID, w, h, row)` 防止 IOSurfaceID 复用误判、`nvmtl_roots_has_tile4` 只读保护与 `nvmtl_cmd_retire` 提前 `nvmtl_keep_verdict`）与 `0037`（客户端分级显存池）。
    - 注意：`0026` 的 `initStandin` 复用池在未配套 `Mesa ANV 0027` 时可能导致应用列表的小字被横切；可执行 `touch /private/tmp/xemtl-no-standin-pool` 临时关闭（已实测有效，永久关闭需重新编译驱动）。
- **机身内置 PDM 阵列麦克风 (`ArlDmic v1.0.0` 全双工)**：集成 `ArlDmic.kext`（`EFI/OC/Kexts/`，排在 `SimpleHDA.kext` 之后，`MinKernel=25.0.0`，支持 `-arldmicoff` 紧急禁用）+ `arldmicd`（Intel 官方签名 SOF IPC4 固件 `sof-bin v2026.09.2` + 动态 `SD10` 扬声器直通桥接）+ `ArlDmic.driver` CoreAudio HAL 插件，在 macOS Tahoe `26.7.3` 上已实测全双工录音与扬声器同时播放正常。
- **90 秒自动回滚看门狗 (`com.local.gfx-watchdog`)**：新增 `scripts/gfx-watchdog.sh`、`scripts/install-watchdog-and-snapshot.sh` 与 `config/com.local.gfx-watchdog.plist`，替换图形组件前自动备份黄金套件（`XeMTLDriver.bundle`、`XeGfx*.kext`、`AuxiliaryKernelExtensions.kc`），重启 90 秒内未检测到画面输出（`debug.xegfxaccel_iop_xe_flips > 0` 且 `WindowServer` 稳定）则自动回滚并重启。
- **QQ（Electron/Chromium）与视频控件闪烁**：配套合入 `0022`（`XeGfxAccel.kext` 允许非 WindowServer 客户端使用零拷贝 `IOSurface` GEM Ticket）+ `0021`（`XeGfx.kext` 内核级跨进程 `IOSurface` 隐式 GPU 围栏 `xg_surf_sync_exec_eb`）+ `0023`（`XEMTL_FLUSH_APP_SURFACE`），彻底消除跨进程竞态导致的画面疯狂闪烁。
- **动态/系统图标发黄异常**：在 `/Library/GPUBundles/xemtl-allow.txt` 中排除 `-iconservicesagent`、`-iconservicesd`、`-com.apple.dock.extra`、`-Spotlight` 与 `-System Settings`，彻底恢复 Dock 日历、「应用程序」启动台日历及「系统设置」家人共享图标正常渲染（毛玻璃仍由 `WindowServer` 硬件合成）。
- **局部窗口花屏（音量条 / bilibili 弹窗 / 微信 QQ 单窗口）**：在 `0026` 基础上合入 `0036` 全量补丁（`patches/0036-xemtl-tile4-scanout-id-guard-and-retire-order.patch`），修复 IOSurfaceID 被内核回收复用后小尺寸 `LINEAR` 合成条带被误判为 `Tile4` 的问题，`26.7.3` 实测正常。
- **BayHub O2Micro SDHC 读卡器（`1217:8621`）**：在 `DeviceProperties` 中为 `PciRoot(0x0)/Pci(0x1C,0x1)/Pci(0x0,0x0)` 注入 `compatible = pci14e4,16bc`，并集成 `CtlnaSDXC.kext` v1.9.0（`EFI/OC/Kexts/`，`IOProbeScore = 6000`），在 `26.7.3` 上 SD 卡可正常识别与读取。
- **联想 EC 电池养护 / 性能模式**：集成 `YogaSMC.kext` v1.5.3（`EFI/OC/Kexts/`，匹配 `VPC2004` / `IdeaVPC`），实测加载正常；配合 [YogaSMC](https://github.com/zhen-zen/YogaSMC) 菜单栏 App 可设置 80% 充电上限、切换性能模式与查看风扇/温度。
- **全场景截屏正常（系统原生 `Cmd+Shift+4`、纯桌面、微信、QQ 等第三方截屏）**：
  - 启用 `/Library/GPUBundles/.xemtl-no-pageoff` 并保留 `replayd` 在 `xemtl-allow.txt` 中正常使用 GPU。
  - 修复 `XeMTLDriver`（`NVMTLObjects.m` `commitAndWaitUntilSubmitted`）：当 `WindowServer` 命令缓冲区**仅写入非 scanout `IOSurface`**（截屏/离屏捕获）时等待 GPU 完成，而正常显示合成帧继续保持 `nvmtl_ws_kernel_waits()` 异步路径，彻底解决纯桌面/微信/QQ 截屏白屏与半截画面问题。
- **基础硬件**：BE200 Wi-Fi 7（`EFI/OC/config.plist` 按内核版本自动加载：`25.0.0`–`25.3.99` 使用 `AirportItlwm.kext`，`25.4.0`–`25.99.99` 使用 `AirportItlwm-Tahoe-BE200.kext` `FIX31-20261109`）、蓝牙、ALC257 扬声器、**内建 PDM 阵列麦克风 (`ArlDmic`)**、**BayHub O2Micro (`1217:8621`) SDHC/SDXC 读卡器（`CtlnaSDXC.kext` v1.9.0 + `pci14e4,16bc` 仿冒）**、**联想 EC 控制（`YogaSMC.kext` v1.5.3，支持电池 80% 养护阈值与性能模式）**、ELAN 触控板、键盘、电池电量、USB 定制映射均在 `26.7.3` 下工作正常。
- **局部弹窗/小区域花屏修复与 Electron/CEF 全自动防闪烁**：
  - 完整合入纯净 `0036`（`Tile4` `(id, w, h, row)` 四元组防覆写 + `h >= 600` & `MTLTextureUsageRenderTarget` 严格校验 + `nvmtl_roots_has_tile4` 只读包装器保护）并以 `-O2` 编译，彻底消除音量条、bilibili 弹窗、微信/QQ 单窗口局部花屏。
  - 为 `XeMTLDriver` 增加 `fnmatch` 通配符规则与 **Electron / CEF 应用自动探测**（检测 `Electron Framework.framework` / `Chromium Embedded Framework.framework`，配合 `config/xemtl-allow.txt` 放行 Chrome/Edge/Brave/Arc 浏览器并用 `-*Helper*` 自动接管所有 Electron/CEF 子进程），网易云音乐、Antigravity、VS Code、QQ 等全自动免疫跨进程闪烁，零手动配置。
- **顶部菜单栏性能监控与调控工具 (`tools/ThinkBookPerf`)**：纯原生 Swift + AppKit 菜单栏工具（`ThinkBookPerf.app`），实时显示 CPU 占用、Intel Arc 130T 核显主频（`act/req/min/max` + 帧翻转 FPS）、平滑电池放电功耗 / AC 直供电状态，支持一键切换性能/均衡/续航模式、直调 `debug.xegfx_gt_min`、`120 Hz ↔ 60 Hz` 免密秒切与防合盖睡死开关。
- **一键隐私权限授权脚本 (`scripts/grant-tcc.sh`)**：针对 `amfi_get_out_of_my_way=0x1` 导致系统设置无法弹出麦克风/摄像头/屏幕录制授权弹窗的问题，支持一行命令直接向 `TCC.db` 写入授权（如 `grant-tcc all /Applications/ToDesk.app`、`grant-tcc mic /Applications/WeChat.app`）。
- **合盖防睡死规避**：通过 `sudo pmset -a disablesleep 1 sleep 0 displaysleep 0 standby 0 autopoweroff 0 hibernatemode 0` 彻底避免当前无 `xg_i915_pm.c` 基线下合盖进入 S0ix 睡死。

### 未修复 / 硬件限制
- **免提 “Hey Siri”**：黑苹果无真 Mac 的 T2 芯片，免提语音唤醒 “Hey Siri” 受限于硬件机制不可用（内置 `ArlDmic` 麦克风已可用，可手动点击或快捷键触发 Siri）。
- **Media GT1 四路视频硬解（`0030` + `0045`）**：已在完整嵌入全部 4 个固件 blob（`mtl_guc_70.bin`、`mtl_dmc.bin`、`mtl_huc_gsc.bin`、`mtl_gsc_1.bin`）并排除原版 `intel_gt.c`/`intel_guc_slpc.c` 后实机复测，但在 `225H / 26.7.3` 上开启 `xegfx-media-gt=1` 仍触发 `WindowServer` 崩溃（符合上游判断的 225H/26.7.3 cache-flush 边界问题），当前保持 `xegfx-media-gt=%02%00%00%00`（纯 GT0 模式）。
- **AirDrop / Handoff / 通用剪贴板 / 随航（Sidecar）**：BE200 + `AirportItlwm` 当前不实现 Apple 私有 AWDL（系统中没有 `awdl0` 接口），设备发现始终为 0，属于驱动能力限制。可改用 LocalSend（局域网互传）或 Duet Display / Spacedesk（iPad 扩展屏）；社区已有实验性 AWDL 分支（如 [ForbiddenItlwm](https://github.com/zheznanohana/ForbiddenItlwm)、ReAWDL），但在 BE200 + macOS 26 上尚无可靠随航验证。
- **「照片」闪退**：`NeutrinoCore` 渲染 `IOSurface` 时断言崩溃，尚未修复；可尝试在 `/Library/GPUBundles/xemtl-allow.txt` 中加入 `-Photos` 作为规避（待验证）。
- **Dock 动态图标偶发纯黄（如日历）**：可尝试在 `/Library/GPUBundles/xemtl-allow.txt` 中加入 `-com.apple.dock.extra` 并清理图标缓存后重启（待验证）。
- **照片（Photos.app）**：已恢复可正常打开浏览图库，但偶发点开单张大图时触发 `NeutrinoCore` 渲染断言闪退。
- **部分 Qt OpenGL 办公软件渲染兼容问题（WPS Office for Mac）**：WPS 定制的 `QtOpenGLKso` 强依赖非空 Metal 设备且内容区走苹果 OpenGL-over-Metal → `XeMTLDriver` `NVMTLGL` 桥接，当前在卡片阴影蒙版/圆角与部分控件上会出现黑点锯齿或斜切条纹（属于上游 `NVMTLGL` 桥接对 Qt OpenGL 的兼容限制）；日常主力办公建议使用 Microsoft Office 365 for Mac（实测完全正常） / Pages / LibreOffice。
- **机身扬声器数量说明**：本机物理上仅配备底部 2 个立体声扬声器（2W×2），键盘面开孔非独立发声单元，属正常硬件设计。

### 待修复 / 后续计划 (TODO)
- [x] 彻底定位并修复纯桌面 / 微信 / QQ 截屏白屏与半截渲染问题（`v2026.12.14.2` 已修复）。
- [x] 修复 QQ（Electron/Chromium）与视频控件闪烁（`v2026.12.14.2` 合入 `0021` + `0022` + `0023` 已修复）。
- [x] 移植并验证 `ArlDmic` 三层全双工驱动栈（`ArlDmic.kext` + `arldmicd` + `ArlDmic.driver`），打通机身内建 PDM 阵列麦克风（`v2026.12.15.2` 已在 `26.7.3` 实测通过）。
- [x] 移植 `0026`（`-O2` 编译）优化 `XeMTLDriver` 渲染吞吐与同步等待峰值，并配套 90 秒开机自动回滚看门狗（`v2026.12.15.2` 已实测通过）。
- [x] 集成 BayHub O2Micro SDHC 读卡器（`CtlnaSDXC.kext` + `compatible` 仿冒）并验证 SD 卡识别与读取（`v2026.12.16` 已在 `26.7.3` 实测）。
- [x] 集成 `YogaSMC.kext` v1.5.3（电池养护 / 性能模式）并验证加载（`v2026.12.16`）。
- [x] 合入 `XeMTLDriver` `0036` 全量补丁，修复局部窗口花屏（`v2026.12.16` 已实测）。
- [ ] 定位并修复「照片」闪退（`NeutrinoCore` / `IOSurface` 断言）；临时规避：`-Photos` 加入 `/Library/GPUBundles/xemtl-allow.txt`（待验证）。
- [ ] 永久关闭 `0026` 的 `initStandin` 复用池（当前用 `/private/tmp/xemtl-no-standin-pool` 规避小字横切）。
- [x] 合入上游 `0038`–`0040` + `0005`/`0008`/`0009`/`0042` + `mtl_dmc.bin`，打通 **S0ix 合盖真睡眠与掀盖唤醒**（`v2026.12.29` 已在 `225H / R6CN27WW / 26.7.3` 实测通过）。
- [ ] 跟进上游 `225H / 26.7.3` Media GT1 跨 CPU cache-flush 边界修复与动态 PSR1+DC5 省电优化。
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
1. **`ThinkBook-14-G7-IAH-225H-EFI-v2026.12.16.zip`**：
   - 兼容 **macOS Tahoe `26.0 (25A354)` & `26.7.3 (25G342)`**，已包含 `CtlnaSDXC.kext`（BayHub SDHC 仿冒）与 `YogaSMC.kext`（电池养护 / 性能模式）；解压后修改 `EFI/OC/config.plist` 中的 SMBIOS 三码，放入独立 macOS EFI 分区（**切勿覆盖 Windows 原厂 ESP**）。
2. **`ThinkBook-14-G7-IAH-225H-XeGfx-XeMTL-Tahoe-v2026.12.16.zip`**：
   - 适用于已安装基础 ArrowWhatever / `XeGfx` + `XeMTLDriver.bundle` 环境的 Tahoe `26.0` / `26.7.3` 系统（内含 `XeGfx.kext` / `XeGfxAccel.kext`、`0026 + 0036` 版 `XeMTLDriver`（修复局部窗口花屏）、`0.15 ms` 120 Hz 优化、全场景截屏修复、`wskick` LaunchDaemon）。
   - 解压后执行：
     ```bash
     chmod +x install_gfx.sh
     sudo ./install_gfx.sh
     ```
   - 脚本会自动替换 `XeGfx.kext`、`XeGfxAccel.kext` 与 `XeMTLDriver`、重签名、写入 `xemtl-allow.txt` / `.xemtl-no-pageoff`、安装 `com.local.wskick.plist`、配置 `pmset` 并调用 `kmutil create -n aux --allow-missing-kdk` 重建 `AuxiliaryKernelExtensions.kc`，完成后重启即可。
   - 若应用列表的小字出现横切，执行 `touch /private/tmp/xemtl-no-standin-pool` 后注销或重启即可临时关闭 `0026` 的 `initStandin` 复用池。

---

## 鸣谢 (Credits & Acknowledgments)

本项目离不开以下开源项目与社区开发者的启发、代码与排错支持，谨致诚挚感谢：

- **[Fromnowon/ThinkBook-14-G7-IAH-Hackintosh](https://github.com/Fromnowon/ThinkBook-14-G7-IAH-Hackintosh)**：提供了同模具 ThinkBook 14 G7+ IAH (`21TK`) 的关键 EFI 参考、`config.plist` 配置思路以及 `0001`–`0037` 系列图形/性能/稳定性补丁（本次直接参考并移植了 `0009`、`0017`、`0023`、`0036` 及 `LegionCbmrFix` 集成方案）。
- **[watchthelight-labs/WTLIntelGfx](https://github.com/watchthelight-labs)**（原 ArrowWhatever / `XeGfx` / `XeMTLDriver`）：让 Meteor Lake / Arrow Lake Intel Arc 核显在 macOS Tahoe 上实现原生 Metal/Vulkan 硬件加速与高刷显示的核心驱动栈。
- **[watchthelight-labs/WTLLegionCbmrFix](https://github.com/watchthelight-labs/WTLLegionCbmrFix)**：精准定位并彻底解决联想笔记本 BIOS `cbmr_driver.efi` 导致的 `0x180000000` `pmap_recycle_page` 随机内核崩溃问题。
- **[acidanthera/OpenCorePkg](https://github.com/acidanthera/OpenCorePkg)**、`Lilu`、`VirtualSMC`、`AppleALC`、`RestrictEvents`、`NVMeFix`、`BrightnessKeys`、`CpuTscSync`、`VoodooPS2`、`VoodooI2C` 等 Acidanthera 及社区核心驱动团队。
- **[OpenIntelWireless](https://github.com/OpenIntelWireless)** 及 **Eric-AirportItlwm** 贡献者：为 Intel BE200 Wi-Fi 7 与蓝牙提供 macOS Tahoe 26.0 (`25A354`) 驱动支持。
- **[zhen-zen/YogaSMC](https://github.com/zhen-zen/YogaSMC)**：提供 `IdeaVPC` 电池养护模式 / 性能模式控制；以及 **CtlnaSDXC** 维护者提供的 BayHub/O2Micro SDHC 读卡器驱动。
- **SimpleHDA / S0ixStandby / USBToolBox** 等社区项目作者。
