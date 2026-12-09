import Foundation

// Building, as the island's room page does it through editor.js: pick a piece from a shelf and put
// it down, pick up what stands and move it for free, flip it, take things away for half back, build
// walls one tile edge at a time, dig and lay ground, put up a blueprint. Points are fractions (0...1) of the room picture.

public struct RoomShelfItem: Equatable, Codable { public var type, name: String; public var price: Int }
public struct RoomShelf: Equatable, Codable { public var id, name: String; public var items: [RoomShelfItem] }
public struct RoomLand: Equatable, Codable { public var n: Int; public var on, have: Bool }
public struct RoomPlan: Equatable, Codable {
    public var id, name, desc: String
    public var need: Int
    public var fits, on: Bool
    public var missing, total, pay, back: Int
}
public struct RoomHouse: Equatable, Codable { public var lands: [RoomLand]; public var plans: [RoomPlan] }
public struct RoomTool: Equatable, Codable { public var type: String; public var moving: Bool }
/// A block, the stairs, or a floor / wall style on the build shelves.
public struct RoomPiece: Equatable, Codable {
    public var kind, id, name: String      // kind: block | stairs | spiral | floor | wall
    public var price: Int
    public var have, on: Bool
}
public struct RoomBuildShelves: Equatable, Codable { public var blocks, floor, wall: [RoomPiece] }
/// islandState() + islandHouse(): everything the island's build buttons show.
public struct RoomBuildState: Equatable, Codable {
    public var editing: Bool
    public var mode: String            // build | erase
    public var tab: String             // the shelf the editor is on (furniture ..., terrain, floor, wall)
    public var tool: RoomTool?
    public var hint: String
    public var coins: Int
    public var shelves: [RoomShelf]
    public var house: RoomHouse
    public var note: String            // what the last land / blueprint press did
    /// What the last click said (built, not enough coins, ...); editor.js shows it in the drawer's hint
    /// and the island never saw it, so it is not part of islandState.
    public var said: String
    public var build: RoomBuildShelves
}

extension RoomEngine {
    enum Tool { case piece(type: String, flip: Bool, orig: IsoObject?) }
    enum Hover { case target(x: Int, y: Int, f: Int, flip: Bool); case pick(Int) }

    static let HINTS: [String: String] = [
        "furniture": "點家具放進房間，按 R 或右下的按鈕轉方向。點房間裡的家具可以搬，右鍵刪掉",
        "lights": "燈都在這裡。點一下放下去（壁燈、串燈、霓虹燈掛到牆上），按 R 轉方向，點放好的可以搬",
        "hang": "點一下掛到牆上，按 R 換另一面牆。點牆上的東西可以搬，右鍵拿掉",
        "yard": "院子、街上、海邊、水上用的。點一下放下去，按 R 轉方向，點放好的可以搬",
        "terrain": "半透明的就是會放下去的位置。點頂面往上疊，點側面往旁邊接，點空地往外鋪地（最大 16×16，超過 64 格每格 8 🪙）",
        "stairs": "發綠光的格子可以放樓梯，點下去會往旁邊比較高的地方爬上去。沒有綠格子？先在地板上疊一塊方塊當高台，樓梯放在它旁邊",
        "spiral": "發綠光的格子可以放旋轉樓梯，一格就能繞上去，最多五層。旁邊要有同高的地板可以走進去",
        "erase": "指到的東西會變紅，點一下就拆掉。疊高的方塊一次拆一層；鋪的地先變回草地，再拆草地就挖空",
        "floor": "選一種地板，點一格換一格；按住 Shift 點，整層一起換",
        "wall": "選一種牆，點地板的邊立一面牆；點同樣的牆拆掉，點別種牆換樣式。欄杆也在這裡，點邊放、再點一次拆",
        "room": "換地、蓋藍圖，或調時間和天氣",
        "plants": "點植物種在草地上，沿外圍種一圈就是背景。點已經種好的可以搬",
    ]
    static let SHELVES: [(String, String)] = [("furniture", "家具"), ("lights", "燈"), ("hang", "掛飾"), ("yard", "戶外"), ("plants", "植物")]
    /// The railing, carried on the wall shelf.
    static let RAIL = "rail"
    static let still = IsoMoment(frame: 0, active: false, hour: 14, meeting: false)

    var toolType: String? { if case .piece(let t, _, _)? = tool { return t }; return nil }
    var toolFlip: Bool { if case .piece(_, let f, _)? = tool { return f }; return false }
    var toolOrig: IsoObject? { if case .piece(_, _, let o)? = tool { return o }; return nil }

    func name(_ id: String) -> String { Words.name(nameOf?(id) ?? itemName(id) ?? id) }
    func ownedOf(_ type: String) -> [String] {
        owned().filter { $0.hasPrefix("\(type):") }.map { String($0.split(separator: ":", omittingEmptySubsequences: false)[1]) }
    }
    func owns(_ id: String) -> Bool { owned().contains(id) }
    func price(_ id: String) -> Double { D(priceOf(id)) }
    func worth(_ r: IsoRoom) -> Double { Iso.roomCost(r, price, free: D(Iso.landFree(owned()))) }
    func locked(_ id: String) -> String { Words.t("還沒解鎖「\(name(id))」，到招募機抽抽看", "Not unlocked yet: \(name(id)). Try your luck at Recruit") }
    static func clone(_ r: IsoRoom) -> IsoRoom { IsoRoom.from(json: r.json) }
    func save() { finishAssembly(); setRoom(room, save: true, relayout: false) }

    // ---- Coins ------------------------------------------------------------------------

