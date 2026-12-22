import DeskArt
import Foundation

// deskart-check iso <dir>: replays <dir>/cases.json (made by tools/deskart/record-iso.js) through
// DeskArt's Iso engine on the recording canvas, and compares every canvas call and every model
// answer with <dir>/iso-js.txt, case by case. Writes iso-swift.txt next to it.

private func moment(_ s: JSONV, _ i: Int, alt: Bool) -> IsoMoment {
    let frame = Int(s["frame"]?.number ?? 0)
    let active = s["active"]?.truthy ?? false
    return IsoMoment(frame: frame + (i >= 0 ? i % 3 : 0), active: alt ? i % 2 == 0 && active : active, hour: s["hour"]?.number ?? .nan,
                     meeting: s["meeting"]?.truthy ?? false, weather: s["weather"]?.string, now: s["now"]?.number)
}

private func topTile(_ room: IsoRoom, _ x: Int, _ y: Int) -> IsoTile? {
    var best: IsoTile? = nil
    for t in room.tiles where t.x == x && t.y == y && (best == nil || room.zones[t.f].z > room.zones[best!.f].z) { best = t }
    return best
}
private func hitAt(_ room: IsoRoom, _ x: Int, _ y: Int, _ face: String) -> Iso.BlockHit? {
    guard let t = topTile(room, x, y) else { return nil }
    return Iso.BlockHit(x: x, y: y, f: t.f, z: room.zones[t.f].z, face: face)
}
private func q(_ s: String?) -> String { s.map { JSONV.str($0).stringify() } ?? "null" }

private func buildRoom(_ spec: JSONV, _ log: inout [String]) -> IsoRoom {
    let make = spec["make"]?.string
    let room: IsoRoom
    if make == "starter" { room = Iso.starterRoom() }
    else if make == "blueprint" {
        if let over = spec["over"] { var none: [String] = []; room = Iso.blueprintRoom(spec["id"]!.string!, ground: buildRoom(over, &none)) }
        else { room = Iso.blueprintRoom(spec["id"]!.string!, Int(spec["n"]!.number!)) }
    }
    else { room = Iso.generateRoom(spec["id"]!.string!) }
    for (i, e) in (spec["edits"]?.array ?? []).enumerated() {
        let a = e.array!
        let op = a[0].string!
        func n(_ k: Int) -> Int { Int(a[k].number!) }
        var r = "null"
        switch op {
        case "placeBlock": r = q(Iso.placeBlock(room, a[1].string!, (n(2), n(3), a[4].number!)))
        case "addTile": r = q(Iso.addTile(room, n(1), n(2), n(3)))
        case "setLand": r = q(Iso.setLand(room, n(1)))
        case "removeTop": r = q(Iso.removeBlock(room, hitAt(room, n(1), n(2), "top")))
        case "stairs": r = q(Iso.placeStairs(room, hitAt(room, n(1), n(2), a[3].string!)))
        case "spiral": r = q(Iso.placeSpiral(room, hitAt(room, n(1), n(2), "top")))
        case "removeFlightAt": r = "\(Iso.removeFlightAt(room, n(1), n(2)))"
        case "place":
            let ok = Iso.canPlace(room, a[1].string!, n(2), n(3), a[4].truthy, n(5))
            if ok { room.objects.append(IsoObject(type: a[1].string!, x: n(2), y: n(3), flip: a[4].truthy, f: n(5))) }
            Iso.resetCells(room)
            r = "\(ok)"
        case "tidy": Iso.tidy(room)
        case "wall":
            let e = a[1].string.map { Iso.WallEdge(plane: $0, at: n(2), u: n(3), f: n(4), x: 0, y: 0) }
            r = q(Iso.toggleWall(room, e, a[5].string!))
        case "dropWalls": room.walls = nil
        case "rail": r = q(Iso.toggleRail(room, a[1].string.map { Iso.WallEdge(plane: $0, at: n(2), u: n(3), f: n(4), x: 0, y: 0) }))
        case "paintTile": r = "\(Iso.paintTile(room, n(1), n(2), n(3), a[4].string))"
        case "clearPaint": Iso.clearPaint(room, n(1))
        case "dropRails": room.rails = nil
        case "dig": r = q(Iso.removeBlock(room, hitAt(room, room.tiles[0].x, room.tiles[0].y, "top")))
        default: break
        }
        log.append("edit \(i) \(op) \(r)")
    }
    return room
}

