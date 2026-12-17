import Cocoa
import CoreGraphics
import Darwin
import IOKit
import IOKit.ps

// MARK: - System Telemetry Reader

struct GpuStats {
    var actMHz: Int = 0
    var reqMHz: Int = 0
    var minMHz: Int = 0
    var maxMHz: Int = 2200
    var flips: Int64 = 0
    var available: Bool = false
}

struct BatteryStats {
    var percent: Int = 0
    var watts: Double = 0
    var adapterWatts: Int = 0
    var isCharging: Bool = false
    var isExternalPower: Bool = false
    var timeRemainingMin: Int = -1
    var available: Bool = false
}

final class TelemetryReader {
    private var prevUser: UInt64 = 0
    private var prevSys: UInt64 = 0
    private var prevIdle: UInt64 = 0
    private var prevNice: UInt64 = 0
    private var hasPrevCpu = false

    private var prevFlips: Int64 = 0
    private var prevFlipTime: TimeInterval = 0
    private var wattHistory: [Double] = []

    func readCpuUsagePercent() -> Double {
        var numCPUs: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var numCpuInfo: mach_msg_type_number_t = 0
        let kr = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &numCPUs, &cpuInfo, &numCpuInfo)
        guard kr == KERN_SUCCESS, let info = cpuInfo else { return 0 }
        defer {
            let size = vm_size_t(numCpuInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }

        var user: UInt64 = 0, sys: UInt64 = 0, idle: UInt64 = 0, nice: UInt64 = 0
        for i in 0..<Int(numCPUs) {
            let base = i * Int(CPU_STATE_MAX)
            user += UInt64(bitPattern: Int64(info[base + Int(CPU_STATE_USER)]))
            sys  += UInt64(bitPattern: Int64(info[base + Int(CPU_STATE_SYSTEM)]))
            idle += UInt64(bitPattern: Int64(info[base + Int(CPU_STATE_IDLE)]))
            nice += UInt64(bitPattern: Int64(info[base + Int(CPU_STATE_NICE)]))
        }

        defer {
            prevUser = user; prevSys = sys; prevIdle = idle; prevNice = nice
            hasPrevCpu = true
        }
        guard hasPrevCpu else { return 0 }

        let dUser = user &- prevUser
        let dSys  = sys  &- prevSys
        let dIdle = idle &- prevIdle
        let dNice = nice &- prevNice
        let total = dUser + dSys + dIdle + dNice
        guard total > 0 else { return 0 }
        return Double(dUser + dSys + dNice) * 100.0 / Double(total)
    }

    private func sysctlInt(_ name: String) -> Int64? {
        var val: Int64 = 0
        var size = MemoryLayout<Int64>.size
        if sysctlbyname(name, &val, &size, nil, 0) == 0 {
            return val
        }
        var val32: Int32 = 0
        var size32 = MemoryLayout<Int32>.size
        if sysctlbyname(name, &val32, &size32, nil, 0) == 0 {
            return Int64(val32)
        }
        return nil
    }

    private func sysctlString(_ name: String) -> String? {
        var size: size_t = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
        return String(cString: buf)
    }

    func readGpuStats() -> (GpuStats, Double) {
        var st = GpuStats()
        if let s = sysctlString("debug.xegfx_gt") {
            st.available = true
            let tokens = s.split(separator: " ")
            for i in 0..<(tokens.count - 1) {
                if tokens[i] == "act", let v = Int(tokens[i + 1]) { st.actMHz = v }
                if tokens[i] == "req", let v = Int(tokens[i + 1]) { st.reqMHz = v }
                if tokens[i] == "min", let v = Int(tokens[i + 1]) { st.minMHz = v }
                if tokens[i] == "max", let v = Int(tokens[i + 1]) { st.maxMHz = v }
            }
        }
        if let act = sysctlInt("debug.xegfx_gt_act") {
            st.available = true
            st.actMHz = Int(act)
        }
        if let mn = sysctlInt("debug.xegfx_gt_min") {
            st.minMHz = Int(mn)
        }
        var fps: Double = 0
        if let fl = sysctlInt("debug.xegfxaccel_iop_xe_flips") {
            st.flips = fl
            let now = Date().timeIntervalSinceReferenceDate
            if prevFlipTime > 0 && now > prevFlipTime && fl >= prevFlips {
                fps = Double(fl - prevFlips) / (now - prevFlipTime)
            }
            prevFlips = fl
            prevFlipTime = now
        }
        return (st, fps)
    }

    func readBatteryStats() -> BatteryStats {
        var st = BatteryStats()
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return st }
        defer { IOObjectRelease(service) }

        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = props?.takeRetainedValue() as? [String: Any] else { return st }

