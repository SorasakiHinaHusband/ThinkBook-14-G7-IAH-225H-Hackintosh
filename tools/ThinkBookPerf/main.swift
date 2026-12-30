import Cocoa
import CoreGraphics
import Darwin
import IOKit
import IOKit.ps
import SwiftUI

// MARK: - Telemetry Models

struct GpuStats {
    var actMHz: Int = 0
    var reqMHz: Int = 0
    var minMHz: Int = 800
    var maxMHz: Int = 2200
    var flips: Int64 = 0
    var sleepMode: Int = -1
    var sleepCycle: Int = 0
    var sleepPmOk: Int = 0
    var sleepPmFail: Int = 0
    var rc6En: Bool = false
    var dcEn: Bool = false
    var available: Bool = false
}

struct BatteryStats {
    var percent: Int = 0
    var watts: Double = 0
    var adapterWatts: Int = 0
    var isCharging: Bool = false
    var isExternalPower: Bool = false
    var timeRemainingMin: Int = -1
    var healthPercent: Double = 0
    var cycleCount: Int = 0
    var tempC: Double = 0
    var available: Bool = false
}

// MARK: - System Telemetry Reader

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
        if sysctlbyname(name, &val, &size, nil, 0) == 0 { return val }
        var val32: Int32 = 0
        var size32 = MemoryLayout<Int32>.size
        if sysctlbyname(name, &val32, &size32, nil, 0) == 0 { return Int64(val32) }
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
        if let sm = sysctlInt("debug.xegfx_sleep_mode") {
            st.sleepMode = Int(sm)
        }
        if let summary = sysctlString("debug.xegfx_sleep_summary") {
            for part in summary.split(separator: " ") {
                let kv = part.split(separator: "=", maxSplits: 1)
                if kv.count == 2 {
                    if kv[0] == "cycle", let v = Int(kv[1]) { st.sleepCycle = v }
                    if kv[0] == "pm_ok", let v = Int(kv[1]) { st.sleepPmOk = v }
                    if kv[0] == "pm_fail", let v = Int(kv[1]) { st.sleepPmFail = v }
                }
            }
        }
        if let pmDiag = sysctlString("debug.xegfx_pm_diag") {
            st.rc6En = pmDiag.contains("rc6_en=1")
            st.dcEn = pmDiag.contains("dc_en=0x2") || pmDiag.contains("dc_en=0x1")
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
        let designCap = (dict["DesignCapacity"] as? Int) ?? 0
        if maxCap > 0 {
            st.percent = min(100, max(0, Int(round(Double(curCap) * 100.0 / Double(maxCap)))))
        }
        if designCap > 0 && maxCap > 0 {
            st.healthPercent = Double(maxCap) * 100.0 / Double(designCap)
        }
        st.cycleCount = (dict["CycleCount"] as? Int) ?? 0
        if let rawTemp = dict["Temperature"] as? Int, rawTemp > 2000 {
            st.tempC = Double(rawTemp) / 100.0
        }
        st.isCharging = (dict["IsCharging"] as? Bool) ?? false
        st.isExternalPower = (dict["ExternalConnected"] as? Bool) ?? false
        if let tr = dict["TimeRemaining"] as? Int, tr >= 0 && tr < 6000 {
            st.timeRemainingMin = tr
        }
        if let ad = dict["AdapterDetails"] as? [String: Any], let aw = ad["Watts"] as? Int {
            st.adapterWatts = aw
        }
        let mv = (dict["Voltage"] as? Int64) ?? 0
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
        return st
    }

    func readPmsetFlags() -> (sleepDisabled: Bool, lowPower: Bool) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        p.arguments = ["-g"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do {
            try p.run()
            p.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let text = String(data: data, encoding: .utf8) ?? ""
            var sd = false, lp = false
            for line in text.split(separator: "\n") {
                let trim = line.trimmingCharacters(in: .whitespaces)
                if trim.hasPrefix("SleepDisabled") && trim.hasSuffix("1") { sd = true }
                if trim.hasPrefix("lowpowermode") && trim.hasSuffix("1") { lp = true }
            }
            return (sd, lp)
        } catch {
            return (false, false)
        }
    }

    func readRefreshRate() -> Double {
        let did = CGMainDisplayID()
        guard let mode = CGDisplayCopyDisplayMode(did) else { return 0 }
        return mode.refreshRate
    }
}

