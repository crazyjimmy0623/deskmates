import DeskArt
import DeskCore
import CoreGraphics
import Foundation

// deskart-check room <dir>: runs <dir>/room-cases.json (made by tools/deskart/record-room.js) through
// DeskArt's RoomEngine on the recording canvas and compares every line with <dir>/room-js.txt: the
// room canvas's calls on the logged frames, where everyone stands every frame, what building says
// and costs, the icons. Then the same scenes on bitmaps: the cached picture against the plain one,
// how fast a frame is, and pictures to look at.

private final class Canon {
    var hash: [String: String] = [:]
    var grads: [String: String] = [:]
    var out: [String] = []
    var main: String? = nil
    var logging = false
    static func fnv(_ s: String) -> String {
        var h: UInt32 = 0x811c9dc5
        for b in s.utf8 { h ^= UInt32(b); h = h &* 0x01000193 }
        return String(h, radix: 16)
    }
    func feed(_ L: String) {
        if L.hasPrefix("new #") { hash[String(L.split(separator: " ")[1].dropFirst())] = Canon.fnv("new"); return }
        if L.hasPrefix("grad#") {
            let sp = L.firstIndex(of: " ")!
            let n = String(L[L.index(L.startIndex, offsetBy: 5)..<sp]), rest = L[L.index(after: sp)...]
            if rest.hasPrefix("stop ") { grads[n] = "\(grads[n] ?? "undefined")|\(rest.dropFirst(5))" }
            return
        }
        if L.hasPrefix("#") {
            let sp = L.firstIndex(of: " ")!
            let id = String(L[L.index(after: L.startIndex)..<sp])
            var op = String(L[L.index(after: sp)...])
            if op.hasPrefix("grad#") {
                let s2 = op.firstIndex(of: " ")!
                grads[String(op[op.index(op.startIndex, offsetBy: 5)..<s2])] = String(op[op.index(after: s2)...])
                return
            }
            if op.hasPrefix("get ") { return }
            for k in ["fillStyle", "strokeStyle"] where op.hasPrefix("set \(k) grad#") {
                op = "set \(k) {\(grads[String(op.dropFirst("set \(k) grad#".count))] ?? "undefined")}"
            }
            if op.hasPrefix("drawImage #") {
                var parts = op.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
                let from = String(parts[1].dropFirst())
                parts[1] = from == main ? "@main" : "@" + (hash[from] ?? "undefined")
                op = parts.joined(separator: " ")
            }
            hash[id] = Canon.fnv("\(hash[id] ?? "undefined")\n\(op)")
            if id == main && logging { out.append(op) }
            return
        }
        if L.hasPrefix("@main ") { main = String(L.dropFirst(6)); return }
        if L == "@log on" { logging = true; return }
        if L == "@log off" { logging = false; return }
        if L.hasPrefix("icon "), L.contains(" #") {
            var parts = L.split(separator: " ").map(String.init)
            parts[2] = "@" + (hash[String(parts[2].dropFirst())] ?? "undefined")
            out.append(parts.joined(separator: " "))
            return
        }
        out.append(L)
    }
}

private func actorOf(_ a: JSONV) -> RoomActor {
    RoomActor(id: a["id"]!.string!, kind: a["kind"]?.string ?? "ai", name: a["name"]?.string ?? "", state: a["state"]?.string ?? "idle",
              station: a["station"]?.string, skin: a["skin"]?.string ?? "office", accessory: a["accessory"]?.string,
              hue: a["hue"]?.number.map { Int($0) }, say: a["say"]?["text"]?.string, label: a["label"]?.string ?? "",
              icon: a["icon"]?.string ?? "", helpers: Int(a["helpers"]?.number ?? 0))
}

