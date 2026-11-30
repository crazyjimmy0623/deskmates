import AppKit
import IOKit.ps

struct Battery: Equatable {
    var percent: Int
    var charging: Bool      // 插著電（充電中或充飽）

    static func read() -> Battery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let cur = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0
            else { continue }
            let ac = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            return Battery(percent: Int((Double(cur) / Double(max) * 100).rounded()), charging: ac)
        }
        return nil
    }

    var symbol: String {
        if charging { return "battery.100percent.bolt" }
        switch percent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}

// 這台 Mac，加上藍牙配件（AirPods 左右耳取低的那邊＋充電盒、滑鼠、鍵盤、觸控板、手把…）。
// 藍牙的從 system_profiler 讀（約 0.1 秒），放背景；沒連著的（AirPods 在盒子裡打開）只留 pmset 說現在在旁邊的，
// 充電中也看 pmset。iPhone、手錶、iPad 的電量 Mac 上讀不到（系統小工具那套 BatteryCenter 不給一般程式）
struct DeviceBattery: Equatable, Identifiable {
    var id: String
    var name: String
    var symbol: String
    var percent: Int
    var charging: Bool

    static func read() -> [DeviceBattery] {
        var out: [DeviceBattery] = []
        if let b = Battery.read() {
            out.append(DeviceBattery(id: "mac", name: "Mac", symbol: "laptopcomputer", percent: b.percent, charging: b.charging))
        }
        out += bluetooth()
        return out
    }

    /// 跑一個外部程式拿它印的字。最多等 timeout 秒：藍牙卡住時不回來的話，跟它排同一條佇列的音樂鍵、調音量也會一起卡死
    private static func run(_ path: String, _ args: [String], timeout: Double = 5) -> Data {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        // 字讀完、程式結束，兩件都等到才算好（只等其中一件的話，另一件卡住還是會卡死）
        final class Box: @unchecked Sendable { var data = Data() }
        let box = Box(), done = DispatchGroup(), exited = DispatchGroup()
        done.enter(); done.enter(); exited.enter()
        p.terminationHandler = { _ in done.leave(); exited.leave() }
        do { try p.run() } catch { done.leave(); done.leave(); exited.leave(); return Data() }    // 沒開起來：計數歸零（沒歸零就丟掉 group 會當掉）
        DispatchQueue.global(qos: .utility).async {
            box.data = pipe.fileHandleForReading.readDataToEndOfFile()
            done.leave()
        }
        if done.wait(timeout: .now() + timeout) == .timedOut {
            p.terminate()
            if exited.wait(timeout: .now() + 1) == .timedOut, p.isRunning { kill(p.processIdentifier, SIGKILL) }   // 叫不停就硬砍
            return Data()
        }
        return box.data
    }

    // pmset -g accps：「 -AirPods Pro (id=43652103)⇥100%; charging; ...」→ 名字：（幾 %、充電中？）
    private static func nearby() -> [String: (percent: Int, charging: Bool)] {
        let text = String(decoding: run("/usr/bin/pmset", ["-g", "accps"]), as: UTF8.self)
        var out: [String: (percent: Int, charging: Bool)] = [:]
        let re = try! NSRegularExpression(pattern: "^ -(.+?) \\(id=\\d+\\)\\t(\\d+)%; (\\w+)", options: .anchorsMatchLines)
        for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let r1 = Range(m.range(at: 1), in: text), let r2 = Range(m.range(at: 2), in: text),
                  let r3 = Range(m.range(at: 3), in: text) else { continue }
            out[String(text[r1])] = (Int(text[r2]) ?? 0, text[r3] == "charging")
        }
        return out
    }

    private static func bluetooth() -> [DeviceBattery] {
        guard let j = try? JSONSerialization.jsonObject(with: run("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"], timeout: 10)) as? [String: Any],
              let top = (j["SPBluetoothDataType"] as? [[String: Any]])?.first else { return [] }
        let near = nearby()
        let connected = top["device_connected"] as? [[String: Any]] ?? []
        let others = (top["device_not_connected"] as? [[String: Any]] ?? []).filter { $0.keys.contains { near[$0] != nil } }
        var out: [DeviceBattery] = []
        for (entry, isConnected) in connected.map({ ($0, true) }) + others.map({ ($0, false) }) {
            for (name, v) in entry {
                guard let d = v as? [String: Any] else { continue }
                let n = near[name]
                let charging = n?.charging ?? false
                let pct = { (k: String) -> Int? in
                    (d[k] as? NSNumber)?.intValue ?? (d[k] as? String).flatMap {
                        Int($0.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces))
                    }
                }
                let kind = d["device_minorType"] as? String ?? ""
                let sym = symbol(name, kind)
                var main: Int?
                if let l = pct("device_batteryLevelLeft"), let r = pct("device_batteryLevelRight") {
                    main = min(l, r)
                } else {
                    main = pct("device_batteryLevelMain") ?? pct("device_batteryLevel") ?? pct("device_batteryLevelLeft") ?? pct("device_batteryLevelRight")
                }
                if !isConnected, let n { main = n.percent }      // 沒連著的 system_profiler 可能是舊的，看 pmset 現在的
                if let m = main ?? n?.percent {
                    out.append(DeviceBattery(id: name, name: name, symbol: sym, percent: m, charging: charging))
                }
                if let c = pct("device_batteryLevelCase") {
                    out.append(DeviceBattery(id: name + "-case", name: name + L(" 充電盒", " Case"), symbol: "airpods.chargingcase", percent: c, charging: false))
                }
            }
        }
        return out
    }

    private static func symbol(_ name: String, _ kind: String) -> String {
        let n = name.lowercased()
        if n.contains("airpods max") { return "airpodsmax" }
        if n.contains("airpods pro") { return "airpodspro" }
        if n.contains("airpods") { return "airpods" }
        switch kind.lowercased() {
        case "headphones", "headset": return "headphones"
        case "mouse": return "magicmouse"
        case "keyboard": return "keyboard"
        case "trackpad": return "rectangle.and.hand.point.up.left"
        case "gamepad", "joystick": return "gamecontroller"
        default: return "dot.radiowaves.left.and.right"
        }
    }
}