// MARK: - System Controller

enum PerfController {
    static let launchAgentPath = (NSHomeDirectory() as NSString).appendingPathComponent("Library/LaunchAgents/com.local.thinkbookperf.plist")

    static func setRefreshRate(_ targetHz: Double) -> Bool {
        let did = CGMainDisplayID()
        guard let cur = CGDisplayCopyDisplayMode(did) else { return false }
        let opts = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        guard let modes = CGDisplayCopyAllDisplayModes(did, opts) as? [CGDisplayMode] else { return false }
        let matched = modes.first {
            $0.width == cur.width &&
            $0.height == cur.height &&
            $0.pixelWidth == cur.pixelWidth &&
            $0.pixelHeight == cur.pixelHeight &&
            abs($0.refreshRate - targetHz) < 1.5
        }
        guard let target = matched else { return false }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let cfg = config else { return false }
        CGConfigureDisplayWithDisplayMode(cfg, did, target, nil)
        return CGCompleteDisplayConfiguration(cfg, .permanently) == .success
    }

    static func runPrivilegedShell(_ cmd: String, completion: (() -> Void)? = nil) {
        DispatchQueue.global(qos: .userInitiated).async {
            let escaped = cmd.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            let script = "do shell script \"\(escaped)\" with administrator privileges"
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", script]
            try? p.run()
            p.waitUntilExit()
            DispatchQueue.main.async {
                completion?()
            }
        }
    }

    static func isAutoStartEnabled() -> Bool {
        FileManager.default.fileExists(atPath: launchAgentPath)
    }