    /// Every change that builds or takes away goes through here: what was added costs its price,
    /// what was taken away gives half back, moving is free. Without the coins the room goes back.
    @discardableResult
    func charged(_ change: (IsoRoom) -> String?, free: Bool = false, relayout: Bool = true, ok: String = "") -> Bool {
        let r = room
        let before = worth(r)
        let snapshot = r.json
        func undo(_ why: String) -> Bool {
            r.take(IsoRoom.from(json: snapshot))
            setRoom(r, relayout: relayout)
            hint = why
            said = why
            note = why          // the island shows what the click said too
            return false
        }
        if let err = change(r) { return undo(err) }
        let after = worth(r)
        let amount = free ? 0 : after > before ? after - before : -jsFloor((before - after) / 2)
        if amount > D(coins()) { return undo(Words.t("金幣不夠：要 \(jsNum(amount)) 🪙，手上只有 \(coins()) 🪙", "Not enough coins: it costs \(jsNum(amount)) 🪙 and you have \(coins()) 🪙")) }
        if amount != 0 && !spend(Int(amount)) { return undo(Words.t("金幣不夠：要 \(jsNum(amount)) 🪙，手上只有 \(coins()) 🪙", "Not enough coins: it costs \(jsNum(amount)) 🪙 and you have \(coins()) 🪙")) }
        setRoom(r, save: true, relayout: relayout)
        refresh()
        let paid = amount > 0 ? Words.t("（花了 \(jsNum(amount)) 🪙）", " (spent \(jsNum(amount)) 🪙)") : amount < 0 ? Words.t("（退回 \(jsNum(-amount)) 🪙）", " (\(jsNum(-amount)) 🪙 back)") : ""
        if !ok.isEmpty || !paid.isEmpty { hint = ok + paid; note = ok + paid }
        said = ok + paid
        return true
    }

    func refresh() {
        if !editing { return }
        hint = Words.name(mode == "erase" ? RoomEngine.HINTS["erase"]! : tab == "terrain" && buildTool != "block" ? RoomEngine.HINTS[buildTool]! : RoomEngine.HINTS[tab] ?? "")
    }

    // ---- Where the mouse is ---------------------------------------------------------------

    func finePoint(_ fx: Double, _ fy: Double) -> (x: Double, y: Double) {
        // islandPoint -> canvasPoint -> finePoint, step by step like the page.
        let cw = D(width) / dpr, ch = D(height) / dpr
        let cx = 0 + fx * cw, cy = 0 + fy * ch
        let z = D(zoom)
        return ((cx - 0) * dpr / z, (cy - 0) * dpr / z)
    }

    func target(_ p: (x: Double, y: Double)) -> (x: Int, y: Int, f: Int, flip: Bool)? {
        let def = toolType.flatMap { OBJECTS[$0] }
        if def?.wall == true {
            guard let w = renderer.wallAt(room, p.x, p.y) else { return nil }
            return (w.x, w.y, w.f, w.flip)
        }
        guard let t = renderer.tileAt(room, p.x, p.y, water: def?.onWater ?? false) else { return nil }
        return (t.x, t.y, t.f, toolFlip)
    }

    func objectAt(_ p: (x: Double, y: Double)) -> Int {
        let w = renderer.wallAt(room, p.x, p.y)
        let t = renderer.tileAt(room, p.x, p.y, water: true)
        var found = -1
        for (i, o) in room.objects.enumerated() {
            guard let def = OBJECTS[o.type] else { continue }
            if o.f != (def.wall ? w?.f : t?.f) { continue }
            if def.wall {
                if let w = w, o.flip == w.flip, o.flip ? o.x == w.x : o.y == w.y {
                    let along = o.flip ? o.y : o.x
                    let at = w.flip ? w.y : w.x
                    if at >= along && at < along + def.w { found = i }
                }
                continue
            }
            let f = Iso.footprint(o)!
            if let t = t, t.x >= f.x, t.x < f.x + f.w, t.y >= f.y, t.y < f.y + f.d, found < 0 || !def.flat { found = i }
        }
        return found
    }

    func eraseHit(_ p: (x: Double, y: Double)) -> IsoRenderer.Picked? {
        renderer.pickAt(room, p.x, p.y) { _ in RoomEngine.still }
    }

    /// What deleting it would give back: tried out on a copy of the room.
    func refundOf(_ d: IsoRenderer.Picked) -> Double {
        let copy = RoomEngine.clone(room)
        switch d {
        case .object(let i): copy.objects.remove(at: i)
        case .stair(let c): Iso.removeFlightAt(copy, c.x, c.y)
        case .block(let h): Iso.removeBlock(copy, h)
        }
        return jsFloor(max(0, worth(room) - worth(copy)) / 2)
    }

    static func pickKey(_ d: IsoRenderer.Picked?) -> String {
        // JSON.stringify(doomed && { o, s, b }) as editor.js keys it.
        guard let d = d else { return "null" }
        switch d {
        case .object(let i): return "{\"o\":\(i)}"
        case .stair(let c): return "{\"s\":[\(c.x),\(c.y)]}"
        case .block(let h): return "{\"b\":[\(h.x),\(h.y),\(h.f)]}"
        }
    }

    func eraseDown(_ p: (x: Double, y: Double)) {
        guard let d = eraseHit(p) else { return }
        do {
            let r = room
            var at: (x: Double, y: Double, z: Double)
            var cols = ["#9a9184", "#bdb3a3", "#7a7266"]
            switch d {
            case .object(let i):
                let o = r.objects[i]
                at = (D(o.x) + 0.5, D(o.y) + 0.5, Iso.floorZ(r, o.f))
                if OBJECTS[o.type] != nil { cols = colorsOf(renderer.objectSprite(o.type, o.flip, RoomEngine.still)) }
            case .stair(let c): at = (D(c.x) + 0.5, D(c.y) + 0.5, c.z)
            case .block(let h): at = (D(h.x) + 0.5, D(h.y) + 0.5, h.z)
            }
            later.append { [unowned self] in burst(at.x, at.y, at.z, cols, n: 12, sparkle: 0, dust: 7) }
        }
        switch d {
        case .object(let i):
            let n = name("obj:\(i < room.objects.count ? room.objects[i].type : "undefined")")
            charged({ rr in rr.objects.remove(at: i); return nil }, relayout: false, ok: Words.t("已刪除：\(n)", "Removed: \(n)"))
        case .stair(let c):
            charged({ rr in Iso.removeFlightAt(rr, c.x, c.y); return nil }, ok: Words.t("已刪除樓梯", "Stairs removed"))
        case .block(let h):
            charged({ rr in Iso.removeBlock(rr, h) }, ok: Words.t("已拆掉一格", "One block removed"))
        }
        doomed = eraseHit(p)
    }