private func stateJSON(_ s: RoomBuildState) -> String {
    func b(_ v: Bool) -> JSONV { .bool(v) }
    func n(_ v: Int) -> JSONV { .num(Double(v)) }
    let shelves = JSONV.arr(s.shelves.map { sh in
        .obj([("id", .str(sh.id)), ("name", .str(sh.name)), ("items", .arr(sh.items.map { .obj([("type", .str($0.type)), ("name", .str($0.name)), ("price", n($0.price))]) }))])
    })
    let lands = JSONV.arr(s.house.lands.map { .obj([("n", n($0.n)), ("on", b($0.on)), ("have", b($0.have))]) })
    let plans = JSONV.arr(s.house.plans.map { p in
        .obj([("id", .str(p.id)), ("name", .str(p.name)), ("desc", .str(p.desc)), ("need", n(p.need)), ("fits", b(p.fits)), ("on", b(p.on)),
              ("missing", n(p.missing)), ("total", n(p.total)), ("pay", n(p.pay)), ("back", n(p.back))])
    })
    let tool: JSONV = s.tool.map { .obj([("type", .str($0.type)), ("moving", b($0.moving))]) } ?? .null
    func pieces(_ l: [RoomPiece], price: Bool) -> JSONV {
        .arr(l.map { p in
            .obj([("kind", .str(p.kind)), ("id", .str(p.id)), ("name", .str(p.name))] + (price ? [("price", n(p.price))] : []) + [("have", b(p.have)), ("on", b(p.on))])
        })
    }
    let build = JSONV.obj([("blocks", pieces(s.build.blocks, price: true)), ("floor", pieces(s.build.floor, price: false)), ("wall", pieces(s.build.wall, price: false))])
    return JSONV.obj([("editing", b(s.editing)), ("mode", .str(s.mode)), ("tab", .str(s.tab)), ("tool", tool), ("coins", n(s.coins)),
                      ("shelves", shelves), ("house", .obj([("lands", lands), ("plans", plans)])), ("note", .str(s.note)), ("build", build)]).stringify()
}

/// Runs one scene on an engine. `frame` is told about every frame (index, time, logged or not).
private final class Scene {
    let sc: JSONV
    let e: RoomEngine
    var coins: Int
    var owned: [String]
    var io: [String] = []
    var saved: String? = nil
    var clock: Double
    var seed: Int64
    init(_ sc: JSONV, maker: CanvasMaker) {
        self.sc = sc
        e = RoomEngine(roomJSON: sc["room"]!.string!, maker: maker)
        coins = Int(sc["progress"]!["coins"]!.number!)
        owned = sc["progress"]!["owned"]!.array!.map { $0.string! }
        clock = sc["t0"]!.number!
        seed = Int64(sc["seed"]!.number!)
        e.dpr = 2
        e.timeOfDay = sc["settings"]!["timeOfDay"]!.string!
        e.weatherSetting = sc["settings"]!["weather"]!.string!
        e.ownedSkies = owned.filter { $0.hasPrefix("sky:") }.map { String($0.dropFirst(4)) }.sorted()
        e.coins = { [unowned self] in coins }
        e.owned = { [unowned self] in owned }
        e.spend = { [unowned self] n in io.append("spend \(n)"); coins -= n; return true }
        e.saveRoom = { [unowned self] j in saved = j }
        e.priceOf = { Catalog.priceOf($0) }
        e.itemName = { id in Catalog.items.first { $0.id == id }?.name }
        e.nameOf = { Catalog.nameOf($0) }
        e.random = { [unowned self] in seed = (seed * 16807) % 2147483647; return Double(seed) / 2147483647 }
        e.clock = { [unowned self] in clock }
        e.fit(maxW: sc["limit"]!["w"]!.number!, maxH: sc["limit"]!["h"]!.number!)
    }

