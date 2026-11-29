import Foundation

// Building, as the island's room page does it through editor.js: pick a piece from a shelf and put
// it down, pick up what stands and move it for free, flip it, take things away for half back, change
// the plot size, put up a blueprint. Points are fractions (0...1) of the room picture.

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
/// islandState() + islandHouse(): everything the island's build buttons show.
public struct RoomBuildState: Equatable, Codable {
    public var editing: Bool
    public var mode: String            // build | erase
    public var tool: RoomTool?
    public var hint: String
    public var coins: Int
    public var shelves: [RoomShelf]
    public var house: RoomHouse
    public var note: String            // what the last land / blueprint press did
    /// What the last click said (built, not enough coins, ...); editor.js shows it in the drawer's hint
    /// and the island never saw it, so it is not part of islandState.
    public var said: String
}

extension RoomEngine {
    enum Tool { case piece(type: String, flip: Bool, orig: IsoObject?) }
    enum Hover { case target(x: Int, y: Int, f: Int, flip: Bool); case pick(Int) }

    static let HINTS: [String: String] = [
        "furniture": "點家具放進房間，按 R 或右下的按鈕轉方向。點房間裡的家具可以搬，右鍵刪掉",
        "lights": "燈都在這裡。點一下放下去（壁燈、串燈、霓虹燈掛到牆上），按 R 轉方向，點放好的可以搬",
        "hang": "點一下掛到牆上，按 R 換另一面牆。點牆上的東西可以搬，右鍵拿掉",
        "yard": "院子、街上、海邊用的。點一下放下去，按 R 轉方向，點放好的可以搬",
        "terrain": "半透明的就是會放下去的位置。點頂面往上疊，點側面往旁邊接，點空地鋪地",
        "stairs": "樓梯放在高台旁邊的地板上，會自己往高的那邊接上去，落差越大階數越多",
        "spiral": "旋轉樓梯放在高處旁邊的地板上，一格就能繞上去，最多五層",
        "erase": "指到的東西會變紅，點一下就拆掉。疊高的方塊一次拆一層",
        "floor": "選樓層，再點一下換那層的地板",
        "wall": "選樓層，再點一下換那層的牆面",
        "room": "換地、蓋藍圖，或調時間和天氣",
        "plants": "點植物種在草地上，沿外圍種一圈就是背景。點已經種好的可以搬",
    ]
    static let SHELVES: [(String, String)] = [("furniture", "家具"), ("lights", "燈"), ("hang", "牆上"), ("yard", "院子"), ("plants", "植物")]
    static let still = IsoMoment(frame: 0, active: false, hour: 14, meeting: false)

    var toolType: String? { if case .piece(let t, _, _)? = tool { return t }; return nil }
    var toolFlip: Bool { if case .piece(_, let f, _)? = tool { return f }; return false }
    var toolOrig: IsoObject? { if case .piece(_, _, let o)? = tool { return o }; return nil }

    func name(_ id: String) -> String { Words.name(itemName(id) ?? id) }
    func ownedOf(_ type: String) -> [String] {
        owned().filter { $0.hasPrefix("\(type):") }.map { String($0.split(separator: ":", omittingEmptySubsequences: false)[1]) }
    }
    func owns(_ id: String) -> Bool { owned().contains(id) }
    func price(_ id: String) -> Double { D(priceOf(id)) }
    func worth(_ r: IsoRoom) -> Double { Iso.roomCost(r, price) }
    func locked(_ id: String) -> String { Words.t("還沒解鎖「\(name(id))」，到招募機抽抽看", "Not unlocked yet: \(name(id)). Try your luck at Recruit") }
    static func clone(_ r: IsoRoom) -> IsoRoom { IsoRoom.from(json: r.json) }
    func save() { setRoom(room, save: true, relayout: false) }

    // ---- Coins ------------------------------------------------------------------------

