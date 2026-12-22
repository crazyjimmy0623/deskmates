import DeskArt
import DeskCore
import Foundation

// deskart-check bench [night|dusk|day] [clear|rain|snow] [w h] [frames]: how much of a core the room costs,
// drawn the way the app draws it (20 pictures a second, light on the graphics card). The room is the one in
// the save (read, never written) when there is one, the shop blueprint otherwise.

private func cpuSeconds() -> Double {
    var u = rusage()
    getrusage(RUSAGE_SELF, &u)
    return Double(u.ru_utime.tv_sec) + Double(u.ru_utime.tv_usec) / 1e6 + Double(u.ru_stime.tv_sec) + Double(u.ru_stime.tv_usec) / 1e6
}

func benchRoom(_ args: [String]) -> Int32 {
    var a = args
    func take(_ of: [String]) -> String? { if let f = a.first, of.contains(f) { a.removeFirst(); return f }; return nil }
    let tod = take(["night", "dusk", "day"]) ?? "night"
    let weather = take(["clear", "rain", "snow"]) ?? "clear"
    let nums = a.compactMap { Double($0) }.filter { $0.isFinite && $0 >= 1 && $0 <= 100_000 }
    let maxW = nums.count >= 2 ? nums[0] : 585, maxH = nums.count >= 2 ? nums[1] : 550
    let frames = max(1, Int(nums.count == 1 ? nums[0] : nums.count >= 3 ? nums[2] : 200))

    let save = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Deskmates/deskmates.json")
    var roomJSON: String? = nil
    if let d = try? Data(contentsOf: save), let v = try? JSON.parse(d), !v["room"].isNull, let r = try? v["room"].data(pretty: false) {
        roomJSON = String(decoding: r, as: UTF8.self)
    }
    let fromSave = roomJSON != nil
    FastFrame.useGPU = ProcessInfo.processInfo.environment["DESKART_GPU"] != "0"
    let e = RoomEngine(roomJSON: roomJSON ?? Iso.blueprintRoom("shop", 10).json.stringify())
    var seed: Int64 = 11
    e.random = { seed = (seed * 16807) % 2147483647; return Double(seed) / 2147483647 }
    e.dpr = 2
    e.timeOfDay = tod
    e.weatherSetting = weather
    e.fit(maxW: maxW, maxH: maxH)
    var now = 1_700_000_000_000.0
    let cast = [RoomActor(id: "user", kind: "user", name: "you", skin: "knight", hue: 35),
                RoomActor(id: "claude:a1", name: "A", state: "work", station: "code", skin: "office", hue: 200, label: "Edit", icon: "💻", helpers: 1),
                RoomActor(id: "claude:a2", name: "B", state: "think", station: "code", skin: "office", hue: 120)]
    e.sync(cast, now: now)
    // Everyone gets to where they are going first, and the sprites are made.
    for _ in 0..<600 { now += 50; e.step(dt: 0.05, now: now) }
    for _ in 0..<40 { now += 50; autoreleasepool { _ = bench(e, now) } }

    FastFrame.spent = [:]
    var times: [Double] = []
    let c0 = cpuSeconds()
    for _ in 0..<frames {
        now += 50
        let t0 = DispatchTime.now().uptimeNanoseconds
        autoreleasepool { _ = bench(e, now) }
        times.append(Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6)
    }
    let cpu = cpuSeconds() - c0
    let s = times.sorted()
    func f(_ v: Double) -> String { String(format: "%.2f", v) }
    print("room: \(fromSave ? "the save's" : "shop blueprint"), \(e.width)x\(e.height) px, zoom \(e.zoom), \(tod), \(weather), "
          + (FastFrame.useGPU && RoomGPU.available && !FastFrame.gpuFailed ? "graphics card" : "CPU only"))
    print("  a picture: median \(f(s[s.count / 2])) ms, 90% \(f(s[s.count * 9 / 10])) ms, max \(f(s.last!)) ms over \(frames)")
    print("  CPU: \(f(cpu / Double(frames) * 1000)) ms a picture = \(f(cpu / Double(frames) * 20 * 100))% of one core at 20 a second")
    if let spent = FastFrame.spent, !spent.isEmpty {
        for (k, v) in spent.sorted(by: { $0.value > $1.value }) { print("    \(k.padding(toLength: 14, withPad: " ", startingAt: 0)) \(f(v / Double(frames) * 1000)) ms a picture") }
    }
    // Put away (the room window closed) and out again: what it gives back, and how long the first picture takes.
    let full = footprint()
    autoreleasepool { e.forgetPicture(); surfaces.drain() }
    var away = footprint()
    for _ in 0..<20 where away > full / 2 { usleep(100_000); away = footprint() }      // (the card hands its memory back a moment later)
    now += 50
    let t0 = DispatchTime.now().uptimeNanoseconds
    autoreleasepool { _ = bench(e, now) }
    print("  memory: \(f(full)) MB drawing, \(f(away)) MB put away; out again: first picture \(f(Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6)) ms")
    return 0
}

/// What the process takes, as Activity Monitor counts it (MB).
private func footprint() -> Double {
    var i = task_vm_info_data_t()
    var n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let ok = withUnsafeMutablePointer(to: &i) { p in
        p.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) }
    }
    return ok == KERN_SUCCESS ? Double(i.phys_footprint) / 1_048_576 : 0
}

private let surfaces = RoomSurfaces()
private func bench(_ e: RoomEngine, _ now: Double) -> Bool {
    e.frame(now: now, to: surfaces) != nil
}