private func priceOf(_ k: String) -> Double { D(k.utf16.reduce(0) { $0 + Int($1) } % 50 + 1) }
private func D(_ i: Int) -> Double { Double(i) }

private func roomData(_ room: IsoRoom, _ R: IsoRenderer, _ log: inout [String]) {
    let C = Iso.cells(room)
    let L = Iso.derive(room)
    log.append("room \(room.json.stringify())")
    let areas = JSONV.arr(L.areas.map { a in
        .arr([.arr(a.rects.map { .arr($0.map { .num(D($0)) }) }),
              .arr(a.walls.map { w in .arr([.str(w.plane), .num(D(w.at)), .num(D(w.from)), .num(D(w.to)), .num(w.h)] + (w.facade ? [.str("facade")] : [.null, w.style.map { .str($0) } ?? .null])) }), .arr(a.rails.map(\.json))])
    })
    log.append("layout \(L.id) \(areas.stringify())")
    log.append("autoRails \(JSONV.arr(Iso.autoRails(room).map(\.json)).stringify()) floors \(room.tiles.map { Iso.tileFloor(room, $0.f, $0.x, $0.y) ?? "" }.joined(separator: ","))")
    let S = Iso.size(room), o = Iso.origin(room)
    log.append("size \(jsNum(S.w)) \(jsNum(S.h)) origin \(jsNum(o.x)) \(jsNum(o.y))")
    log.append("cells \(JSONV.arr(C.list.map(\.json)).stringify())")
    log.append("links \(JSONV.arr(C.list.map { c in .arr(Iso.neighbours(room, c).map { .num(D($0.id)) }) }).stringify())")
    log.append("walk \(Iso.walkable(room).sorted().map(String.init).joined(separator: ","))")
    let spots = JSONV.arr(Iso.stationSpots(room).map { s in
        .obj([("type", .str(s.type)), ("cell", .num(D(s.cell))), ("x", .num(D(s.x))), ("y", .num(D(s.y))), ("f", .num(D(s.f))),
              ("facing", .num(D(s.facing))), ("sit", s.sit.map { .arr($0.map { .num($0) }) } ?? .null), ("objIndex", .num(D(s.objIndex)))])
    })
    log.append("spots \(spots.stringify())")
    log.append("needs \(JSONV.arr(Iso.needsOf(room).map { .str($0) }).stringify()) cost \(jsNum(Iso.roomCost(room, priceOf))) \(jsNum(Iso.roomCost(room, priceOf, free: 100))) land \(Iso.landOf(room)) \(Iso.landCount(room))")
    log.append("auto \(JSONV.arr(Iso.autoWalls(room).map(\.json)).stringify())")
    log.append("door \(Iso.door(room).map { String($0.id) } ?? "null")")
    for k in 0..<24 {
        let fx = jsMod(D(k * 37 + 11), S.w), fy = jsMod(D(k * 53 + 7), S.h)
        let pb = Iso.pickBlock(room, fx, fy)
        let pk = Iso.pick(room, fx, fy, 32)
        let ta = R.tileAt(room, fx, fy)
        let tw = R.tileAt(room, fx, fy, water: true)
        let wa = R.wallAt(room, fx, fy)
        let ed = R.edgeAt(room, fx, fy)
        log.append("edge \(ed.map { "\($0.plane) \($0.at) \($0.u) \($0.f) \($0.x) \($0.y) \(Iso.wallIndex(room, $0))" } ?? "null")")
        var pbs = "null"
        if let pb = pb {
            pbs = pb.stair.map { "stair \($0.id) \(pb.x) \(pb.y) \(jsNum(pb.z)) \(jsNum(pb.score))" } ?? "\(pb.x) \(pb.y) \(pb.f) \(jsNum(pb.z)) \(pb.face ?? "undefined") \(jsNum(pb.score))"
        }
        log.append("at \(jsNum(fx)) \(jsNum(fy)) pick \(pk.x) \(pk.y) | \(pbs) | \(ta.map { "\($0.x) \($0.y) \($0.f)" } ?? "null") | \(tw.map { "\($0.x) \($0.y) \($0.f)" } ?? "null") | \(wa.map { "\($0.f) \($0.flip) \($0.x) \($0.y)" } ?? "null")")
    }
}