    func run(log: (String) -> Void, frame: (Int, Double, Bool) -> Void, fit: () -> Void, icon: (String) -> Void) {
        log("fit \(e.zoom) \(e.width) \(e.height)")
        var k = 0
        for st in sc["steps"]!.array! {
            if let list = st["sync"]?.array {
                log("sync \(list.map { $0["id"]!.string! }.joined(separator: ","))")
                e.sync(list.map(actorOf), now: clock)
            } else if let n = st["run"]?.number {
                let dt = st["dt"]!.number!, every = Int(st["every"]!.number!)
                for i in 0..<Int(n) {
                    clock += dt * 1000
                    e.step(dt: dt, now: clock)
                    log("frame \(k) \(jsNum(clock))")
                    k += 1
                    for l in e.debugLines() { log(l) }
                    frame(k - 1, clock, i % every == 0)
                }
            } else if let t = st["talk"] {
                log("talk \(t["id"]!.string!)")
                e.talk(t["id"]!.string!, to: t["target"]!.string!, duration: t["duration"]!.number!, now: clock)
            } else if st["ufo"] != nil {
                log("ufo")
                e.ufo(now: clock)
            } else if let c = st["coins"]?.number {
                coins = Int(c)
                log("coins \(coins)")
            } else if let f = st["fit"] {
                e.fit(maxW: f["w"]!.number!, maxH: f["h"]!.number!)
                fit()
                log("fit \(e.zoom) \(e.width) \(e.height)")
            } else if let b = st["build"] {
                let op = b["op"]!.string!
                log("build \(op)")
                let x = b["x"]?.number ?? 0, y = b["y"]?.number ?? 0
                switch op {
                case "edit": e.edit(b["on"]?.truthy ?? false)
                case "pick": e.pick(b["type"]?.string ?? "")
                case "flip": e.flip()
                case "erase": e.erase(b["on"]?.truthy ?? false)
                case "hover": e.hover(x, y, shift: b["shift"]?.truthy ?? false)
                case "leave": e.leave()
                case "click": e.click(x, y, button: b["button"]?.number == 2 ? 2 : 0, shift: b["shift"]?.truthy ?? false)
                case "paint": e.paintStyle(b["key"]?.string ?? "", b["id"]?.string ?? "")
                case "block": e.block(b["kind"]?.string ?? "", b["id"]?.string ?? "")
                case "shelf": e.shelf(b["id"]?.string ?? "")
                case "plan": e.plan(b["id"]?.string ?? "", pay: b["pay"]?.number.map { Int($0) }, dry: b["dry"]?.truthy ?? false)
                default: break
                }
            } else if let ids = st["icons"]?.array {
                for id in ids { icon(id.string!) }
            }
            func after() {
                for s in io { log(s) }
                io = []
                if let j = saved { log("save \(j)"); saved = nil }
            }
            after()
            if st["build"] != nil { log("state \(stateJSON(e.state()))"); after() }
            log("coins \(coins)")
        }
    }
}

