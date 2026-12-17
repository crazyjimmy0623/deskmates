import Foundation

// Sparks (editor.js burst / wave / drawBits): what was just built puffs out dust, chips and a few
// twinkles; a blueprint snaps together by itself (assemble), the lawn first, then the blocks layer
// by layer, back to front, then the stairs, then the furniture, each piece with its own sparks.
// Only the finished house is saved; the steps in between are just shown.

extension RoomEngine {
    enum BitKind { case ring, chip, dust, star }
    /// One spark, in the room's own space (tiles across, pixels up), so it stays put when the room is
    /// laid out again around a new block.
    struct Bit {
        var k: BitKind
        var t0, life: Double
        var x, y, z, vx, vy, vz: Double
        var floor = 0.0
        var c = ""
        var s = 2.0
        var a = 1.0
    }

    /// A house going up piece by piece.
    struct Assembly {
        enum Piece { case tile(IsoTile), stairs, object(IsoObject) }
        var target: IsoRoom
        var pieces: [Piece]
        var per: Int
        var i = 0
        var tiles: [IsoTile]
        var objects: [IsoObject] = []
        var flights: [IsoFlight] = []
        var hold: (top: Double, bottom: Double, left: Double, right: Double)
        var next: Double
    }

    static let STAIR_COLORS = ["#b08a5e", "#8a6844", "#d9c3a0"]
    func rnd(_ a: Double, _ b: Double) -> Double { a + random() * (b - a) }

    /// `ring`: nil for none, else how strong (1 = a full flash; the many small ones of a house going up are fainter).
    func burst(_ x: Double, _ y: Double, _ z: Double, _ colors: [String], n: Int = 14, at: Double = 0, spread: Double = 0.7,
               sparkle: Int = 3, dust: Int = 5, ring: Double? = 1) {
        let cols = colors.isEmpty ? ["#d8c7a8"] : colors
        let t0 = clock() + at
        if let a = ring { bits.append(Bit(k: .ring, t0: t0, life: 420, x: x, y: y, z: z, vx: 0, vy: 0, vz: 0, a: a)) }
        for i in 0..<max(0, n) {
            let a = rnd(0, .pi * 2), v = rnd(0.8, 2.6)
            bits.append(Bit(k: .chip, t0: t0, life: rnd(550, 950), x: x + rnd(-spread, spread) / 2, y: y + rnd(-spread, spread) / 2, z: z + 3,
                            vx: cos(a) * v, vy: sin(a) * v, vz: rnd(70, 140), floor: z, c: cols[i % cols.count], s: random() < 0.4 ? 3 : 2))
        }
        for i in 0..<max(0, dust) {
            let a = D(i) / D(dust) * .pi * 2 + rnd(-0.3, 0.3)
            bits.append(Bit(k: .dust, t0: t0, life: rnd(500, 750), x: x, y: y, z: z + 1, vx: cos(a) * 1.3, vy: sin(a) * 1.3, vz: 6, c: "236,226,206", s: 3))
        }
        for _ in 0..<max(0, sparkle) {
            bits.append(Bit(k: .star, t0: t0 + rnd(60, 300), life: rnd(600, 1000), x: x + rnd(-0.7, 0.7), y: y + rnd(-0.7, 0.7), z: z + rnd(8, 28),
                            vx: 0, vy: 0, vz: rnd(10, 22), c: random() < 0.5 ? "#fff6c8" : "#ffffff", s: 1))
        }
    }

    /// A whole patch at once: the bits roll across it, front tiles last, as if it went up piece by piece.
    func wave(_ tiles: [(x: Int, y: Int, z: Double)], _ colors: [String], step: Double = 26, n: Int = 5, flash: Bool = false) {
        guard let o = tiles.min(by: { $0.x + $0.y < $1.x + $1.y }) else { return }
        for t in tiles {
            let d = D(abs(t.x - o.x) + abs(t.y - o.y))
            burst(D(t.x) + 0.5, D(t.y) + 0.5, t.z, colors, n: n, at: d * step, spread: 0.9, sparkle: random() < 0.3 ? 1 : 0, dust: 2, ring: flash ? 1 : nil)
        }
    }