private func jsMod(_ a: Double, _ b: Double) -> Double { a.truncatingRemainder(dividingBy: b) }

private func spriteText(_ sp: IsoSprite) -> String {
    "sprite \(jsNum(sp.ax)) \(jsNum(sp.ay)) \(sp.canvas.width)x\(sp.canvas.height) " + sp.glows.map { "\(jsNum($0.x)),\(jsNum($0.y)),\(jsNum($0.r)),\($0.c),\($0.pool)" }.joined(separator: " ")
}

/// Runs one case; returns its lines (canvas calls, then model answers), like the JS block.
public func isoCase(_ c: JSONV) -> [String] {
    let rec = CanvasRecorder()
    let R = IsoRenderer(maker: rec)
    var log: [String] = []
    switch c["kind"]!.string! {
    case "room":
        let room = buildRoom(c["room"]!, &log)
        roomData(room, R, &log)
        let z = c["z"]!.number!
        let S = Iso.size(room)
        let cv = rec.make(Int(S.w * z), Int(S.h * z))
        let state = c["state"]!
        let alt = c["perObj"]?.string == "alt"
        let extras = (c["extras"]?.array ?? []).map { e -> IsoItem in
            let n = { (k: String) in e[k]!.number! }
            let color = e["color"]!.string!
            let x0 = n("x0"), y0 = n("y0")
            return IsoItem(x0: x0, y0: y0, x1: n("x1"), y1: n("y1"), z0: n("z0"), z1: n("z1")) { g in g.fillStyle = .color(color); g.fillRect(x0 * 10, y0 * 10, 5, 5) }
        }
        R.drawRoom(cv, room, z, { moment(state, $0, alt: alt) }, extras)
        for k in 0..<24 {
            let fx = jsMod(D(k * 41 + 5), S.w), fy = jsMod(D(k * 29 + 13), S.h)
            var ps = "null"
            switch R.pickAt(room, fx, fy, { moment(state, $0, alt: alt) }) {
            case .object(let i): ps = "object \(i)"
            case .stair(let c): ps = "stair \(c.id)"
            case .block(let b): ps = "block \(b.x) \(b.y) \(b.f) \(b.face ?? "undefined")"
            case nil: break
            }
            log.append("pickAt \(jsNum(fx)) \(jsNum(fy)) \(ps) solid \(R.solidAt(room, fx, fy))")
        }
    case "object":
        let st = c["state"]!
        let sp = R.objectSprite(c["type"]!.string!, c["flip"]!.truthy, moment(st, -1, alt: false).withFrame(st))
        log.append(spriteText(sp))
        if c["flip"]!.truthy { log.append(spriteText(st["active"]?.truthy ?? false ? R.tinted(sp) : R.tinted(sp, "rgba(10,200,90,0.5)"))) }
    case "block":
        log.append(spriteText(R.blockSprite(c["id"]!.string!)))
    case "sky":
        let ic = R.skyIcon(c["id"]!.string!)
        log.append("sky \(ic.width)x\(ic.height)")
    default:
        log.append("shelves " + OBJECT_ORDER.map { "\($0):\(Iso.shelfOf($0) ?? "null")" }.joined(separator: " ") + " nope:\(Iso.shelfOf("nope") ?? "null")")
        for ch in ["auto", "clear", "rain", "snow", nil] as [String?] {
            for k in 0..<40 {
                let now = 1700000000000 + D(k) * 7777777777
                log.append("weather \(ch ?? "undefined") \(jsNum(now)) \(IsoRenderer.weatherFor(ch, now) ?? "null")")
            }
        }
        // With skies pulled from the machine: every hour of a few days, so the nights are in it.
        for own in [["aurora"], ["aurora", "fireflies"], ["bats", "fireworks", "fullmoon"]] {
            for k in 0..<120 {
                let now = 1700000000000 + D(k) * 3600000
                log.append("weather auto \(own.joined(separator: ",")) \(jsNum(now)) \(IsoRenderer.weatherFor("auto", now, own) ?? "null")")
            }
        }
    }
    return rec.lines + log
}