/// ROOM_PART: only a part, so check-all can run them side by side: "card/k/n" the graphics card on every n-th
/// blueprint from the k-th, "main" all the rest. Not set: everything.
func checkRoom(_ url: URL) -> Int32 {
    let part = ProcessInfo.processInfo.environment["ROOM_PART"] ?? ""
    let card = part.split(separator: "/").map(String.init)
    if card.first == "card" {
        guard card.count == 3, let k = Int(card[1]), let n = Int(card[2]), n > 0, (0..<n).contains(k) else { print("✗ ROOM_PART=card/k/n"); return 2 }
        return gpuSweep(BLUEPRINT_ORDER.enumerated().filter { $0.offset % n == k }.map(\.element)) == 0 ? 0 : 1
    }
    guard part.isEmpty || part == "main" else { print("✗ ROOM_PART: main or card/k/n"); return 2 }
    guard let cases = try? JSONV.parse(String(contentsOf: url.appendingPathComponent("room-cases.json"), encoding: .utf8)),
          let js = try? String(contentsOf: url.appendingPathComponent("room-js.txt"), encoding: .utf8) else { print("no room-cases.json / room-js.txt"); return 2 }
    var mine: [String] = []
    for sc in cases["scenes"]!.array! {
        let rec = CanvasRecorder()
        let S = Scene(sc, maker: rec)
        let canon = Canon()
        func drain() { for l in rec.drain() { canon.feed(l) } }
        func mark(_ s: String) { drain(); canon.feed(s) }
        var main = rec.make(S.e.width, S.e.height)
        // The page draws once as soon as its canvas is sized (room.js layout): at the start, and
        // whenever the room's picture changes size.
        main.imageSmoothingEnabled = false
        S.e.draw(main, now: S.clock)
        mark("@main \((main as! RecordingCanvas).canvasId)")
        S.e.onResize = {
            main = rec.make(S.e.width, S.e.height)
            mark("@main \((main as! RecordingCanvas).canvasId)")
            S.e.draw(main, now: S.clock)
        }
        S.run(log: mark, frame: { _, now, show in
            if main.width != S.e.width || main.height != S.e.height {
                main = rec.make(S.e.width, S.e.height)
                mark("@main \((main as! RecordingCanvas).canvasId)")
            }
            if show { mark("@log on") }
            S.e.draw(main, now: now)
            if show { mark("@log off") }
            drain()
        }, fit: {
            if main.width != S.e.width || main.height != S.e.height {
                main = rec.make(S.e.width, S.e.height)
                mark("@main \((main as! RecordingCanvas).canvasId)")
            }
        }, icon: { id in
            if let c = S.e.iconCanvas(id, now: S.clock) as? RecordingCanvas { mark("icon \(id) #\(c.canvasId) \(c.width) \(c.height)") } else { mark("icon \(id) null") }
        })
        drain()
        mine.append("# scene \(sc["name"]!.string!)")
        mine += canon.out
    }
    try? (mine.joined(separator: "\n") + "\n").write(to: url.appendingPathComponent("room-swift.txt"), atomically: true, encoding: .utf8)
    let theirs = js.split(separator: "\n", omittingEmptySubsequences: false).map(String.init).dropLast()
    var bad = 0
    var scene = ""
    var frames = 0, states = 0, icons = 0, pos = 0
    for i in 0..<max(mine.count, theirs.count) {
        let a = i < mine.count ? mine[i] : "—", b = i < theirs.count ? theirs[i] : "—"
        if b.hasPrefix("# scene") { scene = b }
        if b.hasPrefix("frame ") { frames += 1 } else if b.hasPrefix("state ") { states += 1 } else if b.hasPrefix("icon ") { icons += 1 } else if b.hasPrefix("pos ") { pos += 1 }
        if a != b {
            bad += 1
            if bad <= 6 { let full = ProcessInfo.processInfo.environment["DESKART_FULL"] != nil; print("✗ \(scene) line \(i + 1)\n   swift \(full ? Substring(a) : a.prefix(400))\n   js    \(full ? Substring(b) : b.prefix(400))") }
        }
    }
    if bad == 0 {
        print("✓ room: all \(theirs.count) lines match (\(frames) frames, \(pos) positions, \(states) build states, \(icons) icons)")
    } else {
        print("✗ room: \(bad) of \(theirs.count) lines differ")
    }

    // ---- Logic: who goes where -------------------------------------------------------------
    var logic = 0
    func expect(_ ok: Bool, _ what: String) { print(ok ? "✓ \(what)" : "✗ \(what)"); if !ok { logic += 1 } }
    do {
        let e = RoomEngine(roomJSON: Iso.blueprintRoom("shop", 10).json.stringify(), maker: BitmapMaker())
        var seed: Int64 = 5
        e.random = { seed = (seed * 16807) % 2147483647; return Double(seed) / 2147483647 }
        e.fit(maxW: 560, maxH: 320)
        var now = 1_700_000_000_000.0
        let ai = RoomActor(id: "a", name: "A", state: "work", station: "code"), r = RoomActor(id: "r", kind: "resident", name: "R", state: "sleep")
        let u = RoomActor(id: "u", kind: "user", name: "U")
        e.sync([ai, r, u], now: now)
        func go(_ s: Double) { for _ in 0..<Int(s * 10) { now += 100; e.step(dt: 0.1, now: now) } }
        func at(_ id: String) -> (spot: String?, atStation: Bool, gone: Bool) { let w = e.whereabouts().first { $0.id == id }!; return (w.spot, w.atStation, w.gone) }
        go(30)
        expect(at("a").atStation && ["code", "terminal"].contains(at("a").spot ?? ""), "working at code: sits at a code (or terminal) station")
        expect(at("r").atStation && ["rest", "coffee"].contains(at("r").spot ?? ""), "sleeping: in a bed or on the sofa (rest)")
        expect(at("u").spot == nil, "the user idles about, no station")
        e.sync([RoomActor(id: "a", name: "A", state: "wait"), r, u], now: now)
        go(30)
        expect(at("a").atStation && at("a").spot == "wait", "waiting for approval: goes to the wait spot")
        e.sync([RoomActor(id: "a", name: "A", state: "leaving"), r, u], now: now)
        go(40)
        expect(at("a").gone, "leaving: walks out of the door")
        e.sync([r, u], now: now)
        expect(e.whereabouts().count == 2, "gone from the list: gone from the room")
    }

    // ---- Bitmaps: the cached picture against the plain one; speed; pictures -----------------------
    let outDir = url
    var worst: Float = 0
    var over = 0
    var compared = 0
    var times: [Double] = []
    for sc in cases["scenes"]!.array! {
        let name = sc["name"]!.string!
        let A = Scene(sc, maker: BitmapMaker()), B = Scene(sc, maker: BitmapMaker())
        // B: the plain picture at each logged frame.
        var plain: [Int: [UInt8]] = [:]
        B.run(log: { _ in }, frame: { k, now, show in
            // Drawn every frame like A, so sprites are made on the same frames (a sprite is cached by
            // frame % 8, and a few pieces animate slower than that).
            let c = CanvasBitmap(B.e.width, B.e.height)
            B.e.draw(c, now: now)
            if show { plain[k] = c.bytes() }
        }, fit: {}, icon: { _ in })
        A.run(log: { _ in }, frame: { k, now, show in
            let t0 = Date()
            let img = A.e.render(now: now)
            times.append(Date().timeIntervalSince(t0) * 1000)
            guard show, let img = img, let ref = plain[k] else { return }
            let m = rgbaBytes(img)
            var mx: Float = 0, n = 0
            for i in 0..<min(ref.count, m.count) { let d = abs(Float(m[i]) - Float(ref[i])); mx = max(mx, d); if d > 2 { n += 1 } }
            worst = max(worst, mx); over += n; compared += 1
            if n > 0 && ProcessInfo.processInfo.environment["ROOM_DEBUG"] != nil && !FileManager.default.fileExists(atPath: outDir.appendingPathComponent("debug-fast.png").path) {
                CanvasBitmap.writePNG(img, outDir.appendingPathComponent("debug-fast.png"))
                if let r = CanvasBitmap.image(ref, A.e.width, A.e.height) { CanvasBitmap.writePNG(r, outDir.appendingPathComponent("debug-plain.png")) }
                print("debug: \(name) frame \(k): \(n) values off, max \(mx)")
            }
        }, fit: {}, icon: { _ in })
    }
    let gpuBad = part == "main" ? 0 : gpuSweep(BLUEPRINT_ORDER)
    var shots = roomShots()
    for (n, img) in roomFling() { shots[n] = img }
    let throwsOK = roomThrows()
    for (n, img) in shots { CanvasBitmap.writePNG(img, outDir.appendingPathComponent("\(n).png")) }
    print(over == 0 ? "✓ cached pictures: \(compared) frames, the same as drawing from scratch (largest difference \(Int(worst))/255)"
                    : "✗ cached pictures: \(over) values differ by more than 2/255 over \(compared) frames (largest \(Int(worst))/255)")
    let sortedT = times.sorted()
    if !sortedT.isEmpty { print("  frame times: median \(String(format: "%.1f", sortedT[sortedT.count / 2])) ms, 90% \(String(format: "%.1f", sortedT[sortedT.count * 9 / 10])) ms, max \(String(format: "%.1f", sortedT.last!)) ms over \(times.count) frames") }
    print("  pictures: \(shots.keys.sorted().map { "\($0).png" }.joined(separator: ", ")) in \(outDir.path)")
    return bad == 0 && logic == 0 && over == 0 && gpuBad == 0 && throwsOK ? 0 : 1
}