    // The mouse moving over the picture (editor.js canvas mousemove, outside the terrain tab).
    func mouseMove(_ p: (x: Double, y: Double)) {
        if !editing { return }
        if mode == "erase" {
            // Picking reads sprite pixels, so it waits for the frame (flushed after each island call).
            eraseMove = p
            return
        }
        if tab == "terrain" {
            buildHover = buildHit(p)
            buildStairs = buildTool == "stairs" || buildTool == "spiral" ? stairGhost(buildHover, buildTool) : nil
            // Told when the mouse reaches another tile, not every frame, so what a click said
            // ("not enough coins", "built") stays up until you move on.
            let h = buildHover
            let key = buildStairs != nil ? "\(h?.x ?? -1),\(h?.y ?? -1),\(h?.f ?? -1),\(h?.face ?? "")" : ""
            if !key.isEmpty && key != buildHintKey {
                hint = Words.name(buildStairs?.steps.isEmpty == false ? RoomEngine.HINTS[buildTool]! : buildStairs?.err ?? RoomEngine.HINTS[buildTool]!)
            }
            buildHintKey = key
            return
        }
        if tab == "wall" {
            edgeHover = renderer.edgeAt(room, p.x, p.y)
            return
        }
        if tab == "floor" {
            let at = renderer.tileAt(room, p.x, p.y)
            zoneHover = shiftKey ? at?.f : nil
            tileHover = shiftKey ? nil : at
            return
        }
        if toolType != nil {
            if let t = target(p) { hover = .target(x: t.x, y: t.y, f: t.f, flip: t.flip) } else { hover = nil }
        } else {
            hover = .pick(objectAt(p))
        }
    }

    // The frame after: what is under the mouse in erase mode, and what deleting it gives back.
    func flushFrame() {
        guard let e = eraseMove else { return }
        if mode == "erase" {
            doomed = eraseHit(e)
            let key = RoomEngine.pickKey(doomed)
            if key != eraseKey {
                eraseKey = key
                hint = doomed.map { Words.t("點一下刪掉，退回 \(jsNum(refundOf($0))) 🪙", "Click to remove and get \(jsNum(refundOf($0))) 🪙 back") } ?? Words.name(RoomEngine.HINTS["erase"]!)
            }
        }
        eraseMove = nil
    }

    // ---- Building the house itself (the 方塊 / 地板 / 牆 shelves) --------------------------------

    /// The block face under the mouse, or bare ground when there is none.
    func buildHit(_ p: (x: Double, y: Double)) -> Iso.BlockHit {
        if let hit = Iso.pickBlock(room, p.x, p.y) { return hit }
        let g = Iso.pick(room, p.x, p.y, 0)
        return Iso.BlockHit(x: g.x, y: g.y, z: 0, ground: true)
    }
    /// The stairs that would go in for this face: built on a copy, then the new steps picked out.
    func stairGhost(_ hit: Iso.BlockHit?, _ kind: String) -> (room: IsoRoom?, steps: [IsoCell], err: String?) {
        let copy = RoomEngine.clone(room)
        if let err = kind == "spiral" ? Iso.placeSpiral(copy, hit) : Iso.placeStairs(copy, hit) { return (nil, [], err) }
        let had = Set(Iso.cells(room).list.filter { $0.kind == "stair" }.map { "\($0.x),\($0.y)" })
        return (copy, Iso.cells(copy).list.filter { $0.kind == "stair" && !had.contains("\($0.x),\($0.y)") }, nil)
    }
    /// Every tile stairs of this kind could start from, worked out once per layout: a top no solid
    /// block covers, with something higher beside it to climb to.
    func stairSpots(_ kind: String) -> [(x: Int, y: Int, z: Double)] {
        let r = room
        let lay = Iso.derive(r)
        let key = "\(lay.id)|\(kind)"
        if stairSpotsCache.key == key { return stairSpotsCache.list }
        let busy = Set(Iso.cells(r).list.filter { $0.kind == "stair" }.map { xyKeyPub($0.x, $0.y) })
        var list: [(x: Int, y: Int, z: Double)] = []
        for t in r.tiles {
            guard t.f < r.zones.count else { continue }
            let zn = r.zones[t.f]
            if zn.kind == "water" || busy.contains(xyKeyPub(t.x, t.y)) || lay.higher(t.x, t.y, zn.z) { continue }
            let hit = Iso.BlockHit(x: t.x, y: t.y, f: t.f, z: zn.z, face: "top")
            if case .plan = kind == "spiral" ? Iso.spiralPlan(r, hit) : Iso.stairPlan(r, hit) { list.append((t.x, t.y, zn.z)) }
        }
        stairSpotsCache = (key, list)
        return list
    }
    func xyKeyPub(_ x: Int, _ y: Int) -> String { "\(x),\(y)" }
    func targetOf(_ hit: Iso.BlockHit?) -> (x: Int, y: Int, z: Double)? {
        guard let hit else { return nil }
        return hit.ground ? (hit.x, hit.y, 0) : Iso.blockTarget(hit)
    }

    func terrainDown(_ p: (x: Double, y: Double), _ button: Int) {
        let hit = buildHit(p)
        if button != 0 { return }
        if buildTool == "stairs" || buildTool == "spiral" {
            let spiral = buildTool == "spiral"
            let steps = stairGhost(hit, buildTool).steps
            let done = charged({ rr in spiral ? Iso.placeSpiral(rr, hit) : Iso.placeStairs(rr, hit) },
                               ok: spiral ? Words.t("旋轉樓梯蓋好了", "Spiral stairs built") : Words.t("樓梯蓋好了", "Stairs built"))
            if done {
                for (i, c) in steps.enumerated() { burst(D(c.x) + 0.5, D(c.y) + 0.5, c.z, RoomEngine.STAIR_COLORS, n: 8, at: D(i) * 55, sparkle: 1, dust: 3) }
            }
            return
        }
        let t = targetOf(hit)
        let id = buildBlock
        if charged({ rr in Iso.placeBlock(rr, id, t) }), let t {
            let tz = BLOCKS[id]?["kind"]?.string == "water" ? 0 : t.z
            burst(D(t.x) + 0.5, D(t.y) + 0.5, tz, blockColors(id), n: 16, sparkle: 3, dust: 6)
        }
    }

    /// The storey under the mouse (its floor).
    func storeyAt(_ p: (x: Double, y: Double)) -> Int? { renderer.tileAt(room, p.x, p.y)?.f }