private extension IsoMoment {
    /// An object case's state is used as given (no per-object offsets).
    func withFrame(_ s: JSONV) -> IsoMoment { var m = self; m.frame = Int(s["frame"]?.number ?? 0); m.active = s["active"]?.truthy ?? false; return m }
}

public func checkIso(_ url: URL) -> Int32 {
    guard let data = try? String(contentsOf: url.appendingPathComponent("cases.json"), encoding: .utf8),
          let cases = try? JSONV.parse(data)["cases"]?.array,
          let js = try? String(contentsOf: url.appendingPathComponent("iso-js.txt"), encoding: .utf8) else {
        print("missing \(url.path)/cases.json or iso-js.txt (run tools/deskart/record-iso.js)"); return 2
    }
    var blocks: [(String, [String])] = []
    for line in js.split(separator: "\n", omittingEmptySubsequences: true) {
        if line.hasPrefix("# ") { blocks.append((String(line), [])) } else { blocks[blocks.count - 1].1.append(String(line)) }
    }
    guard blocks.count == cases.count else { print("cases.json has \(cases.count) cases, iso-js.txt \(blocks.count)"); return 2 }
    var out: [String] = []
    var bad = 0
    for (i, c) in cases.enumerated() {
        let mine = isoCase(c)
        let (head, theirs) = blocks[i]
        out.append(head)
        out += mine
        if mine != theirs {
            bad += 1
            if bad <= 5 {
                let k = (0..<min(mine.count, theirs.count)).first { mine[$0] != theirs[$0] } ?? min(mine.count, theirs.count)
                func cut(_ s: String) -> String { s.count > 300 ? String(s.prefix(300)) + "…" : s }
                print("✗ case \(i) \(cut(head))\n   line \(k) of \(theirs.count) (swift has \(mine.count))")
                for j in max(0, k - 2)..<k where j < theirs.count { print("     = \(cut(theirs[j]))") }
                print("   swift \(k < mine.count ? cut(mine[k]) : "—")\n   js    \(k < theirs.count ? cut(theirs[k]) : "—")")
            }
        }
    }
    try? (out.joined(separator: "\n") + "\n").write(to: url.appendingPathComponent("iso-swift.txt"), atomically: true, encoding: .utf8)
    renderIsoPNGs(url)
    print(bad == 0 ? "✓ all \(cases.count) cases match" : "\(bad) of \(cases.count) cases differ")
    return bad == 0 ? 0 : 1
}

/// A few rooms through the real bitmap canvas, to look at: iso-<name>.png in the out dir.
public func renderIsoPNGs(_ url: URL) {
    let shots: [(String, IsoRoom, IsoMoment, Double)] = [
        ("shop-day", Iso.generateRoom("shop"), IsoMoment(frame: 1, active: true, hour: 11, now: 1.7e12), 2),
        ("cabin-night", Iso.generateRoom("cabin"), IsoMoment(frame: 2, active: true, hour: 22, now: 1.7e12), 2),
        ("lake-rain", Iso.generateRoom("lake"), IsoMoment(frame: 3, active: true, hour: 15, weather: "rain", now: 1.7e12 + 300), 2),
        ("beach-dusk-petals", Iso.blueprintRoom("beach", 10), IsoMoment(frame: 0, active: false, hour: 18.5, weather: "petals", now: 1.7e12), 2),
        ("starter-snow", Iso.starterRoom(), IsoMoment(frame: 4, active: true, hour: 13, weather: "snow", now: 1.7e12), 3),
    ]
    for (name, room, m, z) in shots {
        let t0 = Date()
        let R = IsoRenderer(maker: BitmapMaker())
        let S = Iso.size(room)
        let c = CanvasBitmap(Int(S.w * z), Int(S.h * z))
        R.drawRoom(c, room, z, { _ in m })
        let ms = Int(Date().timeIntervalSince(t0) * 1000)
        // The dark backdrop goes in last, as in Deskmates' preview, so light falls on the room only.
        c.globalCompositeOperation = "destination-over"
        c.fillStyle = .color("#1b1826")
        c.fillRect(0, 0, Double(c.width), Double(c.height))
        let file = url.appendingPathComponent("iso-\(name).png")
        print("  \(file.path) (\(c.width)x\(c.height), \(ms) ms)")
        c.writePNG(file)
    }
}