/// A room picture's bytes as RGBA (the GPU's pictures are BGRA, the order the screen keeps them in).
func rgbaBytes(_ img: CGImage) -> [UInt8] {
    var b = [UInt8](img.dataProvider!.data! as Data)
    let bgra = img.alphaInfo == .premultipliedFirst && img.bitmapInfo.contains(.byteOrder32Little)
    if bgra { for i in stride(from: 0, to: b.count - 3, by: 4) { b.swapAt(i, i + 2) } }
    return b
}

/// The graphics card's light, grade and bloom against drawing from scratch: every blueprint by day,
/// at dusk and at night, clear, in rain and in snow, a few frames each with everyone walking about.
private func gpuSweep(_ rooms: [String]) -> Int {
    let asked = ProcessInfo.processInfo.environment["DESKART_GPU"] == "1"
    guard RoomGPU.available else {
        print(asked ? "✗ graphics card: asked for (DESKART_GPU=1) but Metal is not there" : "- graphics card: none, skipped")
        return asked ? 1 : 0
    }
    let framesBefore = FastFrame.gpuFrames
    let was = FastFrame.useGPU
    FastFrame.useGPU = true
    defer { FastFrame.useGPU = was }
    var worst: Float = 0, over = 0, frames = 0, times: [Double] = []
    for bp in rooms {
        for tod in ["day", "dusk", "night"] {
            for weather in ["clear", "rain", "snow", "aurora", "fireflies", "fireworks", "fullmoon", "bats", "lanterns", "ufo"] { autoreleasepool {   // (each room's graphics-card buffers go when it is done: a tool has no pool of its own)
                func engine() -> RoomEngine {
                    let e = RoomEngine(roomJSON: Iso.blueprintRoom(bp, 10).json.stringify())
                    var seed: Int64 = 7
                    e.random = { seed = (seed * 16807) % 2147483647; return Double(seed) / 2147483647 }
                    e.timeOfDay = tod
                    e.weatherSetting = weather
                    e.fit(maxW: 700, maxH: 600)
                    return e
                }
                let A = engine(), B = engine()
                var now = 1_700_000_000_000.0
                let cast = [RoomActor(id: "user", kind: "user", name: "吉米", skin: "commander", hue: 35),
                            RoomActor(id: "claude:a1", name: "Deskmates", state: "work", station: "code", skin: "knight", hue: 200, label: "Edit", icon: "💻", helpers: 1)]
                A.sync(cast, now: now); B.sync(cast, now: now)
                if weather == "clear" { A.ufo(now: now); B.ufo(now: now) }      // coming in from the right, over the card's picture
                for k in 0..<10 {
                    now += 100
                    A.step(dt: 0.1, now: now); B.step(dt: 0.1, now: now)
                    let t0 = Date()
                    let img = A.render(now: now)
                    times.append(Date().timeIntervalSince(t0) * 1000)
                    let c = CanvasBitmap(B.width, B.height)
                    B.draw(c, now: now)
                    guard k % 3 == 0, let img else { continue }
                    let m = rgbaBytes(img), ref = c.bytes()
                    var n = 0
                    for i in 0..<min(m.count, ref.count) { let d = abs(Float(m[i]) - Float(ref[i])); worst = max(worst, d); if d > 2 { n += 1 } }
                    if n > 0 && over == 0 { print("  first off: \(bp) \(tod) \(weather) frame \(k): \(n) values") }
                    over += n
                    frames += 1
                }
            } }
        }
    }
    let s = times.sorted()
    if FastFrame.gpuFrames - framesBefore < times.count || FastFrame.gpuFailed {
        print("✗ graphics card: only \(FastFrame.gpuFrames - framesBefore) of \(times.count) frames were done on the card")
        return max(1, over)
    }
    print(over == 0 ? "✓ graphics card: \(frames) frames over \(rooms.joined(separator: ", ")) × day/dusk/night × clear/rain/snow/aurora/fireflies/fireworks/fullmoon/bats/lanterns/ufo, the same as drawing from scratch (largest difference \(Int(worst))/255)"
                    : "✗ graphics card: \(over) values differ by more than 2/255 over \(frames) frames (largest \(Int(worst))/255)")
    if !s.isEmpty { print("  frame times: median \(String(format: "%.1f", s[s.count / 2])) ms, 90% \(String(format: "%.1f", s[s.count * 9 / 10])) ms") }
    return over
}