        st.available = true
        let curCap = (dict["AppleRawCurrentCapacity"] as? Int) ?? (dict["CurrentCapacity"] as? Int) ?? 0
        let maxCap = (dict["AppleRawMaxCapacity"] as? Int) ?? (dict["MaxCapacity"] as? Int) ?? 1
        if maxCap > 0 {
            st.percent = min(100, max(0, Int(round(Double(curCap) * 100.0 / Double(maxCap)))))
        }
        st.isCharging = (dict["IsCharging"] as? Bool) ?? false
        st.isExternalPower = (dict["ExternalConnected"] as? Bool) ?? false
        if let tr = dict["TimeRemaining"] as? Int, tr >= 0 && tr < 6000 {
            st.timeRemainingMin = tr
        }
        let mv = (dict["Voltage"] as? Int64) ?? 0
        // Prefer smoothed Amperage over spiky InstantAmperage
        let rawMa = (dict["Amperage"] as? Int64) ?? (dict["InstantAmperage"] as? Int64) ?? 0
        let signedMa = Int64(bitPattern: UInt64(bitPattern: rawMa))
        let instWatts = abs(Double(mv) * Double(signedMa)) / 1_000_000.0
        if instWatts > 0.05 {
            wattHistory.append(instWatts)
            if wattHistory.count > 3 { wattHistory.removeFirst() }
            st.watts = wattHistory.reduce(0, +) / Double(wattHistory.count)
        } else {
            wattHistory.removeAll()
            st.watts = 0
        }
        if let ad = dict["AdapterDetails"] as? [String: Any], let aw = ad["Watts"] as? Int {
            st.adapterWatts = aw
        }
        return st
    }

    func readRefreshRate() -> Int {
        let mainId = CGMainDisplayID()
        guard let mode = CGDisplayCopyDisplayMode(mainId) else { return 0 }
        return Int(round(mode.refreshRate))
    }

    func readSleepDisabled() -> Bool {
        let out = runReadCommand("/usr/bin/pmset", ["-g"])
        return out.contains("SleepDisabled") && out.contains("SleepDisabled\t\t1")
    }

    func readLowPowerMode() -> Bool {
        let out = runReadCommand("/usr/bin/pmset", ["-g"])
        return out.contains("lowpowermode         1")
    }

    private func runReadCommand(_ path: String, _ args: [String]) -> String {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: path)
        task.arguments = args
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
            task.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return ""
        }
    }
}

// MARK: - Display & Performance Controller

final class PerfController {
    static func setRefreshRate(_ targetHz: Double) -> Bool {
        let display = CGMainDisplayID()
        guard let current = CGDisplayCopyDisplayMode(display) else { return false }
        let curW = current.width
        let curH = current.height
        let curPW = current.pixelWidth
        let curPH = current.pixelHeight

        let opts = [kCGDisplayShowDuplicateLowResolutionModes as String: kCFBooleanTrue!] as CFDictionary
        guard let modes = CGDisplayCopyAllDisplayModes(display, opts) as? [CGDisplayMode] else { return false }

        // Prefer exact same logical & pixel dimensions with closest target refresh rate
        let matching = modes.filter {
            $0.width == curW && $0.height == curH && $0.pixelWidth == curPW && $0.pixelHeight == curPH && abs($0.refreshRate - targetHz) < 2.0
        }
        guard let chosen = matching.first else { return false }

        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let cfg = config else { return false }
        CGConfigureDisplayWithDisplayMode(cfg, display, chosen, nil)
        let rc = CGCompleteDisplayConfiguration(cfg, .permanently)
        return rc == .success
    }

    static func runPrivilegedShell(_ shellCmd: String) {
        let escaped = shellCmd
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(escaped)\" with administrator privileges"
        DispatchQueue.global(qos: .userInitiated).async {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            task.arguments = ["-e", script]
            try? task.run()
            task.waitUntilExit()
        }
    }

    static var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/com.teto.ThinkBookPerf.plist")
    }

    static func isAutoStartEnabled() -> Bool {
        FileManager.default.fileExists(atPath: launchAgentURL.path)
    }

    static func setAutoStart(_ enabled: Bool) {
        let fm = FileManager.default
        if enabled {
            let dir = launchAgentURL.deletingLastPathComponent()
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let execPath = Bundle.main.executablePath ?? "/Applications/ThinkBookPerf.app/Contents/MacOS/ThinkBookPerf"
            let plist: [String: Any] = [
                "Label": "com.teto.ThinkBookPerf",
                "ProgramArguments": [execPath],
                "RunAtLoad": true,
                "KeepAlive": false
            ]
            if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
                try? data.write(to: launchAgentURL)
            }
        } else {
            try? fm.removeItem(at: launchAgentURL)
        }
    }
}