    /// Walls go up one tile edge at a time: the edge pointed at gets a wall of the style in hand, or
    /// loses the one standing there if it is the same.
    func wallDown(_ p: (x: Double, y: Double)) {
        guard let id = paint["wall"] else { note = Words.t("先選一種牆", "Pick a wall first"); hint = note; return }
        if id == RoomEngine.RAIL {
            // Railings are free and need no unlocking: put one up, or take it down.
            guard let edge = renderer.edgeAt(room, p.x, p.y) else { return }
            let had = Iso.railIndex(room, edge) >= 0
            if charged({ rr in Iso.toggleRail(rr, edge) }, free: true, ok: had ? Words.t("拆掉欄杆", "Railing taken down") : Words.t("放了欄杆", "Railing put up")) {
                let (mx, my) = edge.plane == "x" ? (D(edge.at), D(edge.u) + 0.5) : (D(edge.u) + 0.5, D(edge.at))
                burst(mx, my, Iso.floorZ(room, edge.f) + (had ? 4 : 12), ["#8a5a3a", "#c08a56", "#e0b080"], n: 8, sparkle: had ? 0 : 1, dust: 3)
            }
            note = hint
            return
        }
        if !owns("wall:\(id)") { note = locked("wall:\(id)"); hint = note; return }
        guard let edge = renderer.edgeAt(room, p.x, p.y) else { return }
        let i = Iso.wallIndex(room, edge)
        let was = i >= 0 ? room.walls?[i].style : nil
        let ok = was == id ? Words.t("拆掉一面牆", "One wall taken down") : was != nil ? Words.t("換成「\(name("wall:\(id)"))」", "Now \(name("wall:\(id)"))") : ""
        if charged({ rr in Iso.toggleWall(rr, edge, id) }, ok: ok) {
            let z = Iso.floorZ(room, edge.f)
            let (mx, my) = edge.plane == "x" ? (D(edge.at), D(edge.u) + 0.5) : (D(edge.u) + 0.5, D(edge.at))
            let d = WALLS[id]
            burst(mx, my, z + (was == id ? 8 : 30), [d?.base, d?.trim, d?.cap].compactMap { $0 }.filter { !$0.isEmpty }, n: 12, sparkle: was == id ? 0 : 2, dust: 5)
        }
        note = hint
    }

    /// Floors and walls: a style is painted onto a whole storey (a zone).
    func paintZone(_ key: String, _ f: Int, _ id: String) -> Bool {
        let r = room
        guard f < r.zones.count, r.zones[f][key]?.string != id else { return false }
        r.zones[f][key] = .str(id)
        setRoom(r, save: true)
        let z = Iso.floorZ(r, f)
        let cols = key == "floor" ? [FLOORS[id]?.base, FLOORS[id]?.base].compactMap { $0 } : [WALLS[id]?.base, WALLS[id]?.trim, WALLS[id]?.base].compactMap { $0 }
        let ts = r.tiles.filter { $0.f == f }
        if key == "floor" {
            wave(ts.map { (x: $0.x, y: $0.y, z: z) }, cols, n: 4, flash: true)
        } else if let minX = ts.map(\.x).min(), let minY = ts.map(\.y).min() {
            // The walls stand along the back edges of the storey.
            wave(ts.filter { $0.x == minX || $0.y == minY }.map { (x: $0.x, y: $0.y, z: z + 28) }, cols, step: 34, n: 6)
        }
        return true
    }
    /// Floors: one tile at a time, or with Shift the whole storey.
    func paintDown(_ p: (x: Double, y: Double)) {
        if tab == "wall" { wallDown(p); return }
        guard let id = paint[tab] else { note = Words.t("先選一樣下面的樣式", "Pick a style below first"); return }
        guard let at = renderer.tileAt(room, p.x, p.y) else { return }
        let nm = name("floor:\(id)")
        if shiftKey {
            // The whole storey: its own style changes and every tile painted on its own there follows.
            let had = room.paint?.contains { Int($0.0.split(separator: ",").last ?? "") == at.f } ?? false
            Iso.clearPaint(room, at.f)
            if paintZone("floor", at.f, id) || had {
                if had {
                    save()
                    let z = Iso.floorZ(room, at.f)
                    wave(room.tiles.filter { $0.f == at.f }.map { (x: $0.x, y: $0.y, z: z) }, [FLOORS[id]?.base].compactMap { $0 }, n: 4, flash: true)
                }
                let zn = room.zones[at.f].name
                note = Words.t("\(zn.isEmpty ? "這層" : Words.name(zn))整層換成「\(nm)」了", "\(zn.isEmpty ? "This storey" : Words.name(zn)) is now all \(nm)")
            }
        } else if Iso.paintTile(room, at.x, at.y, at.f, id) {
            save()
            let b = FLOORS[id]?.base
            burst(D(at.x) + 0.5, D(at.y) + 0.5, Iso.floorZ(room, at.f), [b, b].compactMap { $0 }, n: 8, sparkle: 1, dust: 3)
            note = Words.t("這格換成「\(nm)」了", "This tile is now \(nm)")
        }
        if !note.isEmpty { hint = note }
    }

    // A white outline round tile (x, y) at height h, in device pixels.
    func outline(_ ctx: Ctx2D, _ z: Double, _ x: Int, _ y: Int, _ h: Double) {
        func P(_ px: Int, _ py: Int) -> (Double, Double) { let q = renderer.project(room, D(px) * TU, D(py) * TU, h); return (q.x * z, q.y * z) }
        ctx.strokeStyle = .color("#ffffff")
        ctx.lineWidth = max(1, z)
        ctx.beginPath()
        for (i, p) in [P(x, y), P(x + 1, y), P(x + 1, y + 1), P(x, y + 1)].enumerated() { if i > 0 { ctx.lineTo(p.0, p.1) } else { ctx.moveTo(p.0, p.1) } }
        ctx.closePath()
        ctx.stroke()
    }

    // Whatever is being carried goes back where it was.
    func cancelMove() {
        if let o = toolOrig {
            room.objects.append(o)
            setRoom(room, relayout: false)
        }
        tool = nil
    }