/// Swung about under the pointer and thrown: drawn turned with afterimages, knocked over on landing,
/// slides, gets up, and stands on a tile again with nothing left going on.
private func roomFling() -> [String: CGImage] {
    var out: [String: CGImage] = [:]
    let e = RoomEngine(roomJSON: Iso.blueprintRoom("shop", 10).json.stringify())
    var seed: Int64 = 33
    e.random = { seed = (seed * 16807) % 2147483647; return Double(seed) / 2147483647 }
    e.timeOfDay = "day"
    e.weatherSetting = "clear"
    e.fit(maxW: 900, maxH: 760)
    var now = 1_700_000_000_000.0
    e.sync([RoomActor(id: "user", kind: "user", name: "吉米", skin: "commander", accessory: "partyhat", hue: 35),
            RoomActor(id: "resident:r1", kind: "resident", name: "小貓", skin: "cat")], now: now)
    for _ in 0..<200 { now += 100; e.step(dt: 0.1, now: now) }
    e.grab("user", 0.3, 0.3, now: now)
    // Shaken left and right, fast: the swing goes well past 3 degrees.
    var fx = 0.3
    for i in 0..<40 {
        now += 16; fx += (i / 8) % 2 == 0 ? 0.03 : -0.03
        e.carry("user", fx, 0.3, now: now)
        e.step(dt: 0.016, now: now)
        if i == 20 { out["room-swing"] = e.render(now: now) } else { _ = e.render(now: now) }
    }
    let shaken = e.tags(now: now).first { $0.id == "user" }?.bubble != nil
    // Thrown to the right.
    for _ in 0..<6 { now += 16; fx += 0.04; e.carry("user", fx, 0.32, now: now); e.step(dt: 0.016, now: now); _ = e.render(now: now) }
    e.drop("user", fx, 0.32, now: now)
    var fell = false
    for i in 0..<400 {
        now += 16
        e.step(dt: 0.016, now: now)
        fell = fell || e.tumbling("user")
        if i % 4 == 0 { let img = e.render(now: now); if e.tumbling("user") && out["room-knock"] == nil && i > 60 { out["room-knock"] = img } }
    }
    // A bug for 9 s: it runs off and they catch up with it more than once, then it is gone.
    e.fight("user", until: now + 9000)
    var swats = 0, wasSwat = false, spots = Set<String>()
    for _ in 0..<600 {
        now += 16
        e.step(dt: 0.016, now: now)
        if let b = e.chasing("user", now: now) {
            if b.swat && !wasSwat { swats += 1; if swats == 2 { out["room-bug"] = e.render(now: now) } }
            wasSwat = b.swat
            spots.insert("\(Int(b.x.rounded())),\(Int(b.y.rounded()))")
        }
    }
    print(swats >= 2 && spots.count >= 3 && e.chasing("user", now: now) == nil
          ? "✓ a bug: runs about (\(spots.count) tiles), caught up with \(swats) times, gone at the end"
          : "✗ bug: swatted \(swats) times over \(spots.count) tiles, still there \(e.chasing("user", now: now) != nil)")
    print(shaken && fell && e.settled("user") ? "✓ swung, thrown, knocked over: up and standing on a tile again"
          : "✗ fling: said \(shaken) fell \(fell) settled \(e.settled("user")) \(e.debugLines().first ?? "")")
    return out
}