// MARK: - Menu Bar Application

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let reader = TelemetryReader()
    private var timer: Timer?
    private var compactTitle = false

    // Menu items for live update
    private let headerItem = NSMenuItem(title: "ThinkBook 14 G7+ IAH · 225H / Arc 130T", action: nil, keyEquivalent: "")
    private let cpuItem = NSMenuItem(title: "CPU: --%", action: nil, keyEquivalent: "")
    private let gpuItem = NSMenuItem(title: "GPU: -- MHz", action: nil, keyEquivalent: "")
    private let pwrItem = NSMenuItem(title: "功耗/电池: --", action: nil, keyEquivalent: "")
    private let dispItem = NSMenuItem(title: "显示/睡眠: --", action: nil, keyEquivalent: "")

    private let hz120Item = NSMenuItem(title: "切换至 120 Hz（丝滑）", action: #selector(set120Hz), keyEquivalent: "")
    private let hz60Item = NSMenuItem(title: "切换至 60 Hz（省电）", action: #selector(set60Hz), keyEquivalent: "")
    private let sleepGuardItem = NSMenuItem(title: "防合盖睡死 (disablesleep)", action: #selector(toggleSleepGuard), keyEquivalent: "")
    private let compactItem = NSMenuItem(title: "状态栏精简模式（仅 GPU + 功耗）", action: #selector(toggleCompact), keyEquivalent: "")
    private let autoStartItem = NSMenuItem(title: "开机自动启动", action: #selector(toggleAutoStart), keyEquivalent: "")

    private var currentSleepDisabled = true

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = statusItem.button {
            btn.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            btn.title = "GPU -- · --W"
        }

        buildMenu()
        refreshNow()
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.refreshNow()
        }
        RunLoop.main.add(timer!, forMode: .common)
    }

    private func buildMenu() {
        let menu = NSMenu()
        headerItem.isEnabled = false
        cpuItem.isEnabled = false
        gpuItem.isEnabled = false
        pwrItem.isEnabled = false
        dispItem.isEnabled = false

        menu.addItem(headerItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(cpuItem)
        menu.addItem(gpuItem)
        menu.addItem(pwrItem)
        menu.addItem(dispItem)
        menu.addItem(NSMenuItem.separator())

        let modeLabel = NSMenuItem(title: "性能模式预设（需管理员授权）", action: nil, keyEquivalent: "")
        modeLabel.isEnabled = false
        menu.addItem(modeLabel)

        let turbo = NSMenuItem(title: "🚀 性能狂暴（120Hz · GPU ≥2200MHz · 关低电量）", action: #selector(modeTurbo), keyEquivalent: "")
        let bal = NSMenuItem(title: "⚖️ 日常均衡（120Hz · GPU ≥800MHz · 关低电量）", action: #selector(modeBalanced), keyEquivalent: "")
        let eco = NSMenuItem(title: "🍃 长效续航（60Hz · GPU ≥800MHz · 开低电量）", action: #selector(modeEco), keyEquivalent: "")
        for item in [turbo, bal, eco] {
            item.target = self
            menu.addItem(item)
        }

        menu.addItem(NSMenuItem.separator())

        let gpuLabel = NSMenuItem(title: "核显最低频率直调 (xegfx_gt_min)", action: nil, keyEquivalent: "")
        gpuLabel.isEnabled = false
        menu.addItem(gpuLabel)

        let g800 = NSMenuItem(title: "GPU 最低 800 MHz（动态节能）", action: #selector(gpuMin800), keyEquivalent: "")
        let g1400 = NSMenuItem(title: "GPU 最低 1400 MHz（跟手响应）", action: #selector(gpuMin1400), keyEquivalent: "")
        let g2200 = NSMenuItem(title: "GPU 锁定 2200 MHz（满血性能）", action: #selector(gpuMin2200), keyEquivalent: "")
        for item in [g800, g1400, g2200] {
            item.target = self
            menu.addItem(item)
        }

        menu.addItem(NSMenuItem.separator())

        hz120Item.target = self
        hz60Item.target = self
        menu.addItem(hz120Item)
        menu.addItem(hz60Item)

        menu.addItem(NSMenuItem.separator())

        sleepGuardItem.target = self
        compactItem.target = self
        autoStartItem.target = self
        autoStartItem.state = PerfController.isAutoStartEnabled() ? .on : .off
        menu.addItem(sleepGuardItem)
        menu.addItem(compactItem)
        menu.addItem(autoStartItem)

        menu.addItem(NSMenuItem.separator())
        let quit = NSMenuItem(title: "退出 ThinkBookPerf", action: #selector(quitApp), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        statusItem.menu = menu
    }

    private func refreshNow() {
        let cpu = reader.readCpuUsagePercent()
        let (gpu, fps) = reader.readGpuStats()
        let batt = reader.readBatteryStats()
        let hz = reader.readRefreshRate()
        currentSleepDisabled = reader.readSleepDisabled()
        let lowPwr = reader.readLowPowerMode()

        let gpuStr = gpu.available
            ? (gpu.actMHz >= 1000 ? String(format: "%.1fG", Double(gpu.actMHz) / 1000.0) : "\(gpu.actMHz)M")
            : "--"
        let pwrStr: String
        if !batt.available {
            pwrStr = "--W"
        } else if batt.isExternalPower && batt.watts < 0.2 {
            pwrStr = batt.adapterWatts > 0 ? "🔌AC" : "🔌AC"
        } else if batt.isCharging {
            pwrStr = String(format: "⚡+%.1fW", batt.watts)
        } else {
            pwrStr = String(format: "%.1fW", batt.watts)
        }

        if let btn = statusItem.button {
            if compactTitle {
                btn.title = "GPU \(gpuStr) · \(pwrStr)"
            } else {
                btn.title = String(format: "CPU %2.0f%% · GPU %@ · %@", cpu, gpuStr, pwrStr)
            }
        }

        cpuItem.title = String(format: "CPU 占用: %.1f%%   低电量模式: %@", cpu, lowPwr ? "开" : "关")
        if gpu.available {
            gpuItem.title = String(format: "GPU 频率: %d MHz (req %d · min %d / max %d) · %.0f fps",
                                   gpu.actMHz, gpu.reqMHz, gpu.minMHz, gpu.maxMHz, fps)
        } else {
            gpuItem.title = "GPU 状态: 未检测到 XeGfx"
        }

        if batt.available {
            if batt.isExternalPower && batt.watts < 0.2 {
                let adStr = batt.adapterWatts > 0 ? " (\(batt.adapterWatts)W 适配器直供电)" : " (AC 直供电)"
                pwrItem.title = "电池: \(batt.percent)% · 已满电/养护\(adStr)"
            } else if batt.isCharging {
                pwrItem.title = String(format: "电池: %d%% · 充电中 +%.1f W", batt.percent, batt.watts)
            } else {
                let remText = (batt.timeRemainingMin > 0)
                    ? String(format: " · 约 %dh%02dm", batt.timeRemainingMin / 60, batt.timeRemainingMin % 60)
                    : ""
                pwrItem.title = String(format: "电池: %d%% · 整机放电 %.1f W%@", batt.percent, batt.watts, remText)
            }
        } else {
            pwrItem.title = "电池: 无法读取"
        }

        dispItem.title = "屏幕刷新率: \(hz) Hz · 防合盖睡死: \(currentSleepDisabled ? "已开启" : "已关闭")"
        hz120Item.state = (hz >= 100) ? .on : .off
        hz60Item.state = (hz > 0 && hz < 100) ? .on : .off
        sleepGuardItem.state = currentSleepDisabled ? .on : .off
        compactItem.state = compactTitle ? .on : .off
        autoStartItem.state = PerfController.isAutoStartEnabled() ? .on : .off
    }

    @objc private func modeTurbo() {
        _ = PerfController.setRefreshRate(120.0)
        PerfController.runPrivilegedShell("/usr/bin/pmset -a lowpowermode 0 && /usr/sbin/sysctl -w debug.xegfx_gt_min=2200")
    }

    @objc private func modeBalanced() {
        _ = PerfController.setRefreshRate(120.0)
        PerfController.runPrivilegedShell("/usr/bin/pmset -a lowpowermode 0 && /usr/sbin/sysctl -w debug.xegfx_gt_min=800")
    }

    @objc private func modeEco() {
        _ = PerfController.setRefreshRate(60.0)
        PerfController.runPrivilegedShell("/usr/bin/pmset -a lowpowermode 1 && /usr/sbin/sysctl -w debug.xegfx_gt_min=800")
    }

    @objc private func gpuMin800() {
        PerfController.runPrivilegedShell("/usr/sbin/sysctl -w debug.xegfx_gt_min=800")
    }

    @objc private func gpuMin1400() {
        PerfController.runPrivilegedShell("/usr/sbin/sysctl -w debug.xegfx_gt_min=1400")
    }

    @objc private func gpuMin2200() {
        PerfController.runPrivilegedShell("/usr/sbin/sysctl -w debug.xegfx_gt_min=2200")
    }

    @objc private func set120Hz() {
        _ = PerfController.setRefreshRate(120.0)
        refreshNow()
    }

    @objc private func set60Hz() {
        _ = PerfController.setRefreshRate(60.0)
        refreshNow()
    }

    @objc private func toggleSleepGuard() {
        let next = currentSleepDisabled ? 0 : 1
        PerfController.runPrivilegedShell("/usr/bin/pmset -a disablesleep \(next)")
    }

    @objc private func toggleCompact() {
        compactTitle.toggle()
        refreshNow()
    }

    @objc private func toggleAutoStart() {
        PerfController.setAutoStart(!PerfController.isAutoStartEnabled())
        refreshNow()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