    /// Every change that builds or takes away goes through here: what was added costs its price,
    /// what was taken away gives half back, moving is free. Without the coins the room goes back.
    @discardableResult
    func charged(_ change: (IsoRoom) -> String?, free: Bool = false, relayout: Bool = true, ok: String = "") -> Bool {
        let r = room
        let before = worth(r)
        let snapshot = r.json
        func undo(_ why: String) -> Bool {
            let back = IsoRoom.from(json: snapshot)
            r.iso = back.iso; r.blueprint = back.blueprint; r.land = back.land; r.landFirst = back.landFirst
            r.zones = back.zones; r.tiles = back.tiles; r.flights = back.flights; r.door = back.door; r.objects = back.objects
            setRoom(r, relayout: relayout)
            hint = why
            said = why
            return false
        }
        if let err = change(r) { return undo(err) }
        let after = worth(r)
        let amount = free ? 0 : after > before ? after - before : -jsFloor((before - after) / 2)
        if amount > D(coins()) { return undo(Words.t("金幣不夠：要 \(jsNum(amount)) 🪙，手上只有 \(coins()) 🪙", "Not enough coins: it costs \(jsNum(amount)) 🪙 and you have \(coins()) 🪙")) }
        if amount != 0 && !spend(Int(amount)) { return undo(Words.t("金幣不夠：要 \(jsNum(amount)) 🪙，手上只有 \(coins()) 🪙", "Not enough coins: it costs \(jsNum(amount)) 🪙 and you have \(coins()) 🪙")) }
        setRoom(r, save: true, relayout: relayout)
        refresh()
        let note = amount > 0 ? Words.t("（花了 \(jsNum(amount)) 🪙）", " (spent \(jsNum(amount)) 🪙)") : amount < 0 ? Words.t("（退回 \(jsNum(-amount)) 🪙）", " (\(jsNum(-amount)) 🪙 back)") : ""
        if !ok.isEmpty || !note.isEmpty { hint = ok + note }
        said = ok + note
        return true
    }