/// Thrown every which way from all over the room, fast and slow, 60 times: never, in the air or sliding, any
/// of them in a wall or furniture (RoomEngine fits), and standing on a tile again after each.
private func roomThrows() -> Bool {
    let e = RoomEngine(roomJSON: Iso.blueprintRoom("shop", 10).json.stringify())
    var seed: Int64 = 77
    let rnd = { () -> Double in seed = (seed * 16807) % 2147483647; return Double(seed) / 2147483647 }
    e.random = rnd
    e.timeOfDay = "day"
    e.weatherSetting = "clear"
    e.fit(maxW: 900, maxH: 760)
    var now = 1_700_000_000_000.0
    e.sync([RoomActor(id: "user", kind: "user", name: "吉米", skin: "commander", hue: 35),
            RoomActor(id: "resident:r1", kind: "resident", name: "小貓", skin: "cat")], now: now)
    for _ in 0..<100 { now += 100; e.step(dt: 0.1, now: now) }
    var bad = 0, frames = 0, stuck = 0
    for _ in 0..<60 {
        var fx = 0.2 + rnd() * 0.6, fy = 0.15 + rnd() * 0.6
        let a = rnd() * 2 * Double.pi, v = 0.005 + rnd() * 0.05
        e.grab("user", fx, fy, now: now)
        for _ in 0..<6 { now += 16; fx += cos(a) * v; fy += sin(a) * v; e.carry("user", fx, fy, now: now); e.step(dt: 0.016, now: now) }
        e.drop("user", fx, fy, now: now)
        for _ in 0..<500 {
            now += 16
            e.step(dt: 0.016, now: now)
            frames += 1
            for id in ["user", "resident:r1"] where !e.clear(id) { bad += 1 }
            if e.settled("user") { break }
        }
        if !e.standing("user") { stuck += 1 }
    }
    print(bad == 0 && stuck == 0 ? "✓ thrown 60 ways: never in a wall or furniture (\(frames) frames), standing after each"
          : "✗ throws: \(bad) frames in a wall or furniture, \(stuck) not standing after")
    return bad == 0 && stuck == 0
}