    func mouseDown(_ p: (x: Double, y: Double), _ button: Int) {
        if !editing { return }
        finishAssembly()
        if mode == "erase" { if button == 0 || button == 2 { eraseDown(p) }; return }
        if tab == "terrain" { terrainDown(p, button); return }
        if tab == "floor" || tab == "wall" { if button == 0 { paintDown(p) }; return }
        let r = room
        if button == 2 {
            if tool != nil {
                cancelMove()
                save()
            } else {
                let i = objectAt(p)
                if i >= 0 { charged({ rr in rr.objects.remove(at: i); return nil }, relayout: false, ok: Words.t("已刪除", "Removed")) }
            }
            refresh()
            return
        }
        if button != 0 { return }
        if let type = toolType {
            if let t = target(p), Iso.canPlace(r, type, t.x, t.y, t.flip, t.f) {
                let moving = toolOrig != nil
                let placed = charged({ rr in rr.objects.append(IsoObject(type: type, x: t.x, y: t.y, flip: t.flip, f: t.f)); return nil },
                                     free: moving, relayout: false)
                if placed, let def = OBJECTS[type], let fp = Iso.footprint(IsoObject(type: type, x: t.x, y: t.y, flip: t.flip, f: t.f)) {
                    let h = Iso.floorZ(r, t.f) + (def.wall ? 26 : 0)
                    burst(D(fp.x) + D(fp.w) / 2, D(fp.y) + D(fp.d) / 2, h, colorsOf(renderer.objectSprite(type, t.flip, RoomEngine.still)),
                          n: moving ? 6 : 12, sparkle: moving ? 1 : 3, dust: def.wall ? 0 : 5)
                }
                if placed && moving { tool = nil }
                refresh()
            }
            return
        }
        let i = objectAt(p)
        if i >= 0 {
            let o = r.objects.remove(at: i)
            tool = .piece(type: o.type, flip: o.flip, orig: IsoObject(type: o.type, x: o.x, y: o.y, flip: o.flip, f: o.f))
            tab = Iso.shelfOf(o.type) ?? "furniture"
            // Not saved while it is in hand: quitting halfway leaves it where it stood.
            setRoom(r, relayout: false)
            refresh()
        }
    }

    func setEditing(_ on: Bool) {
        if editing == on { return }
        finishAssembly()
        editing = on
        buildHover = nil
        if !on { cancelMove() }
        tool = nil
        doomed = nil
        mode = "build"
        if !on { save() }
        refresh()
    }

    // ---- Putting a whole room up (blueprints) ------------------------------------------------

    /// A whole room in place of yours: every piece unlocked, paid in full, what stands now comes
    /// down for half back. `missing` lists what isn't unlocked yet; `pay` can be negative. The ground
    /// is kept, not taken down: only squares past what you have (and past the free ones) are paid for.
    func replaceBill(_ now: IsoRoom, _ next: IsoRoom) -> (missing: [String], total: Double, back: Double, pay: Double, short: Bool) {
        let have = owned()
        let missing = Iso.needsOf(next).filter { itemName($0) != nil && !have.contains($0) }
        let had = max(Iso.landCount(now), Iso.landFree(have))
        let total = Iso.roomCost(next, price, free: .infinity) + D(max(0, Iso.landCount(next) - had)) * price("land")
        let back = jsFloor(Iso.roomCost(now, price, free: .infinity) / 2)
        return (missing, total, back, total - back, total - back > D(coins()))
    }
    func missingText(_ missing: [String], _ n: Int) -> String {
        Words.t("還缺：\(missing.prefix(n).map { name($0) }.joined(separator: "、"))\(missing.count > n ? " 等 \(missing.count) 樣" : "")",
                "Missing: \(missing.prefix(n).map { name($0) }.joined(separator: ", "))\(missing.count > n ? " and more (\(missing.count) in all)" : "")")
    }
    func needOf(_ id: String) -> Int {
        if let n = extents[id] { return n }
        let e = Iso.extentOf(Iso.generateRoom(id))
        extents[id] = max(e.w, e.d)
        return extents[id]!
    }

    // The island asks first (its own two-tap button), so no confirm box here.
    func islandPlan(_ id: String, pay: Int?, dry: Bool) {
        guard let bp = BLUEPRINTS[id] else { return }
        let bpName = Words.name(bp["name"]?.string ?? id)
        let built = Iso.blueprintRoom(id, ground: room)
        let now = replaceBill(room, built)
        if !now.missing.isEmpty { note = Words.t("\(missingText(now.missing, 6))，抽到才能蓋", "\(missingText(now.missing, 6)). Recruit them before building"); return }
        if now.short { note = Words.t("金幣不夠：要 \(jsNum(now.pay)) 🪙，手上只有 \(coins()) 🪙", "Not enough coins: it costs \(jsNum(now.pay)) 🪙 and you have \(coins()) 🪙"); return }
        if dry { return }
        if let pay = pay, now.pay != D(pay) { note = Words.t("價錢變成 \(jsNum(now.pay)) 🪙了，再確認一次", "The price is now \(jsNum(now.pay)) 🪙. Confirm again"); return }
        cancelMove()
        tool = nil
        if now.pay != 0 && !spend(Int(now.pay)) { note = Words.t("金幣不夠：要 \(jsNum(now.pay)) 🪙，手上只有 \(coins()) 🪙", "Not enough coins: it costs \(jsNum(now.pay)) 🪙 and you have \(coins()) 🪙"); return }
        setRoom(built, save: true)
        assemble(built)
        note = Words.t("「\(bpName)」蓋好了\(now.pay > 0 ? "（花了 \(jsNum(now.pay)) 🪙）" : now.pay < 0 ? "（退回 \(jsNum(-now.pay)) 🪙）" : "")",
                       "\(bpName) is built\(now.pay > 0 ? " (spent \(jsNum(now.pay)) 🪙)" : now.pay < 0 ? " (\(jsNum(-now.pay)) 🪙 back)" : "")")
    }

    // ---- The island's buttons ---------------------------------------------------------------