    func refresh() {
        if !editing { return }
        hint = Words.name(mode == "erase" ? RoomEngine.HINTS["erase"]! : RoomEngine.HINTS[tab] ?? "")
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
        switch d {
        case .object(let i):
            let n = name("obj:\(i < room.objects.count ? room.objects[i].type : "undefined")")
            charged({ rr in rr.objects.remove(at: i); return nil }, relayout: false, ok: Words.t("已刪除：\(n)", "Removed: \(n)"))
        case .stair(let c):
            charged({ rr in Iso.removeFlightAt(rr, c.x, c.y); return nil }, ok: Words.t("已刪除樓梯", "Stairs removed"))
        case .block(let h):
            charged({ rr in Iso.removeBlock(rr, h); return nil }, ok: Words.t("已拆掉一格", "One block removed"))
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
        if mode == "erase" { if button == 0 || button == 2 { eraseDown(p) }; return }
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
        editing = on
        if !on { cancelMove() }
        tool = nil
        doomed = nil
        mode = "build"
        if !on { save() }
        refresh()
    }

    // ---- Putting a whole room up (blueprints) ------------------------------------------------

    /// A whole room in place of yours: every piece unlocked, paid in full, what stands now comes
    /// down for half back. `missing` lists what isn't unlocked yet; `pay` can be negative.
    func replaceBill(_ now: IsoRoom, _ next: IsoRoom) -> (missing: [String], total: Double, back: Double, pay: Double, short: Bool) {
        let have = Set(owned())
        var missing = Iso.needsOf(next).filter { itemName($0) != nil && !have.contains($0) }
        let land = Iso.landOf(next)
        if land != 8 && !have.contains("land:\(land)") { missing.insert("land:\(land)", at: 0) }
        let total = Iso.roomCost(next, price)
        let back = jsFloor(Iso.roomCost(now, price) / 2)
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

    func islandLand(_ n: Int) {
        let land = Iso.landOf(room)
        if !LAND_SIZES.contains(n) || n == land { return }
        if !owns("land:\(n)") { note = locked("land:\(n)"); return }
        charged({ rr in Iso.setLand(rr, n) }, ok: Words.t("換成 \(n)×\(n) 的地了", "Now on a \(n)×\(n) plot"))
        note = hint
    }

    // The island asks first (its own two-tap button), so no confirm box here.
    func islandPlan(_ id: String, pay: Int?, dry: Bool) {
        guard let bp = BLUEPRINTS[id] else { return }
        let bpName = Words.name(bp["name"]?.string ?? id)
        let land = Iso.landOf(room)
        let need = needOf(id)
        if need > land { note = Words.t("「\(bpName)」要 \(need)×\(need) 以上的地才蓋得下", "\(bpName) needs a plot of \(need)×\(need) or bigger"); return }
        let built = Iso.blueprintRoom(id, land)
        let now = replaceBill(room, built)
        if !now.missing.isEmpty { note = Words.t("\(missingText(now.missing, 6))，抽到才能蓋", "\(missingText(now.missing, 6)). Recruit them before building"); return }
        if now.short { note = Words.t("金幣不夠：要 \(jsNum(now.pay)) 🪙，手上只有 \(coins()) 🪙", "Not enough coins: it costs \(jsNum(now.pay)) 🪙 and you have \(coins()) 🪙"); return }
        if dry { return }
        if let pay = pay, now.pay != D(pay) { note = Words.t("價錢變成 \(jsNum(now.pay)) 🪙了，再確認一次", "The price is now \(jsNum(now.pay)) 🪙. Confirm again"); return }
        cancelMove()
        tool = nil
        if now.pay != 0 && !spend(Int(now.pay)) { note = Words.t("金幣不夠：要 \(jsNum(now.pay)) 🪙，手上只有 \(coins()) 🪙", "Not enough coins: it costs \(jsNum(now.pay)) 🪙 and you have \(coins()) 🪙"); return }
        setRoom(built, save: true)
        note = Words.t("「\(bpName)」蓋好了\(now.pay > 0 ? "（花了 \(jsNum(now.pay)) 🪙）" : now.pay < 0 ? "（退回 \(jsNum(-now.pay)) 🪙）" : "")",
                       "\(bpName) is built\(now.pay > 0 ? " (spent \(jsNum(now.pay)) 🪙)" : now.pay < 0 ? " (\(jsNum(-now.pay)) 🪙 back)" : "")")
    }

    // ---- The island's buttons ---------------------------------------------------------------

    /// What the build buttons show now.
    public var buildState: RoomBuildState {
        let shelves = RoomEngine.SHELVES.map { id, nm in
            RoomShelf(id: id, name: Words.name(nm), items: ownedOf("obj").filter { Iso.shelfOf($0) == id }.map { RoomShelfItem(type: $0, name: name("obj:\($0)"), price: priceOf("obj:\($0)")) })
        }
        return RoomBuildState(editing: editing, mode: mode, tool: toolType.map { RoomTool(type: $0, moving: toolOrig != nil) },
                              hint: editing ? hint : "", coins: coins(), shelves: shelves, house: house, note: note, said: said)
    }

    /// The 房子 shelf: plot sizes and blueprints with what each would cost now.
    public var house: RoomHouse {
        let r = room
        let land = Iso.landOf(r)
        let lands = LAND_SIZES.map { RoomLand(n: $0, on: $0 == land, have: owns("land:\($0)") || $0 == land) }
        let plans = BLUEPRINT_ORDER.map { id -> RoomPlan in
            let bp = BLUEPRINTS[id]!
            let need = needOf(id)
            let built = need <= land ? Iso.blueprintRoom(id, land) : nil
            let bill = built.map { replaceBill(r, $0) }
            return RoomPlan(id: id, name: Words.name(bp["name"]?.string ?? id), desc: Words.name(bp["desc"]?.string ?? ""), need: need, fits: built != nil, on: r.blueprint == id,
                            missing: bill?.missing.count ?? 0, total: Int(bill?.total ?? 0), pay: Int(bill?.pay ?? 0), back: Int(bill?.back ?? 0))
        }
        return RoomHouse(lands: lands, plans: plans)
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
            if tab == "terrain" || !RoomEngine.SHELVES.contains(where: { $0.0 == tab }) { tab = "furniture" }
        }
    }
    /// The mouse over the picture, (fx, fy) in 0...1 of it.
    @discardableResult public func hover(_ fx: Double, _ fy: Double) -> RoomBuildState {
        op(keepNote: true) { if editing { mouseMove(finePoint(clamp01(fx), clamp01(fy))) } }
    }
    /// The mouse left the picture.
    @discardableResult public func leave() -> RoomBuildState {
        op(keepNote: true) { hover = nil; doomed = nil }
    }
    /// A click on the picture: put the piece down, pick one up, or (erase mode / right button) take it away.
    @discardableResult public func click(_ fx: Double, _ fy: Double, button: Int = 0) -> RoomBuildState {
        op {
            guard editing else { return }
            let p = finePoint(clamp01(fx), clamp01(fy))
            mouseMove(p)
            if mode == "erase" { doomed = eraseHit(p) } // the hover pick waits a frame
            mouseDown(p, button == 2 ? 2 : 0)
        }
    }
    /// The build buttons' state, as after any island call (the hint as the editor would show it).
    @discardableResult public func state() -> RoomBuildState { op(keepNote: true) {} }
    /// Change the plot to n x n.
    @discardableResult public func land(_ n: Int) -> RoomBuildState { op { islandLand(n) } }
    /// Put up a blueprint. `pay`: what the island showed when the user confirmed; `dry`: only say why not.
    @discardableResult public func plan(_ id: String, pay: Int? = nil, dry: Bool = false) -> RoomBuildState { op { islandPlan(id, pay: pay, dry: dry) } }

    func clamp01(_ v: Double) -> Double { v.isNaN ? 0 : min(1, max(0, v)) }

    func op(keepNote: Bool = false, _ body: () -> Void) -> RoomBuildState {
        if !keepNote { note = ""; said = "" }
        body()
        refresh()
        flushFrame()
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
        if !editing { return }
        if mode == "erase" { drawDoomed(ctx, z, now); return }
        guard let hv = hover else { return }
        let r = room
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