    static func setAutoStart(_ enable: Bool) {
        if enable {
            let execPath = Bundle.main.executablePath ?? "/Applications/ThinkBookPerf.app/Contents/MacOS/ThinkBookPerf"
            let plist = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0">
            <dict>
                <key>Label</key><string>com.local.thinkbookperf</string>
                <key>ProgramArguments</key><array><string>\(execPath)</string></array>
                <key>RunAtLoad</key><true/>
                <key>KeepAlive</key><false/>
            </dict>
            </plist>
            """
            try? FileManager.default.createDirectory(atPath: (launchAgentPath as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try? plist.write(toFile: launchAgentPath, atomically: true, encoding: .utf8)
        } else {
            try? FileManager.default.removeItem(atPath: launchAgentPath)
        }
    }
}

// MARK: - Observable ViewModel

final class MonitorViewModel: ObservableObject {
    @Published var cpuPercent: Double = 0
    @Published var gpu = GpuStats()
    @Published var gpuFps: Double = 0
    @Published var battery = BatteryStats()
    @Published var refreshHz: Double = 120
    @Published var sleepDisabled: Bool = false
    @Published var lowPowerMode: Bool = false
    @Published var keepAwake: Bool = false
    @Published var autoStart: Bool = false
    @Published var compactTitle: Bool = false
    @Published var osVersion: String = ""

    private let reader = TelemetryReader()
    private var caffeinateProc: Process?
    var onTitleUpdate: ((String) -> Void)?

    init() {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        osVersion = "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
        autoStart = PerfController.isAutoStartEnabled()
        refresh()
    }

    var activePreset: String {
        if lowPowerMode || refreshHz < 90 { return "eco" }
        if gpu.minMHz >= 2000 { return "turbo" }
        return "balanced"
    }

    func refresh() {
        cpuPercent = reader.readCpuUsagePercent()
        let (g, fps) = reader.readGpuStats()
        gpu = g
        gpuFps = fps
        battery = reader.readBatteryStats()
        refreshHz = reader.readRefreshRate()
        let pm = reader.readPmsetFlags()
        sleepDisabled = pm.sleepDisabled
        lowPowerMode = pm.lowPower
        autoStart = PerfController.isAutoStartEnabled()
        onTitleUpdate?(buildMenuBarTitle())
    }

    func buildMenuBarTitle() -> String {
        var parts: [String] = []
        parts.append(String(format: "CPU %d%%", Int(round(cpuPercent))))
        if gpu.available && !compactTitle {
            if gpu.actMHz >= 1000 {
                parts.append(String(format: "GPU %.1fG", Double(gpu.actMHz) / 1000.0))
            } else {
                parts.append("GPU \(gpu.actMHz)M")
            }
        }
        if battery.available {
            if battery.isCharging && battery.watts > 0.1 {
                parts.append(String(format: "⚡+%.1fW", battery.watts))
            } else if battery.isExternalPower && battery.watts <= 0.1 {
                parts.append("🔌AC")
            } else if battery.watts > 0.1 {
                parts.append(String(format: "%.1fW", battery.watts))
            } else {
                parts.append("\(battery.percent)%")
            }
        }
        return parts.joined(separator: " · ")
    }

    func toggleRefreshRate() {
        let next = refreshHz >= 90 ? 60.0 : 120.0
        _ = PerfController.setRefreshRate(next)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.refresh() }
    }

    func toggleSleepGuard() {
        let next = sleepDisabled ? 0 : 1
        PerfController.runPrivilegedShell("/usr/bin/pmset -a disablesleep \(next)") { self.refresh() }
    }

    func toggleKeepAwake() {
        if keepAwake {
            caffeinateProc?.terminate()
            caffeinateProc = nil
            keepAwake = false
        } else {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
            p.arguments = ["-di"]
            try? p.run()
            caffeinateProc = p
            keepAwake = true
        }
    }

    func toggleAutoStart() {
        PerfController.setAutoStart(!autoStart)
        autoStart = PerfController.isAutoStartEnabled()
    }

    func applyPreset(_ preset: String) {
        switch preset {
        case "turbo":
            _ = PerfController.setRefreshRate(120.0)
            PerfController.runPrivilegedShell("/usr/bin/pmset -a lowpowermode 0 && /usr/sbin/sysctl -w debug.xegfx_gt_min=2200") { self.refresh() }
        case "balanced":
            _ = PerfController.setRefreshRate(120.0)
            PerfController.runPrivilegedShell("/usr/bin/pmset -a lowpowermode 0 && /usr/sbin/sysctl -w debug.xegfx_gt_min=800") { self.refresh() }
        case "eco":
            _ = PerfController.setRefreshRate(60.0)
            PerfController.runPrivilegedShell("/usr/bin/pmset -a lowpowermode 1 && /usr/sbin/sysctl -w debug.xegfx_gt_min=800") { self.refresh() }
        default: break
        }
    }

    func setGpuMin(_ mhz: Int) {
        PerfController.runPrivilegedShell("/usr/sbin/sysctl -w debug.xegfx_gt_min=\(mhz)") { self.refresh() }
    }

    func openDisplaySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    func quit() {
        caffeinateProc?.terminate()
        NSApp.terminate(nil)
    }
}

// MARK: - SwiftUI Control Center Components

struct CardContainer<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        content
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(NSColor.controlBackgroundColor).opacity(0.55))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 0.75)
            )
    }
}

struct QuickTileButton: View {
    let icon: String
    let title: String
    let subtitle: String
    let isActive: Bool
    var activeColor: Color = .accentColor
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(isActive ? activeColor : Color.primary.opacity(0.10))
                        .frame(width: 30, height: 30)
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(isActive ? .white : .primary.opacity(0.8))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(NSColor.controlBackgroundColor).opacity(0.55))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isActive ? activeColor.opacity(0.35) : Color.primary.opacity(0.08), lineWidth: 0.8)
            )
        }
        .buttonStyle(.plain)
    }
}

struct SegmentPillButton: View {
    let title: String
    let icon: String?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.system(size: 10.5, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .padding(.horizontal, 6)
            .foregroundColor(isSelected ? .white : .primary.opacity(0.85))
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.07))
            )
        }
        .buttonStyle(.plain)
    }
}

struct StatusBadge: View {
    let text: String
    let fg: Color
    let bg: Color

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
            .foregroundColor(fg)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(bg))
    }
}

// MARK: - Main Popover View

struct MonitorPopoverView: View {
    @ObservedObject var vm: MonitorViewModel

    private var powerBadgeText: String {
        if vm.battery.isCharging && vm.battery.watts > 0.1 {
            return String(format: "+%.1f W", vm.battery.watts)
        } else if vm.battery.isExternalPower && vm.battery.watts <= 0.1 {
            return "AC 直供"
        } else if vm.battery.watts > 0.1 {
            return String(format: "-%.1f W", vm.battery.watts)
        }
        return "待机"
    }

    private var powerBadgeColor: (Color, Color) {
        if vm.battery.isCharging || vm.battery.isExternalPower {
            return (.green, Color.green.opacity(0.15))
        }
        return (.orange, Color.orange.opacity(0.16))
    }

    private var powerSubtitle: String {
        var s = vm.battery.isCharging ? "电源充电" : (vm.battery.isExternalPower ? "交流电直供" : "电池供电")
        if vm.battery.watts > 0.1 {
            s += String(format: " · 整机功耗 %.1f W", vm.battery.watts)
        }
        if vm.battery.healthPercent > 0 {
            s += String(format: " · 健康 %.0f%%", vm.battery.healthPercent)
        }
        return s
    }

    var body: some View {
        VStack(spacing: 10) {
            // Header
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("ThinkBook Monitor")
                        .font(.system(size: 14.5, weight: .bold))
                    Text("ThinkBook 14 G7+ IAH · Ultra 5 225H")
                        .font(.system(size: 10.5))
                        .foregroundColor(.secondary)
                }
                Spacer()
                StatusBadge(text: "✓ v2.0", fg: .green, bg: Color.green.opacity(0.15))
                Menu {
                    Button(vm.compactTitle ? "菜单栏显示完整信息" : "菜单栏精简显示") {
                        vm.compactTitle.toggle()
                        vm.refresh()
                    }
                    Button("打开系统显示器设置") { vm.openDisplaySettings() }
                    Divider()
                    Button("退出 ThinkBook Monitor") { vm.quit() }
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.primary.opacity(0.07)))
                }
                .menuStyle(.borderlessButton)
                .frame(width: 24, height: 24)
            }
            .padding(.horizontal, 2)

            // 2x2 Quick Control Tiles
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                QuickTileButton(
                    icon: "display",
                    title: "高刷显示",
                    subtitle: vm.refreshHz >= 90 ? "已开启 · 120 Hz" : "省电 · 60 Hz",
                    isActive: vm.refreshHz >= 90,
                    action: { vm.toggleRefreshRate() }
                )
                QuickTileButton(
                    icon: "moon.zzz.fill",
                    title: "S0ix 合盖睡眠",
                    subtitle: vm.sleepDisabled ? "已禁用 (防睡死)" : "已开启 · mode \(max(0, vm.gpu.sleepMode))",
                    isActive: !vm.sleepDisabled,
                    activeColor: .indigo,
                    action: { vm.toggleSleepGuard() }
                )
                QuickTileButton(
                    icon: "cup.and.saucer.fill",
                    title: "保持唤醒",
                    subtitle: vm.keepAwake ? "已开启 (防熄屏)" : "已关闭",
                    isActive: vm.keepAwake,
                    activeColor: .orange,
                    action: { vm.toggleKeepAwake() }
                )
                QuickTileButton(
                    icon: "bolt.circle.fill",
                    title: "开机自启",
                    subtitle: vm.autoStart ? "已开启" : "已关闭",
                    isActive: vm.autoStart,
                    activeColor: .teal,
                    action: { vm.toggleAutoStart() }
                )
            }

            // Battery & Power Card
            CardContainer {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("电源与续航", systemImage: vm.battery.isCharging ? "battery.100.bolt" : "battery.75")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.secondary)
                        Spacer()
                        StatusBadge(text: powerBadgeText, fg: powerBadgeColor.0, bg: powerBadgeColor.1)
                    }

                    HStack(alignment: .firstTextBaseline) {
                        Text("\(vm.battery.percent)%")
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                        Spacer()
                        if vm.battery.cycleCount > 0 {
                            Text("\(vm.battery.cycleCount) 循环")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                    }

                    Text(powerSubtitle)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.primary.opacity(0.10))
                                .frame(height: 6)
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: vm.battery.percent <= 20 ? [.red, .orange] : [.green, .mint],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: max(6, geo.size.width * CGFloat(vm.battery.percent) / 100.0), height: 6)
                        }
                    }
                    .frame(height: 6)
                }
            }

            // Performance & Arc 130T Card
            CardContainer {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Label("性能与核显", systemImage: "cpu")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.secondary)
                        Spacer()
                        let tagText = vm.gpu.rc6En ? "Arc 130T · RC6" : "Arc 130T"
                        StatusBadge(text: tagText, fg: .green, bg: Color.green.opacity(0.15))
                    }

                    HStack {
                        Text(String(format: "CPU %d%%", Int(round(vm.cpuPercent))))
                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        Text("·")
                            .foregroundColor(.secondary)
                        Text("GPU \(vm.gpu.actMHz) MHz")
                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        Spacer()
                        Text(String(format: "%.0f fps", vm.gpuFps))
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .foregroundColor(.secondary)
                    }

                    HStack {
                        Text("频率范围 \(vm.gpu.minMHz)–\(vm.gpu.maxMHz) MHz")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                        Spacer()
                        if vm.gpu.sleepMode >= 0 {
                            Text("S0ix: \(vm.gpu.sleepCycle) 次 / ok \(vm.gpu.sleepPmOk)")
                                .font(.system(size: 10.5))
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }

            // Mode & GPU Min Control Card
            CardContainer {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Label("性能预设与显卡调频", systemImage: "slider.horizontal.3")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.secondary)
                        Spacer()
                        StatusBadge(text: "✓ 实时生效", fg: .green, bg: Color.green.opacity(0.14))
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text("运行模式")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                        HStack(spacing: 6) {
                            SegmentPillButton(title: "性能", icon: "flame.fill", isSelected: vm.activePreset == "turbo") {
                                vm.applyPreset("turbo")
                            }
                            SegmentPillButton(title: "均衡", icon: "scale.3d", isSelected: vm.activePreset == "balanced") {
                                vm.applyPreset("balanced")
                            }
                            SegmentPillButton(title: "续航", icon: "leaf.fill", isSelected: vm.activePreset == "eco") {
                                vm.applyPreset("eco")
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text("核显最低频率 (debug.xegfx_gt_min)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                        HStack(spacing: 6) {
                            SegmentPillButton(title: "800 MHz", icon: nil, isSelected: vm.gpu.minMHz <= 1000) {
                                vm.setGpuMin(800)
                            }
                            SegmentPillButton(title: "1400 MHz", icon: nil, isSelected: vm.gpu.minMHz > 1000 && vm.gpu.minMHz < 2000) {
                                vm.setGpuMin(1400)
                            }
                            SegmentPillButton(title: "2200 MHz", icon: nil, isSelected: vm.gpu.minMHz >= 2000) {
                                vm.setGpuMin(2200)
                            }
                        }
                    }
                }
            }

            // Footer
            HStack {
                StatusBadge(text: vm.osVersion, fg: .secondary, bg: Color.primary.opacity(0.07))
                Spacer()
                Text("@SorasakiHinaHusband")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 2)
        }
        .padding(14)
        .frame(width: 344)
    }
}

// MARK: - AppDelegate (Menu Bar + NSPopover)

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var vm = MonitorViewModel()
    private var timer: Timer?
    private var eventMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = statusItem.button {
            btn.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            btn.title = vm.buildMenuBarTitle()
            btn.action = #selector(togglePopover(_:))
            btn.target = self
        }

        vm.onTitleUpdate = { [weak self] title in
            DispatchQueue.main.async {
                self?.statusItem.button?.title = title
            }
        }

        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        let hosting = NSHostingController(rootView: MonitorPopoverView(vm: vm))
        hosting.view.wantsLayer = true
        popover.contentViewController = hosting

        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.vm.refresh()
        }
        RunLoop.main.add(timer!, forMode: .common)
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let btn = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            vm.refresh()
            popover.show(relativeTo: btn.bounds, of: btn, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