/// Pictures to look at: three characters at their places at night, a piece in hand (the see-through
/// ghost on a green footprint), and erase mode with what a click would take away in red.
private func roomShots() -> [String: CGImage] {
    var out: [String: CGImage] = [:]
    let room = Iso.blueprintRoom("shop", 10)
    let e = RoomEngine(roomJSON: room.json.stringify())
    var seed: Int64 = 21
    e.random = { seed = (seed * 16807) % 2147483647; return Double(seed) / 2147483647 }
    e.timeOfDay = "night"
    e.weatherSetting = "clear"
    e.owned = { ["obj:plant", "obj:poster"] }
    e.coins = { 99 }
    e.fit(maxW: 900, maxH: 760)
    var now = 1_700_000_000_000.0
    e.sync([RoomActor(id: "user", kind: "user", name: "吉米", skin: "commander", hue: 35),
            RoomActor(id: "claude:a1", name: "Deskmates", state: "work", station: "code", skin: "knight", hue: 200, label: "Edit", icon: "💻", helpers: 1),
            RoomActor(id: "resident:r1", kind: "resident", name: "小貓", state: "sleep", skin: "cat")], now: now)
    for _ in 0..<400 { now += 100; e.step(dt: 0.1, now: now) }
    out["room-three"] = e.render(now: now)
    // Picked up: the user hangs from the pointer over everything, then lands on a tile they can stand on.
    e.grab("user", 0.5, 0.2)
    for _ in 0..<5 { now += 100; e.step(dt: 0.1, now: now) }
    out["room-carry"] = e.render(now: now)
    e.drop("user", 0.5, 0.75, now: now)
    for _ in 0..<30 { now += 100; e.step(dt: 0.1, now: now) }
    print(e.standing("user") ? "✓ picked up and put down: stands on a tile again" : "✗ carry: \(e.debugLines().first ?? "")")
    out["room-dropped"] = e.render(now: now)
    // The fraction of the picture over a point in the room.
    func at(_ x: Double, _ y: Double, _ z: Double) -> (Double, Double) {
        let p = Iso.project(e.room, x, y, z)
        return (p.x * Double(e.zoom) / Double(e.width), p.y * Double(e.zoom) / Double(e.height))
    }
    e.pick("plant")
    // A tile a plant can go on, that the mouse finds again.
    outer: for t in e.room.tiles.reversed() {
        let f = t.f
        guard Iso.canPlace(e.room, "plant", t.x, t.y, false, f) else { continue }
        let (fx, fy) = at((Double(t.x) + 0.5) * 16, (Double(t.y) + 0.5) * 16, Iso.floorZ(e.room, f))
        e.hover(fx, fy)
        if e.renderer.tileAt(e.room, fx * Double(e.width) / Double(e.zoom), fy * Double(e.height) / Double(e.zoom))?.x == t.x { break outer }
    }
    now += 100
    out["room-ghost"] = e.render(now: now)
    e.erase(true)
    if let i = e.room.objects.firstIndex(where: { $0.type == "bookshelf" }), let fp = Iso.footprint(e.room.objects[i]) {
        let (fx, fy) = at((Double(fp.x) + Double(fp.w) / 2) * 16, (Double(fp.y) + Double(fp.d) / 2) * 16, Iso.floorZ(e.room, e.room.objects[i].f) + 8)
        e.hover(fx, fy)
    }
    now += 100
    out["room-erase"] = e.render(now: now)
    return out
}