    /// A parcel's chips: cardboard, its shade, the gold inside, a glint (room.js PARCEL.bits).
    static let PARCEL_BITS = ["#d9a670", "#c8925a", "#ffd23f", "#fff6c8"]
    /// A parcel opened (RoomStage ParcelLayer; room.js chest-open): cardboard and gold fly out where it stood.
    /// (x, y): the bottom of the box in the picture, in room pixels, on the floor of `id` (the one it came
    /// for, or you), turned back into the room's own space (Iso.pick, on that floor).
    public func parcelPop(_ x: Double, _ y: Double, near id: String) {
        let v = views.first { $0.id == id } ?? views.first { $0.actor.kind == "user" }
        let h = v?.z ?? 0, o = renderer.origin(room)
        let sx = x - o.x, s2 = (y - o.y + h) * 2
        burst((s2 + sx) / 2 / TU, (s2 - sx) / 2 / TU, h, RoomEngine.PARCEL_BITS, n: 16, sparkle: 4, dust: 5)
    }

    /// A few colours out of a sprite, for its chips.
    func colorsOf(_ sp: IsoSprite) -> [String] {
        let c = sp.canvas
        let w = c.width, h = c.height
        guard w > 0, h > 0 else { return ["#d8c7a8"] }
        let px = c.getImageData(0, 0, w, h).data
        var out: [String] = []
        var i = 0
        while i < 400 && out.count < 6 {
            let p = Int(jsFloor(random() * D(w * h))) * 4
            if px[p + 3] > 200 { out.append("rgb(\(px[p]),\(px[p + 1]),\(px[p + 2]))") }
            i += 1
        }
        return out.isEmpty ? ["#d8c7a8"] : out
    }

    func blockColors(_ id: String) -> [String] {
        let b = BLOCKS[id]
        return [b?["floor"]?.string.flatMap { FLOORS[$0]?.base }, b?["wall"]?.string.flatMap { WALLS[$0]?.base },
                b?["wall"]?.string.flatMap { WALLS[$0]?.trim }, b?["kind"]?.string == "water" ? "#6fc3ff" : nil].compactMap { $0 }
    }

    func zoneColors(_ zn: IsoZone) -> [String] {
        [zn.floor.flatMap { FLOORS[$0]?.base }, zn.wall.flatMap { WALLS[$0]?.base }, zn.wall.flatMap { WALLS[$0]?.trim }].compactMap { $0 }
    }

    /// Number.prototype.toFixed(3).
    func fixed3(_ v: Double) -> String { String(format: "%.3f", v) }

    /// Some sparks still flying (the frame draws them even out of build mode).
    public var sparking: Bool { !bits.isEmpty || assembling != nil }

    func drawBits(_ ctx: Ctx2D, _ z: Double, _ now0: Double) {
        let now = clock()       // editor.js reads performance.now() here, not the frame's time
        let dt = min(0.05, (now - (bitsAt == 0 ? now : bitsAt)) / 1000)
        bitsAt = now
        if bits.isEmpty { return }
        let r = room
        var i = bits.count - 1
        while i >= 0 {
            defer { i -= 1 }
            var b = bits[i]
            let age = now - b.t0
            if age < 0 { continue }
            if age > b.life { bits.remove(at: i); continue }
            b.x += b.vx * dt
            b.y += b.vy * dt
            b.z += b.vz * dt
            if b.k == .chip {
                b.vz -= 420 * dt
                if b.z < b.floor { b.z = b.floor; b.vz = -b.vz * 0.35; b.vx *= 0.6; b.vy *= 0.6 }
            } else if b.k == .dust { b.vx *= 0.92; b.vy *= 0.92 }
            bits[i] = b
            let q = renderer.project(r, b.x * TU, b.y * TU, b.z)
            let t = age / b.life
            let px = jsRound(q.x) * z, py = jsRound(q.y) * z
            switch b.k {
            case .ring:
                // A white flash on the tile, then its outline spreading out and fading.
                let k = 0.5 + t * 0.9
                let pts = [(-k, -k), (k, -k), (k, k), (-k, k)].map { renderer.project(r, (b.x + $0.0) * TU, (b.y + $0.1) * TU, b.z) }
                ctx.beginPath()
                for (j, p) in pts.enumerated() { if j > 0 { ctx.lineTo(p.x * z, p.y * z) } else { ctx.moveTo(p.x * z, p.y * z) } }
                ctx.closePath()
                if t < 0.35 { ctx.fillStyle = .color("rgba(255,255,255,\(fixed3(0.55 * b.a * (1 - t / 0.35))))"); ctx.fill() }
                ctx.strokeStyle = .color("rgba(255,250,220,\(fixed3(0.9 * b.a * (1 - t))))")
                ctx.lineWidth = 2 * z
                ctx.stroke()
            case .dust:
                let s = jsRound(b.s + t * 5) * z
                ctx.fillStyle = .color("rgba(\(b.c),\(fixed3(0.55 * (1 - t))))")
                ctx.fillRect(px - s / 2, py - s / 2, s, s)
            case .star:
                if Int(jsFloor(age / 70)) % 3 == 2 { continue }
                ctx.globalAlpha = 1 - t * t
                ctx.fillStyle = .color(b.c)
                ctx.fillRect(px, py - 2 * z, z, 5 * z)
                ctx.fillRect(px - 2 * z, py, 5 * z, z)
                ctx.globalAlpha = 1
            case .chip:
                ctx.globalAlpha = t > 0.7 ? (1 - t) / 0.3 : 1
                ctx.fillStyle = .color(b.c)
                ctx.fillRect(px, py, b.s * z, b.s * z)
                ctx.globalAlpha = 1
            }
        }
    }