    /// What the build buttons show now.
    public var buildState: RoomBuildState {
        let shelves = RoomEngine.SHELVES.map { id, nm in
            RoomShelf(id: id, name: Words.name(nm), items: ownedOf("obj").filter { Iso.shelfOf($0) == id }.map { RoomShelfItem(type: $0, name: name("obj:\($0)"), price: priceOf("obj:\($0)")) })
        }
        let inCatalog = { [itemName] (id: String) in itemName(id) != nil }
        let blocks = (BLOCKS.entries ?? []).map(\.0).filter { inCatalog("block:\($0)") }.map { id in
            RoomPiece(kind: "block", id: id, name: name("block:\(id)"), price: priceOf("block:\(id)"), have: owns("block:\(id)"),
                      on: tab == "terrain" && buildTool == "block" && buildBlock == id)
        } + ["stairs", "spiral"].map { id in
            RoomPiece(kind: id, id: id, name: name("block:\(id)"), price: priceOf("block:\(id)"), have: owns("block:\(id)"), on: tab == "terrain" && buildTool == id)
        }
        func styles(_ key: String) -> [RoomPiece] {
            (key == "wall" ? [RoomPiece(kind: "wall", id: RoomEngine.RAIL, name: Words.name("欄杆"), price: 0, have: true, on: tab == "wall" && paint["wall"] == RoomEngine.RAIL)] : [])
            + (key == "floor" ? FLOOR_ORDER : WALL_ORDER).filter { inCatalog("\(key):\($0)") }.map { id in
                RoomPiece(kind: key, id: id, name: name("\(key):\(id)"), price: 0, have: owns("\(key):\(id)"), on: tab == key && paint[key] == id)
            }
        }
        let stairErr = tab == "terrain" && buildTool != "block" ? buildStairs?.err ?? "" : ""
        return RoomBuildState(editing: editing, mode: mode, tab: tab, tool: toolType.map { RoomTool(type: $0, moving: toolOrig != nil) },
                              hint: editing ? hint : "", coins: coins(), shelves: shelves, house: house, note: note.isEmpty ? stairErr : note, said: said,
                              build: RoomBuildShelves(blocks: blocks, floor: styles("floor"), wall: styles("wall")))
    }

    /// The 房子 shelf: the blueprints, with what each would cost now (built on the ground there is).
    public var house: RoomHouse {
        let r = room
        let plans = BLUEPRINT_ORDER.map { id -> RoomPlan in
            let bp = BLUEPRINTS[id]!
            let bill = replaceBill(r, Iso.blueprintRoom(id, ground: r))
            return RoomPlan(id: id, name: Words.name(bp["name"]?.string ?? id), desc: Words.name(bp["desc"]?.string ?? ""), need: needOf(id), fits: true, on: r.blueprint == id,
                            missing: bill.missing.count, total: Int(bill.total), pay: Int(bill.pay), back: Int(bill.back))
        }
        return RoomHouse(lands: [], plans: plans)
    }

    /// Building on or off.
    @discardableResult public func edit(_ on: Bool) -> RoomBuildState { op { setEditing(on) } }
    /// Take a piece from a shelf (it follows the mouse until put down).
    @discardableResult public func pick(_ type: String) -> RoomBuildState {
        op {
            if !editing { setEditing(true) }
            mode = "build"
            cancelMove()
            tool = OBJECTS[type] != nil && owns("obj:\(type)") ? .piece(type: type, flip: false, orig: nil) : nil
            if tool != nil { tab = Iso.shelfOf(type) ?? "furniture" }
        }
    }
    /// Turn the piece in hand the other way.
    @discardableResult public func flip() -> RoomBuildState {
        op { if case .piece(let t, let f, let o)? = tool { tool = .piece(type: t, flip: !f, orig: o) } }
    }
    /// Erase mode on or off (what the mouse is over turns red; a click takes it away for half back).
    @discardableResult public func erase(_ on: Bool) -> RoomBuildState {
        op {
            if !editing { setEditing(true) }
            cancelMove()
            tool = nil
            mode = on ? "erase" : "build"
        }
    }
    /// A block, the stairs or the spiral stairs in hand: clicks on the house build with it.
    @discardableResult public func block(_ kind: String, _ id: String) -> RoomBuildState {
        op {
            if !editing { setEditing(true) }
            mode = "build"
            cancelMove()
            tool = nil
            tab = "terrain"
            let k = kind == "stairs" || kind == "spiral" ? kind : "block"
            let lockId = k == "block" ? "block:\(id)" : "block:\(k)"
            if !owns(lockId) { note = locked(lockId); return }
            if k == "block", BLOCKS[id] != nil { buildBlock = id; buildTool = "block" } else { buildTool = k }
        }
    }
    /// A floor or wall style in hand: a click on a storey paints it.
    @discardableResult public func paintStyle(_ key: String, _ id: String) -> RoomBuildState {
        op {
            if !editing { setEditing(true) }
            mode = "build"
            cancelMove()
            tool = nil
            let k = key == "wall" ? "wall" : "floor"
            tab = k
            zoneHover = nil
            edgeHover = nil
            tileHover = nil
            if !(k == "wall" && id == RoomEngine.RAIL) && !owns("\(k):\(id)") { note = locked("\(k):\(id)"); return }
            paint[k] = id
        }
    }
    /// The bar moved to another shelf: what was in hand goes back.
    @discardableResult public func shelf(_ id: String) -> RoomBuildState {
        op {
            guard editing else { return }
            cancelMove()
            tool = nil
            hover = nil
            zoneHover = nil
            edgeHover = nil
            tileHover = nil
            buildHover = nil
            buildStairs = nil
            tab = ["terrain", "floor", "wall"].contains(id) || RoomEngine.SHELVES.contains(where: { $0.0 == id }) ? id : "furniture"
        }
    }
    /// The mouse over the picture, (fx, fy) in 0...1 of it.
    /// `shift`: Shift held (a floor click then repaints the whole storey).
    @discardableResult public func hover(_ fx: Double, _ fy: Double, shift: Bool = false) -> RoomBuildState {
        op(keepNote: true) { if editing { shiftKey = shift; mouseMove(finePoint(clamp01(fx), clamp01(fy))) } }
    }
    /// The mouse left the picture.
    @discardableResult public func leave() -> RoomBuildState {
        op(keepNote: true) { hover = nil; doomed = nil; buildHover = nil; zoneHover = nil; edgeHover = nil; tileHover = nil }
    }
    /// A click on the picture: put the piece down, pick one up, or (erase mode / right button) take it away.
    @discardableResult public func click(_ fx: Double, _ fy: Double, button: Int = 0, shift: Bool = false) -> RoomBuildState {
        op {
            guard editing else { return }
            shiftKey = shift
            let p = finePoint(clamp01(fx), clamp01(fy))
            mouseMove(p)
            if mode == "erase" { doomed = eraseHit(p) } // the hover pick waits a frame
            mouseDown(p, button == 2 ? 2 : 0)
        }
    }
    /// The build buttons' state, as after any island call (the hint as the editor would show it).
    @discardableResult public func state() -> RoomBuildState { op(keepNote: true) {} }
    /// Put up a blueprint. `pay`: what the island showed when the user confirmed; `dry`: only say why not.
    @discardableResult public func plan(_ id: String, pay: Int? = nil, dry: Bool = false) -> RoomBuildState { op { islandPlan(id, pay: pay, dry: dry) } }