    // ---- A blueprint snapping together -------------------------------------------------------

    func assemble(_ target: IsoRoom, ms: Double = 1900) {
        finishAssembly()
        let zs = target.zones
        func lawn(_ f: Int) -> Bool { f < zs.count && zs[f].z == 0 && zs[f].base == "earth" && zs[f].kind == "outdoor" && !zs[f].thin }
        let base = target.tiles.filter { lawn($0.f) }
        let rest = target.tiles.filter { !lawn($0.f) }.sorted { a, b in
            let za = zs[a.f].z, zb = zs[b.f].z
            return za != zb ? za < zb : a.x + a.y < b.x + b.y
        }
        func fz(_ o: IsoObject) -> Double { o.f < zs.count ? zs[o.f].z : 0 }
        let objs = target.objects.sorted { a, b in fz(a) != fz(b) ? fz(a) < fz(b) : a.x + a.y < b.x + b.y }
        let pieces: [Assembly.Piece] = rest.map { .tile($0) } + (target.flights.isEmpty ? [] : [.stairs]) + objs.map { .object($0) }
        let STEP = 40.0
        let frames = max(1, Int(jsRound(ms / STEP)))
        let per = max(1, Int(jsCeil(D(pieces.count) / D(frames))))
        assembling = Assembly(target: target, pieces: pieces, per: per, tiles: base, hold: Iso.bounds(target), next: clock() + STEP)
        showAssembly()
    }

    private func showAssembly() {
        guard let a = assembling else { return }
        let part = RoomEngine.clone(a.target)
        part.tiles = a.tiles
        part.objects = a.objects
        part.flights = a.flights
        part.hold = a.hold
        setRoom(part)
    }

    /// The house as it will stand, right now (another edit, closing, a second blueprint).
    func finishAssembly() {
        guard let a = assembling else { return }
        assembling = nil
        setRoom(a.target)
    }

    /// One step every 40 ms (setInterval in the page), however fast the frames come.
    func stepAssembly(now: Double) {
        while var a = assembling, now >= a.next {
            let batch = a.pieces[a.i..<min(a.pieces.count, a.i + a.per)]
            a.i += a.per
            a.next += 40
            for p in batch {
                switch p {
                case .tile(let t): a.tiles.append(t)
                case .stairs: a.flights = a.target.flights
                case .object(let o): a.objects.append(o)
                }
            }
            assembling = a
            showAssembly()
            let r = room
            for p in batch {
                switch p {
                case .tile(let t):
                    let zn = a.target.zones[t.f]
                    burst(D(t.x) + 0.5, D(t.y) + 0.5, zn.z, zoneColors(zn), n: 3, spread: 0.9, sparkle: random() < 0.25 ? 1 : 0, dust: 1, ring: 0.45)
                case .stairs:
                    for c in Iso.cells(r).list where c.kind == "stair" {
                        burst(D(c.x) + 0.5, D(c.y) + 0.5, c.z, RoomEngine.STAIR_COLORS, n: 3, sparkle: 0, dust: 1, ring: nil)
                    }
                case .object(let o):
                    guard OBJECTS[o.type] != nil, let fp = Iso.footprint(o) else { continue }
                    burst(D(fp.x) + D(fp.w) / 2, D(fp.y) + D(fp.d) / 2, Iso.floorZ(r, o.f), colorsOf(renderer.objectSprite(o.type, o.flip, RoomEngine.still)), n: 6, sparkle: 1, dust: 2)
                }
            }
            if a.i >= a.pieces.count { finishAssembly(); return }
        }
    }
}