    func clamp01(_ v: Double) -> Double { v.isNaN ? 0 : min(1, max(0, v)) }

    func op(keepNote: Bool = false, _ body: () -> Void) -> RoomBuildState {
        if !keepNote { note = ""; said = "" }
        body()
        refresh()
        flushFrame()
        let run = later
        later = []
        for f in run { f() }
        return buildState
    }

    // ---- The ghost and the red (editor.js onDrawTop) -------------------------------------------

    // A see-through block from z0 down to z1 at tile (x, y), in device pixels.
    func ghost(_ ctx: Ctx2D, _ z: Double, _ x: Int, _ y: Int, _ z0: Double, _ z1: Double, _ color: String) {
        func P(_ px: Int, _ py: Int, _ pz: Double) -> (Double, Double) { let q = renderer.project(room, D(px) * TU, D(py) * TU, pz); return (q.x * z, q.y * z) }
        let faces = [
            [P(x, y, z0), P(x + 1, y, z0), P(x + 1, y + 1, z0), P(x, y + 1, z0)],
            [P(x, y + 1, z0), P(x + 1, y + 1, z0), P(x + 1, y + 1, z1), P(x, y + 1, z1)],
            [P(x + 1, y, z0), P(x + 1, y + 1, z0), P(x + 1, y + 1, z1), P(x + 1, y, z1)],
        ]
        ctx.fillStyle = .color(color)
        ctx.strokeStyle = .color("rgba(255,255,255,0.7)")
        ctx.lineWidth = max(1, z / 2)
        for f in faces {
            ctx.beginPath()
            for (i, p) in f.enumerated() { if i > 0 { ctx.lineTo(p.0, p.1) } else { ctx.moveTo(p.0, p.1) } }
            ctx.closePath()
            ctx.fill()
            ctx.stroke()
        }
    }

    // Diamond outline of a footprint, in device pixels.
    func diamond(_ ctx: Ctx2D, _ z: Double, _ f: (x: Int, y: Int, w: Int, d: Int), _ h: Double, _ color: String) {
        let pts = [(f.x, f.y), (f.x + f.w, f.y), (f.x + f.w, f.y + f.d), (f.x, f.y + f.d)].map { renderer.project(room, D($0.0) * TU, D($0.1) * TU, h) }
        ctx.fillStyle = .color(color)
        ctx.beginPath()
        for (i, p) in pts.enumerated() { if i > 0 { ctx.lineTo(p.x * z, p.y * z) } else { ctx.moveTo(p.x * z, p.y * z) } }
        ctx.closePath()
        ctx.fill()
    }

    /// The piece in hand (see-through, green or red underneath) or the red of what a click deletes.
    func drawTop(_ ctx: Ctx2D, _ z: Double, _ now: Double) {
        drawBits(ctx, z, now)
        if !editing { return }
        if mode == "erase" { drawDoomed(ctx, z, now); return }
        let r = room
        if tab == "terrain" {
            if buildTool == "stairs" || buildTool == "spiral" {
                // Where they can go at all, glowing, so there is no guessing.
                let glow = 0.22 + 0.1 * JSMath.sin(now / 220)
                for sp in stairSpots(buildTool) { diamond(ctx, z, (sp.x, sp.y, 1, 1), sp.z, "rgba(110,230,130,\(fixed3(glow)))") }
            }
            guard let h = buildHover else { return }
            if buildTool == "stairs" || buildTool == "spiral" {
                // The steps themselves, see-through, or the tile in red with why they can't go there.
                guard let g = buildStairs else { return }
                if let gr = g.room, !g.steps.isEmpty {
                    ctx.save()
                    ctx.globalAlpha = 0.65
                    for c in g.steps { renderer.blit(ctx, gr, renderer.stairSprite(c, gr), D(c.x) * TU, D(c.y) * TU, c.z, z) }
                    ctx.restore()
                    for c in g.steps { outline(ctx, z, c.x, c.y, c.z) }
                } else if g.err != nil, !h.ground, h.stair == nil {
                    ghost(ctx, z, h.x, h.y, h.z, h.z - 2, "rgba(235,60,80,0.45)")
                }
                return
            }
            // The block in hand, see-through, exactly where it would land, with its tile outlined.
            guard let t = targetOf(h) else { return }
            let tz = BLOCKS[buildBlock]?["kind"]?.string == "water" ? 0 : t.z
            // Up in the air it is hard to tell which square a block is over: a shadow on whatever lies
            // below it, lines down from its corners to that shadow, and which layer it lands on.
            if tz > 0 {
                let below = max(0, Iso.derive(r).tilesAt(t.x, t.y).map(\.z).filter { $0 < tz }.max() ?? 0)
                let bottom = (BLOCKS[buildBlock]?["thin"]?.truthy ?? false) ? tz - SLAB : tz - STEP_Z
                func P(_ x: Int, _ y: Int, _ zz: Double) -> (Double, Double) { let q = renderer.project(r, D(x) * TU, D(y) * TU, zz); return (q.x * z, q.y * z) }
                diamond(ctx, z, (t.x, t.y, 1, 1), below, "rgba(20,16,40,0.35)")
                if bottom > below + 1 {
                    ctx.save()
                    ctx.strokeStyle = .color("rgba(255,255,255,0.75)")
                    ctx.lineWidth = max(1, z / 2)
                    ctx.setLineDash([3 * z, 3 * z])
                    ctx.beginPath()
                    for (cx, cy) in [(t.x, t.y + 1), (t.x + 1, t.y + 1), (t.x + 1, t.y)] {
                        let a = P(cx, cy, bottom), b = P(cx, cy, below)
                        ctx.moveTo(a.0, a.1)
                        ctx.lineTo(b.0, b.1)
                    }
                    ctx.stroke()
                    ctx.restore()
                }
                outline(ctx, z, t.x, t.y, below)
                let (lx, ly) = P(t.x + 1, t.y, tz)
                let label = Words.t("第 \(jsNum(jsRound(tz / STEP_Z))) 層", "Level \(jsNum(jsRound(tz / STEP_Z)))")
                ctx.save()
                ctx.font = "bold \(jsNum(jsRound(6 * z)))px sans-serif"
                let w = ctx.measureText(label) + 6 * z
                ctx.fillStyle = .color("rgba(20,16,40,0.8)")
                ctx.fillRect(lx + 4 * z, ly - 8 * z, w, 10 * z)
                ctx.fillStyle = .color("#ffe28a")
                ctx.textBaseline = "middle"
                ctx.fillText(label, lx + 7 * z, ly - 3 * z)
                ctx.restore()
            }
            ctx.save()
            ctx.globalAlpha = 0.6
            renderer.blit(ctx, r, renderer.blockSprite(buildBlock), D(t.x) * TU, D(t.y) * TU, tz, z)
            ctx.restore()
            outline(ctx, z, t.x, t.y, tz)
            return
        }
        if tab == "wall" {
            // The wall a click would put up (in its colours) or take down (red), standing on the edge.
            guard let e = edgeHover else { return }
            let h0 = Iso.floorZ(r, e.f)
            let i = Iso.wallIndex(r, e)
            let style = paint["wall"]
            let rail = style == RoomEngine.RAIL
            let gone = rail ? Iso.railIndex(r, e) >= 0 : i >= 0 && r.walls?[i].style == style
            let base = rail ? "#c08a56" : style.flatMap { WALLS[$0]?.base }.flatMap { $0.isEmpty ? nil : $0 }
            let tall = rail ? 16.0 : 64
            func P(_ x: Int, _ y: Int, _ zz: Double) -> (Double, Double) { let q = renderer.project(r, D(x) * TU, D(y) * TU, zz); return (q.x * z, q.y * z) }
            let (a, b) = e.plane == "x" ? ((e.at, e.u), (e.at, e.u + 1)) : ((e.u, e.at), (e.u + 1, e.at))
            let pts = [P(a.0, a.1, h0), P(b.0, b.1, h0), P(b.0, b.1, h0 + tall), P(a.0, a.1, h0 + tall)]
            ctx.save()
            ctx.globalAlpha = style != nil ? 0.55 : 0.3
            ctx.fillStyle = .color(gone ? "rgb(235,60,80)" : base ?? "#ffffff")
            ctx.beginPath()
            for (k, p) in pts.enumerated() { if k > 0 { ctx.lineTo(p.0, p.1) } else { ctx.moveTo(p.0, p.1) } }
            ctx.closePath()
            ctx.fill()
            ctx.globalAlpha = 1
            ctx.strokeStyle = .color("#ffffff")
            ctx.lineWidth = max(1, z)
            ctx.stroke()
            ctx.restore()
            return
        }
        if tab == "floor", let t = tileHover {
            // The tile a click would repaint.
            let glow = 0.25 + 0.1 * JSMath.sin(now / 200)
            diamond(ctx, z, (t.x, t.y, 1, 1), Iso.floorZ(r, t.f), "rgba(255,236,150,\(fixed3(glow)))")
            return
        }
        if tab == "floor" {
            // The storey a click would repaint.
            guard let f = zoneHover, f < r.zones.count else { return }
            let h = Iso.floorZ(r, f)
            let glow = 0.18 + 0.08 * JSMath.sin(now / 200)
            for t in r.tiles where t.f == f { diamond(ctx, z, (t.x, t.y, 1, 1), h, "rgba(255,236,150,\(fixed3(glow)))") }
            return
        }
        guard let hv = hover else { return }
        if let type = toolType, case .target(let x, let y, let f, let flip) = hv {
            let def = OBJECTS[type]!
            let o = IsoObject(type: type, x: x, y: y, flip: flip, f: 0)
            let ok = Iso.canPlace(r, type, x, y, flip, f)
            let h = Iso.floorZ(r, f)
            if !def.wall { diamond(ctx, z, Iso.footprint(o)!, h, ok ? "rgba(124,196,127,0.35)" : "rgba(224,64,90,0.4)") }
            ctx.globalAlpha = ok ? 0.75 : 0.4
            renderer.blit(ctx, r, renderer.objectSprite(type, flip, RoomEngine.still), D(x) * TU, D(y) * TU, h, z)
            ctx.globalAlpha = 1
        } else if case .pick(let i) = hv, i >= 0, i < r.objects.count {
            let o = r.objects[i]
            if let def = OBJECTS[o.type], !def.wall { diamond(ctx, z, Iso.footprint(o)!, Iso.floorZ(r, o.f), "rgba(255,224,102,0.35)") }
        }
    }

    // Erase mode: the thing under the mouse, drawn again over itself in see-through red.
    func drawDoomed(_ ctx: Ctx2D, _ z: Double, _ now: Double) {
        guard let d = doomed else { return }
        let r = room
        let pulse = 0.75 + 0.2 * JSMath.sin(now / 160)
        ctx.save()
        ctx.globalAlpha = pulse
        switch d {
        case .object(let i):
            if i < r.objects.count, OBJECTS[r.objects[i].type] != nil {
                let o = r.objects[i]
                renderer.blit(ctx, r, renderer.tinted(renderer.objectSprite(o.type, o.flip, RoomEngine.still)), D(o.x) * TU, D(o.y) * TU, Iso.floorZ(r, o.f), z)
            }
        case .stair(let s):
            // The whole flight goes, so all of it turns red.
            let fl = r.flights.first { $0.cells.contains { $0[0] == s.x && $0[1] == s.y } }
            let mine = Set((fl?.cells ?? [[s.x, s.y]]).map { "\($0[0]),\($0[1])" })
            for c in Iso.cells(r).list where c.kind == "stair" && mine.contains("\(c.x),\(c.y)") {
                renderer.blit(ctx, r, renderer.tinted(renderer.stairSprite(c, r)), D(c.x) * TU, D(c.y) * TU, c.z, z)
            }
        case .block(let h):
            let zn = r.zones[h.f]
            let low = zn.kind == "water" ? h.z - (zn.depth.flatMap { $0 != 0 ? $0 : nil } ?? 40) : zn.thin ? h.z - SLAB : max(h.z - STEP_Z, -SLAB)
            ghost(ctx, z, h.x, h.y, h.z, low, "rgba(235,50,70,0.6)")
        }
        ctx.restore()
    }
}
