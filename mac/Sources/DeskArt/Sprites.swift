import Foundation

// The cast, as Deskmates' sprites.js puts it together: characters, their props and extras, and little
// effects. Characters live on a 32x28 logical grid (64x56 fine pixels), facing right. Their parts are
// pictures in src/art (Art.part); this file puts the parts together for a pose and a step and colours
// them. A drawing is a list of groups; each group's rects get a one-pixel edge in a darker shade of
// their own colour, then the group's details go on top. Colours are CSS strings; a leading * glows.

public struct PRect: Equatable {
    public var x, y, w, h: Int
    public var c: String
    public init(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ c: String) { self.x = x; self.y = y; self.w = w; self.h = h; self.c = c }
    func moved(_ dx: Int, _ dy: Int) -> PRect { PRect(x + dx, y + dy, w, h, c) }
}

public struct PGroup: Equatable {
    public var rects: [PRect]
    public var details: [PRect]
}

/// A character's look: head, hat, torso, extras and colours (Deskmates' SKINS entries and recipes).
public struct Skin: Equatable {
    public var head: String
    public var hat: String?
    public var body: String
    public var specs = false
    public var tail = false
    public var cape = false
    public var backpack = false
    public var c: [String: String]
}

public enum Sprites {
    public static let W = 32, H = 28, RES = 2

    static let PAL: [String: String] = ["gold": "#e8b13a", "screen": "#7ad1ff", "skin": "#f6cfa6"]
    static func P(_ k: String) -> String { PAL[k]! }

    public static var skins: [String: Skin] = [
        "commander": Skin(head: "helmet", hat: nil, body: "plain", cape: true, c: [
            "helmet": "#f4f4f7", "helmetShade": "#c9cbd8", "body": "#f4f4f7", "bodyShade": "#d3d5df", "trim": "#c3c6ce",
            "leg": "#eef0f4", "boot": "#c9cbd8", "hand": "#f4f4f7", "cape": "#b8323a", "capeDark": "#86202c", "capeLite": "#d9535b"]),
        "office": Skin(head: "face", hat: "hair", body: "shirt", c: [
            "skin": "#f6cfa6", "hair": "#3a2a20", "body": "#f4f4f6", "bodyShade": "#c9ccd6", "leg": "#3b4256", "boot": "#262a38", "hand": "#f6cfa6"]),
        "scientist": Skin(head: "face", hat: "messy", body: "labcoat", specs: true, c: [
            "skin": "#f6cfa6", "hair": "#d9d4cb", "body": "#f5f7fb", "bodyShade": "#c6ccd8", "leg": "#4a4f63", "boot": "#2e3140", "hand": "#f6cfa6"]),
        "cat": Skin(head: "cat", hat: nil, body: "fur", tail: true, c: [
            "body": "#f0a35e", "bodyShade": "#d0803e", "belly": "#fbe3c4", "leg": "#f0a35e", "boot": "#d0803e", "hand": "#fbe3c4"]),
        "robot": Skin(head: "robot", hat: nil, body: "metal", c: [
            "head": "#b8c0cc", "body": "#b8c0cc", "bodyShade": "#8a93a3", "leg": "#8a93a3", "boot": "#5a6270", "hand": "#8a93a3"]),
        "ninja": Skin(head: "ninja", hat: nil, body: "gi", c: [
            "skin": "#f6cfa6", "head": "#343a56", "body": "#343a56", "bodyShade": "#262a40", "leg": "#343a56", "boot": "#1c1f2e", "hand": "#262a40"]),
        "chef": Skin(head: "face", hat: "chef", body: "apron", c: [
            "skin": "#f6cfa6", "hair": "#6b4423", "body": "#f7f7f7", "bodyShade": "#cfd3dc", "leg": "#3b4256", "boot": "#262a38", "hand": "#f6cfa6"]),
        "droid": Skin(head: "droid", hat: nil, body: "mech", c: [
            "head": "#34373f", "headShade": "#25272e", "body": "#34373f", "bodyShade": "#25272e", "plate": "#4a4e59", "face": "#16171c", "glow": "#d8f1ff",
            "leg": "#2c2e36", "boot": "#1b1c22", "hand": "#4a4e59"]),
        "astronaut": Skin(head: "astronaut", hat: nil, body: "suit", backpack: true, c: [
            "head": "#f4f6fa", "body": "#f4f6fa", "bodyShade": "#c3c9d6", "leg": "#e6e9f0", "boot": "#8a93a6", "hand": "#c3c9d6"]),
        // Festival skins.
        "santa": Skin(head: "face", hat: "messy", body: "labcoat", c: [
            "skin": "#f6cfa6", "hair": "#f4f2ee", "body": "#d8382e", "bodyShade": "#a82820", "leg": "#c8302a", "boot": "#262a38", "hand": "#f4f4f6"]),
        "tang": Skin(head: "face", hat: "hair", body: "gi", c: [
            "skin": "#f6cfa6", "hair": "#2b2233", "body": "#c8302a", "bodyShade": "#e0b040", "leg": "#2b2233", "boot": "#1c1f2e", "hand": "#f6cfa6"]),
        "bunny": Skin(head: "bunny", hat: nil, body: "fur", c: [
            "body": "#f6f4f0", "bodyShade": "#d8d4cc", "belly": "#ffd0dc", "leg": "#f6f4f0", "boot": "#d8d4cc", "hand": "#ffd0dc"]),
        "yukata": Skin(head: "face", hat: "hair", body: "gi", c: [
            "skin": "#f6cfa6", "hair": "#3a2a20", "body": "#3a5a9a", "bodyShade": "#f4f2ee", "leg": "#3a5a9a", "boot": "#8a5a30", "hand": "#f6cfa6"]),
        "vampire": Skin(head: "face", hat: "hair", body: "shirt", cape: true, c: [
            "skin": "#f6f4f0", "hair": "#2b2233", "body": "#f4f4f6", "bodyShade": "#c9ccd6", "leg": "#2b2233", "boot": "#1c1f2e", "hand": "#f6f4f0",
            "cape": "#2b2233", "capeDark": "#16121c", "capeLite": "#c8283a"]),
        // Prize skins on the route: Lv15 (the band) and Lv20 (the hall of kings).
        "rockstar": Skin(head: "face", hat: "spiky", body: "jacket", c: [
            "skin": "#f6cfa6", "hair": "#d8303a", "body": "#2b2a30", "bodyShade": "#1c1b20", "trim": "#c9ccd6", "leg": "#3a4a6a", "boot": "#1c1f2e", "hand": "#f6cfa6"]),
        "king": Skin(head: "face", hat: "crown", body: "robe", cape: true, c: [
            "skin": "#f6cfa6", "hair": "#6b4423", "body": "#6a2c8a", "bodyShade": "#4a1e62", "trim": "#f4f2ee", "leg": "#4a1e62", "boot": "#c8a040", "hand": "#f6cfa6",
            "cape": "#b8323a", "capeDark": "#86202c", "capeLite": "#f4f2ee"]),
        // Lv21 (the dragon) and Lv22 (the observatory).
        "dragonknight": Skin(head: "face", hat: "dragonhelm", body: "armor", cape: true, c: [
            "skin": "#f6cfa6", "hair": "#3a2a20", "body": "#8a96a6", "bodyShade": "#6a7686", "plate": "#b8c2ce", "trim": "#e0b040", "leg": "#6a7686", "boot": "#5a4a3a", "hand": "#b8c2ce",
            "cape": "#3a7a5a", "capeDark": "#245a40", "capeLite": "#d8b040"]),
        "astronomer": Skin(head: "face", hat: "starhat", body: "starrobe", specs: true, c: [
            "skin": "#f6cfa6", "hair": "#e8e0d0", "body": "#2a3a7a", "bodyShade": "#1c2858", "trim": "#f2c64a", "leg": "#1c2858", "boot": "#5a3a24", "hand": "#f6cfa6"]),
    ]

    static func glow(_ c: String) -> String { "*\(c)" }

    static let BREATH = [0, 0, 1, 1, 1, 0, 0, 0]
    static let WALK_SWAY = [0, 1, 0, -1]
    static let WALK_FLAP = [2, 3, 2, 1]
    static let BOX = (W: 28, H: 36)

    static func dark(_ c: String) -> String { Tone.dark(c) }
    static func lite(_ c: String) -> String { Tone.lite(c) }
    static func shade(_ c: String) -> String { Tone.shade(c) }

    // ---- Parts (sprites.js part) ----------------------------------------------------------------
    // A part's picture names its colours: one of the skin's, the mate's, a torso colour, a step of one,
    // or a see-through colour over another. A part comes out as one group: its rects (painted with an
    // edge), then its details colour by colour in the picture's order, as runs of a colour.

    static func colour(_ e: Art.Expr, _ bag: [String: String]) -> String {
        switch e {
        case .colour(let s): return s
        case .name(let n):
            let v = bag[n] ?? ""
            let s = v.isEmpty ? "rgba(0, 0, 0, 0)" : v
            return s.hasPrefix("*") ? String(s.dropFirst()) : s
        case .shade(let x): return shade(colour(x, bag))
        case .dark(let x): return dark(colour(x, bag))
        case .lite(let x): return lite(colour(x, bag))
        case .over(let a, let b): return over(colour(a, bag), colour(b, bag))
        }
    }

    /// `top` laid over `under`, both possibly see-through (sprites.js over).
    static func over(_ top: String, _ under: String) -> String {
        let (r1, g1, b1, a1) = Tone.rgbaOf(top) ?? (40, 30, 50, 1)
        let (r2, g2, b2, a2) = Tone.rgbaOf(under) ?? (40, 30, 50, 1)
        let a = a1 + a2 * (1 - a1)
        if a <= 0 { return "rgba(0, 0, 0, 0)" }
        func ch(_ c1: Double, _ c2: Double) -> Int { Int(jsRound((c1 * a1 + c2 * a2 * (1 - a1)) / a)) }
        let rgb = "\(ch(r1, r2)), \(ch(g1, g2)), \(ch(b1, b2))"
        return a >= 1 ? "rgb(\(rgb))" : "rgba(\(rgb), \(jsNum(jsRound(a * 1000) / 1000)))"
    }

    private static var runCache: [String: PGroup] = [:]

    static func part(_ key: String, _ dx: Int, _ dy: Int, _ bag: [String: String]) -> PGroup {
        guard let p = Art.part(key) else { return PGroup(rects: [], details: []) }
        let cols: [String?] = p.pal.map { e in e.expr.map { (e.lit ? "*" : "") + colour($0, bag) } }
        let rcols = p.rects.map { ($0.lit ? "*" : "") + colour($0.expr, bag) }
        let ck = "\(key)|\(cols.map { $0 ?? "" }.joined(separator: "|"))|\(rcols.joined(separator: "|"))"
        var runs: PGroup
        if let hit = runCache[ck] { runs = hit } else {
            runs = PGroup(rects: [], details: [])
            for (r, c) in rcols.enumerated() {
                runsWhere(p, { v in v > 0 && p.pal[Int(v) - 1].rect == r }, c, &runs.rects)
            }
            for (k, c) in cols.enumerated() { if let c { runsWhere(p, { v in Int(v) == k + 1 }, c, &runs.details) } }
            if runCache.count > 4000 { runCache = [:] }
            runCache[ck] = runs
        }
        return PGroup(rects: runs.rects.map { $0.moved(dx, dy) }, details: runs.details.map { $0.moved(dx, dy) })
    }

    /// The pixels that pass `test`: each row's runs, a run carrying on down while the rows below repeat it.
    static func runsWhere(_ p: Art.CastPart, _ test: (UInt8) -> Bool, _ colour: String, _ out: inout [PRect]) {
        var open: [Int: Int] = [:] // x * 4096 + end -> index in out
        for y in 0..<p.h {
            var next: [Int: Int] = [:]
            var x = 0
            while x < p.w {
                if !test(p.px[y * p.w + x]) { x += 1; continue }
                var e = x
                while e < p.w && test(p.px[y * p.w + e]) { e += 1 }
                let id = x * 4096 + e
                if let i = open[id] { out[i].h += 1; next[id] = i } else {
                    out.append(PRect(p.x + x, p.y + y, e - x, 1, colour))
                    next[id] = out.count - 1
                }
                x = e
            }
            open = next
        }
    }

    /// The colours a skin's parts are named by: the skin's own, the mate's, and the torso's (sprites.js bagOf).
    static func bag(_ sk: Skin?, _ col: ActorColors) -> [String: String] {
        var bag = ["col.main": col.main, "col.dark": col.dark]
        guard let sk else { return bag }
        let c = sk.c
        for (k, v) in c { bag["c.\(k)"] = v }
        func cc(_ k: String) -> String { c[k] ?? "" }
        var tp: [Character: String] = [
            "a": cc("body"), "A": cc("bodyShade"), "b": c["plate"] ?? c["belly"] ?? cc("bodyShade"), "c": col.main, "C": col.dark,
            "t": c["trim"] ?? "#8a93a6", "d": "#2a2b33", "l": cc("leg"), "L": dark(cc("leg")), "g": P("gold"),
            "s": c["face"] ?? "#2c3442", "e": glow(c["glow"] ?? P("screen")), "E": glow("#ffffff"),
            "x": glow(sk.body == "suit" ? "#3dffb0" : col.main), "y": glow("#5ef0ff"), "z": glow("#ffd65a"),
            "f": c["face"] ?? "#16171c", "p": "#5aa7ff",
        ]
        tp["r"] = c["cape"] ?? col.main
        tp["R"] = dark(tp["r"]!)
        tp["B"] = dark(tp["b"]!)
        tp["T"] = dark(tp["t"]!)
        tp["D"] = dark(tp["d"]!)
        tp["+"] = lite(tp["b"]!)
        tp["q"] = "#f2c64a"
        tp["Q"] = dark(tp["q"]!)
        // Every colour has a darker twin for the back of the torso; a glowing one keeps its glow.
        // Same order as JS Object.keys: insertion order of the literal, then the later keys.
        let order: [Character] = ["a", "A", "b", "c", "C", "t", "d", "l", "L", "g", "s", "e", "E", "x", "y", "z", "f", "p", "r", "R", "B", "T", "D", "+", "q", "Q"]
        for k in order {
            let K = Character(k.uppercased())
            if K != k, tp[K] == nil, let v = tp[k] { tp[K] = v.hasPrefix("*") ? v : dark(v) }
        }
        for (k, v) in tp { bag["tp.\(k)"] = v }
        return bag
    }

    /// Props and effects held in front of the body (sprites.js propParts).
    static func propParts(_ S: (String, Int, Int) -> Void, _ pose: String, _ frame: Int, _ B: Int) {
        switch pose {
        case "done": S("prop.done.\(frame)", 0, 0)
        case "wait": S("prop.wait.\(frame)", 0, 0)
        case "game": S("prop.game.\(frame)", 0, B)
        case "keys": S("prop.keys.\(frame % 4)", 0, B)
        case "read": S("prop.read.\(frame)", 0, B)
        case "dance": S("prop.dance.\(frame)", 0, 0)
        default: break
        }
    }

    // Mia and Bunbun from Monster Meal Time, every frame as the game draws them (Art.game; sprites.js
    // gameBody). The page shows the frame it is given (sprites.js plays them by the clock).
    static let gamePose: [String: String] = ["walk": "walk", "done": "happy", "dance": "happy", "sleep": "sleep"]
    private static var gameCache: [String: [PRect]] = [:]

    static func gameBody(_ skinId: String, _ pose: String, _ step: Int, _ col: ActorColors, _ ox: Int, _ oy: Int) -> [PGroup]? {
        guard let g = Art.game(skinId) else { return nil }
        let name = gamePose[pose] ?? "idle"
        guard let anim = g.anims[name] ?? g.anims["idle"], !anim.ms.isEmpty else { return nil }
        let i = ((step % anim.ms.count) + anim.ms.count) % anim.ms.count
        let key = "\(skinId):\(name):\(i):\(ox):\(oy)"
        var details = gameCache[key] ?? []
        if gameCache[key] == nil {
            let x0 = ox + BOX.W / 2 + anim.x, y0 = oy + BOX.H + anim.y
            let px = Art.colours(g.file, i * anim.w, anim.top, anim.w, anim.h)
            for y in 0..<anim.h {
                var run: (x: Int, w: Int, c: String?)? = nil
                for x in 0...anim.w {
                    let c = x < anim.w ? px[y * anim.w + x] : nil
                    if let r = run, r.c == c { run!.w += 1; continue }
                    if let r = run, let rc = r.c { details.append(PRect(x0 + r.x, y0 + y, r.w, 1, rc)) }
                    run = (x, 1, c)
                }
            }
            if gameCache.count > 400 { gameCache = [:] }
            gameCache[key] = details
        }
        var out = [PGroup(rects: [], details: details)]
        if gamePose[pose] == nil {
            let b = bag(nil, col)
            propParts({ k, x, y in out.append(part(k, ox + x, oy + y, b)) }, pose, step % 2, 0)
        }
        return out
    }

    static func buildBody(_ skinId: String, _ pose: String, _ step: Int, _ col: ActorColors, _ accessory: String?, _ ox: Int, _ oy: Int) -> [PGroup] {
        if let g = gameBody(skinId, pose, step, col, ox, oy) { return withAccessory(g, accessory, col, skinId) }
        // Drawn as a whole picture: the extra is fitted to its head.
        if let d = drawn[skinId] { return withAccessory(drawnBody(d, pose, step, col, ox, oy), accessory, col, skinId) }
        let sk = skins[skinId] ?? skins["commander"]!
        let b = bag(sk, col)
        var groups: [PGroup] = []
        func S(_ key: String, _ x: Int = 0, _ y: Int = 0) { groups.append(part(key, ox + x, oy + y, b)) }
        let frame = step % 2
        let sleeping = pose == "sleep"

        var bob = 0
        if pose == "rest" { bob = BREATH[step % 8] }
        if pose == "walk" { bob = step % 2 != 0 ? -1 : 0 }
        if pose == "read" { bob = frame }
        if pose == "dance" { bob = frame != 0 ? -1 : 1 }
        if sleeping { bob = 3 }
        let sway = pose == "walk" ? WALK_SWAY[step % 4] : pose == "rest" ? BREATH[(step + 6) % 8] : 0
        let B = bob

        // Behind the body: cape, tail, backpack. The cape swings out behind on the walk and its hem
        // ripples a frame behind the body.
        if sk.cape && !sleeping { S("cape.\(pose == "walk" ? WALK_FLAP[step % 4] : pose == "dance" ? frame * 2 : sway).\(step % 3)", 0, B) }
        if sk.tail { S("tail.\(pose == "walk" ? WALK_SWAY[step % 4] : frame)", 0, B) }
        if sk.backpack { S("backpack", 0, B) }
        // A moved extra moves whole: every part goes with its extra's slot (the headphones' cups with their band).
        let extras = accessoryParts(accessory)
        for p in extras where p.at == "behind" { let f = userFit(skinId, p.slot); S(p.key, f.x, B + f.y) }

        // Legs: the back leg in shadow; the walk is a 4-step cycle, a foot lifted on passing steps.
        if sleeping {
            S("legs.sleep")
        } else if pose == "walk" {
            let w = [(5, 0, 17, 0), (8, 1, 14, 0), (16, 0, 6, 0), (13, 0, 9, 1)][step % 4]
            S("leg.\(w.1).back", w.0)
            S("leg.\(w.3).front", w.2)
        } else if pose == "dangle" {
            S("legs.dangle.back")
            S("legs.dangle.front")
        } else {
            S("leg.0.back", 6)
            S("leg.0.front", 16)
        }

        S("torso.\(sk.body)", 0, B)

        // Head. Helmet-like heads are shorter than faces: they sit down on the body.
        let H = B + (["robot": 4, "droid": 3, "astronaut": 3][sk.head] ?? 0)
        let z = sleeping ? ".asleep" : ""
        switch sk.head {
        case "helmet": S("head.helmet", 0, H)
        case "face": S("head.face", 0, H); S("face\(z)", 0, H)
        case "cat": S("head.cat.ear.left", 0, H); S("head.cat.ear.right", 0, H); S("head.cat", 0, H); S("face.cat\(z)", 0, H)
        case "bunny": S("head.bunny.ear.left", 0, H); S("head.bunny.ear.right", 0, H); S("head.cat", 0, H); S("face.cat\(z)", 0, H)
        case "robot": S("head.robot.antenna", 0, H); S("head.robot.light", 0, H); S("head.robot", 0, H); S("face.robot\(z)", 0, H)
        case "droid": S("head.droid.horn.left", 0, H); S("head.droid.horn.right", 0, H); S("head.droid", 0, H); S("face.droid\(z)", 0, H)
        case "ninja": S("head.ninja.tail.\(frame)", 0, H); S("head.ninja", 0, H); S("face.ninja\(z)", 0, H)
        case "astronaut": S("head.astronaut", 0, H); S("face.astronaut\(z)", 0, H)
        default: break
        }
        // Hair and hats over the face.
        if sk.hat == "hair" || sk.hat == "chef" || sk.hat == "crown" || sk.hat == "starhat" { S("hair.short", 0, H) }
        if sk.hat == "messy" { S("hair.messy", 0, H) }
        if sk.hat == "spiky" { S("hair.spiky", 0, H) }
        if sk.hat == "chef" { S("hat.chef", 0, H) }
        if sk.hat == "crown" { S("hat.crown", 0, H) }
        if sk.hat == "starhat" { S("hat.starhat", 0, H) }
        if sk.hat == "dragonhelm" { S("hat.dragonhelm", 0, H) }
        if sk.specs { S("specs", 0, H) }

        propParts({ S($0, $1, $2) }, pose, frame, B)

        // Accessory on top of everything.
        for p in extras where p.at != "behind" {
            let f = userFit(skinId, p.slot)
            S(p.key, f.x, f.y + (p.at == "hips" ? B : p.at == "neck" ? H : H + fitOf(sk.head, p.at)))
        }
        return groups
    }

    /// An extra, made for the stock head (top of the hair at y 0, the bean eyes on row 12, the middle
    /// at x 14): its parts, each saying what it hangs on (the top of the head, the eyes, or the back of
    /// the head at eye height). As EXTRAS in sprites.js.
    static let EXTRAS: [String: [String]] = [
        "partyhat": ["top"], "flower": ["top"], "glasses": ["eyes", "eyes", "eyes"], "sunglasses": ["eyes", "eyes", "eyes"],
        "headphones": ["top", "back"], "halo": ["top", "top"], "bow": ["top"], "vr": ["back", "eyes", "eyes"],
        "santahat": ["top"], "antlers": ["top"],
        "tiara": ["top"], "starglasses": ["eyes", "eyes", "eyes"], "tophat": ["top"],
        "elfhat": ["top"], "earmuffs": ["top"],
        "lionhead": ["top"], "wealthhat": ["top"], "buns": ["top"],
        "hearts": ["top"], "cupidwings": ["behind", "behind"], "heartglasses": ["eyes", "eyes", "eyes"], "flowercrown": ["top"],
        "bunnyears": ["top"], "eggshell": ["top"], "bonnet": ["top"],
        "dragonhorns": ["top"], "racerband": ["top"], "strawhat": ["top"],
        "foxmask": ["top"], "sunhat": ["top"], "snorkel": ["eyes", "back"],
        "pomelohat": ["top"], "moonhairpin": ["top"],
        "witchhat": ["top"], "pumpkinhead": ["top"], "devilhorns": ["top"],
        "foxtail": ["behind"], "dinotail": ["behind"], "deviltail": ["behind"], "batwings": ["behind", "behind"], "jetpack": ["behind"], "thong": ["hips"], "tutu": ["hips"], "hulaskirt": ["hips"], "duckfloat": ["hips"], "superbriefs": ["hips"], "bowtie": ["neck"], "goldchain": ["neck"], "scarf": ["neck"], "lei": ["neck"], "mustache": ["eyes"], "clownnose": ["eyes"],
    ]
    /// Where an extra hangs on each kind of head, from the stock head's (the back of the head goes with
    /// the eyes); extras on the body ("neck", "hips", "behind") move with the body. As HEAD_FIT in sprites.js.
    static let HEAD_FIT: [String: [String: Int]] = ["robot": ["eyes": -2], "droid": ["top": -1, "eyes": -5], "astronaut": ["top": -1, "eyes": -1], "helmet": ["eyes": -4]]
    static func fitOf(_ head: String?, _ at: String) -> Int { HEAD_FIT[head ?? ""]?[at == "back" ? "eyes" : at] ?? 0 }
    /// Where the player moved the extras on one look (調整位置): skin -> slot -> (dx, dy) in fine pixels,
    /// at most FIT_MAX each way. The back of the head goes with the eyes. As FITS in sprites.js.
    public static let FIT_MAX = 8
    public static var fits: [String: [String: [Int]]] = [:]
    /// Goes up whenever the looks change (home-made, drawn, fits): pictures kept by skin are drawn again.
    public static var looksStamp = 0
    static func userFit(_ skinId: String, _ at: String) -> (x: Int, y: Int) {
        guard let v = fits[skinId]?[at == "back" ? "eyes" : at], v.count == 2 else { return (0, 0) }
        return (max(-FIT_MAX, min(FIT_MAX, v[0])), max(-FIT_MAX, min(FIT_MAX, v[1])))
    }
    /// The slots, head to toe (the wardrobe groups the extras this way; 調整位置 keeps one fit a slot). As SLOTS in sprites.js
    public static let SLOTS = ["top", "eyes", "mouth", "neck", "hips", "behind"]
    /// Extras hung on the eye row but worn with glasses: the mustache and the clown nose (口鼻)
    static let OWN_SLOT = ["mustache": "mouth", "clownnose": "mouth"]
    /// The slot an extra sits in (one of SLOTS), or nil.
    public static func extraSlot(_ acc: String?) -> String? {
        guard let acc, let at = EXTRAS[acc]?.first else { return nil }
        return OWN_SLOT[acc] ?? (at == "back" ? "eyes" : at)
    }
    /// Several extras at once, one a slot: "partyhat,foxtail,bowtie". As wornList, wearToggle, accessoryParts in sprites.js
    static let SLOT_ORDER = ["behind", "hips", "neck", "eyes", "mouth", "top"]
    public static func wornList(_ acc: String?) -> [String] {
        var seen = Set<String>()
        return (acc ?? "").split(separator: ",", omittingEmptySubsequences: false).map(String.init).filter { EXTRAS[$0] != nil && seen.insert($0).inserted }
    }
    /// Put on an extra (taking off whatever was in its slot), or take it off if it is on
    public static func wearToggle(_ acc: String?, _ id: String) -> String {
        let worn = wornList(acc)
        if worn.contains(id) { return worn.filter { $0 != id }.joined(separator: ",") }
        guard EXTRAS[id] != nil else { return worn.joined(separator: ",") }
        return (worn.filter { extraSlot($0) != extraSlot(id) } + [id]).joined(separator: ",")
    }
    static func accessoryParts(_ acc: String?) -> [(at: String, key: String, slot: String)] {
        let rank = { (a: String) in SLOT_ORDER.firstIndex(of: extraSlot(a) ?? "") ?? 0 }
        let worn = wornList(acc).enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
        return worn.flatMap { a in (EXTRAS[a] ?? []).enumerated().map { ($1, "acc.\(a).\($0)", extraSlot(a) ?? $1) } }
    }

    /// An extra on a character drawn as a whole picture (one drawn by hand, the knight): its head found
    /// in the picture as it stands in this frame (the top row, the middle of the rows under it, where
    /// it narrows into the body), and the extra moved there. As withAccessory in sprites.js.
    static func withAccessory(_ groups: [PGroup], _ acc: String?, _ col: ActorColors, _ skinId: String) -> [PGroup] {
        let parts = accessoryParts(acc)
        guard !parts.isEmpty, let first = groups.first else { return groups }
        var rows: [Int: (lo: Int, hi: Int)] = [:]
        for r in first.rects + first.details {
            if let have = rows[r.y] { rows[r.y] = (min(have.lo, r.x), max(have.hi, r.x + r.w)) } else { rows[r.y] = (r.x, r.x + r.w) }
        }
        guard let top = rows.keys.min() else { return groups }
        var mid = 0.0, n = 0.0
        for y in top..<(top + 4) { if let r = rows[y] { mid += Double(r.lo + r.hi) / 2; n += 1 } }
        mid = n > 0 ? mid / n : 14
        // The head ends where the rows narrow by a quarter (a neck), or after 18 rows.
        var widest = 0, headH = 18
        for y in top..<(top + 26) {
            guard let r = rows[y] else { continue }
            let w = r.hi - r.lo
            if y - top >= 8 && Double(w) < Double(widest) * 0.75 { headH = y - top; break }
            widest = max(widest, w)
        }
        let eyes = top + Int(jsRound(Double(headH) * 0.68))
        // Sparse drawings may have no row at eye height. Snap the strap to the same pixel as JS.
        let left = rows[eyes]?.lo ?? Int(jsFloor(mid - 12))
        let dx = Int(jsRound(mid)) - 14
        // The body: from the neck down to the feet (the box's torso starts on row 19, its feet end on row 36).
        let neck = top + headH
        let feet = (rows.keys.max() ?? top) + 1
        let b = bag(nil, col)
        var behind: [PGroup] = [], front: [PGroup] = []
        for p in parts {
            let f = userFit(skinId, p.slot)
            let (mx, my) = p.at == "top" ? (dx, top + 1) : p.at == "eyes" ? (dx, eyes - 12) : p.at == "back" ? (left - 2, eyes - 12)
                : p.at == "hips" ? (dx, feet - 36) : (dx, neck - 19)
            if p.at == "behind" { behind.append(part(p.key, mx + f.x, my + f.y, b)) } else { front.append(part(p.key, mx + f.x, my + f.y, b)) }
        }
        return behind + groups + front
    }

    // Full-size character: the body box sits bottom-left of a 64x56 canvas with room for props.
    static let OX = 15, OY = 18
    /// skins / drawn are shared by the island (main thread) and the room (its own queue): building a
    /// character and changing the looks both hold this.
    public static let lock = NSRecursiveLock()

    public static func buildCharacter(_ skinId: String, _ pose: String, _ frame: Int, _ col: ActorColors, accessory: String? = nil, prop: Bool = true) -> [PGroup] {
        lock.lock(); defer { lock.unlock() }
        if drawn[skinId]?.motion?.clip(pose) != nil { return buildBody(skinId, pose, frame, col, accessory, OX, OY) }
        var groups: [PGroup] = []
        let b = bag(nil, col)
        func S(_ key: String) { groups.append(part(key, 0, 0, b)) }
        let f = frame % 2
        // Props behind the body.
        if pose == "type" && prop { S("desk.type"); S("desk.type.\(f)") }
        if pose == "command" && prop { S("desk.command"); S("desk.command.\(f)") }
        if pose == "paint" && prop { S("desk.paint"); S("desk.paint.\(f)") }
        groups += buildBody(skinId, pose, frame, col, accessory, OX, OY)
        if pose == "paint" { S("desk.brush.\(f)") }
        if pose == "command" && prop && f != 0 { S("desk.command.spark") }
        return groups
    }

    // Mini characters (room mode): the same art without props.
    public static let MINI = (W: 14, H: 23, anchor: 7, feet: 23)
    static let MINI_OY = MINI.H * RES - BOX.H
    static let FX_SIZE: [String: (w: Int, h: Int)] = ["bug": (16, 16), "chest": (16, 12), "ufo": (32, 16), "butterfly": (8, 6), "heart": (8, 7)]
    /// The little effects (sprites.js FX): a bug a mate fights, a parcel (frame 1 is open), a UFO, a
    /// butterfly, a heart. w x h logical pixels.
    public static func fx(_ kind: String, _ frame: Int) -> (w: Int, h: Int, groups: [PGroup])? {
        guard let size = FX_SIZE[kind] else { return nil }
        lock.lock(); defer { lock.unlock() }      // drawn on the room's queue (a UFO) and on main (the island's bug)
        let frames = Art.fx(kind) ?? [[]]
        let n = max(1, frames.count)
        let keys = frames.isEmpty ? [] : frames[((frame % n) + n) % n]
        return (size.w, size.h, keys.map { part($0, 0, 0, [:]) })
    }

    public static func buildMini(_ skinId: String, _ pose: String, _ frame: Int, _ col: ActorColors, accessory: String? = nil) -> [PGroup] {
        lock.lock(); defer { lock.unlock() }
        return buildBody(skinId, pose, frame, col, accessory, 0, MINI_OY)
    }

    // ---- Drawn characters --------------------------------------------------------
    public static let ART = (W: 48, H: 44)
    public static let legacyWidth = 32
    static let ART_POSES = ["base", "walk", "work", "sleep", "happy"]
    static let ART_KEYS = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")

    public final class Drawn {
        public var motion: ImportedMotion?
        var pics: [String: [String?]] = [:]
        var legs: Legs?
        var cache: [String: [PGroup]] = [:]
        var base: [String?] { pics["base"]! }
    }
    struct Legs { let top, bottom: Int; let legTop: Int?; let split: Double }

    /// 小騎士（《怪物食光》的米亞和邦邦照遊戲本身的每一格畫：Art.game、gameBody）
    public static var drawn: [String: Drawn] = [
        "knight": makeDrawn(["base": knightArt()]),
    ]

    public static func decodeArt(pal: [String], px: String, width: Int = 32) -> [String?] {
        // RLE runs can cross source rows. Center each decoded row independently.
        let stride = width == ART.W ? ART.W : legacyWidth
        let inset = (ART.W - stride) / 2
        var out = [String?](repeating: nil, count: ART.W * ART.H)
        var i = 0
        var num = ""
        for ch in px {
            if ch.isNumber { num.append(ch); continue }
            guard ch == "." || ch.isLetter else { num = ""; continue }
            let n = Int(num) ?? 1
            num = ""
            var c: String? = nil
            if ch != ".", let k = ART_KEYS.firstIndex(of: ch), k < pal.count { c = pal[k] }
            var j = 0
            while j < max(n, 1) && i < stride * ART.H {
                out[(i / stride) * ART.W + inset + i % stride] = c
                i += 1
                j += 1
            }
        }
        return out
    }

    static func findLegs(_ px: [String?]) -> Legs? {
        let W = ART.W
        func runs(_ y: Int) -> [(Int, Int)] {
            var out: [(Int, Int)] = []
            var from = -1
            for x in 0...W {
                let on = x < W && px[y * W + x] != nil
                if on && from < 0 { from = x }
                if !on && from >= 0 { out.append((from, x - 1)); from = -1 }
            }
            return out
        }
        var top = -1, bottom = -1
        for y in 0..<ART.H where !runs(y).isEmpty { if top < 0 { top = y }; bottom = y }
        if bottom < 0 { return nil }
        var y = bottom
        var skipped = 0
        while y > top && runs(y).count < 2 && skipped < 2 { y -= 1; skipped += 1 }
        var legTop = -1
        let legEnd = y
        while y > top && runs(y).count >= 2 { legTop = y; y -= 1 }
        if legTop < 0 || bottom - legTop < 1 { return Legs(top: top, bottom: bottom, legTop: nil, split: 0) }
        legTop = min(max(legTop, bottom - Int((Double(bottom - top) * 0.45).rounded(.down))), legEnd)
        let r = runs(legTop)
        guard !r.isEmpty else { return Legs(top: top, bottom: bottom, legTop: nil, split: 0) }
        let mid = Double(r[0].0 + r[r.count - 1].1) / 2
        var split = mid
        var best = Double.infinity
        for i in 1..<max(r.count, 1) where r.count > 1 {
            let gap = Double(r[i - 1].1 + r[i].0) / 2
            if abs(gap - mid) < best { best = abs(gap - mid); split = gap }
        }
        return Legs(top: top, bottom: bottom, legTop: legTop, split: split)
    }

    public static func makeDrawn(_ art: [String: [String?]]) -> Drawn {
        let d = Drawn()
        for k in ART_POSES { if let p = art[k] { d.pics[k] = p } }
        if d.pics["base"] == nil { d.pics["base"] = [String?](repeating: nil, count: ART.W * ART.H) }
        d.legs = findLegs(d.base)
        return d
    }

    static func drawnBody(_ d: Drawn, _ pose: String, _ step: Int, _ col: ActorColors, _ ox: Int, _ oy: Int) -> [PGroup] {
        let clip = d.motion?.clip(pose)
        let index = clip.map { $0.frames.indices.contains(step - 10000) ? step - 10000 : 0 }
        let key = index.map { "clip:\(pose):\($0):\(ox):\(oy)" } ?? "\(pose):\(pose == "walk" ? step % 4 : pose == "rest" ? step % 8 : step % 2):\(ox):\(oy)"
        var groups: [PGroup]
        if let hit = d.cache[key] { groups = hit } else {
            let f = step % 2
            let work = ["type", "command", "game", "read", "paint"].contains(pose)
            let legs = d.legs?.legTop != nil ? d.legs : nil
            var pic = d.base
            var picIsBase = true
            var all = (0, 0), body = (0, 0), legL = (0, 0), legR = (0, 0)
            var mirror = false, feetOnly = false
            func use(_ p: [String?]?) { if let p { pic = p; picIsBase = false } }
            if let index, let clip { use(clip.frames[index]) }
            else if pose == "walk", let w = d.pics["walk"] { if step % 2 != 0 { pic = d.base } else { use(w) }; body = (0, step % 2) }
            else if pose == "walk", legs != nil {
                let s4 = step % 4
                legL = ([-1, 0, 1, 0][s4], [-1, 0, 0, 0][s4])
                legR = ([1, 0, -1, 0][s4], [0, 0, -1, 0][s4])
                body = (0, s4 % 2)
            } else if pose == "walk" { all = (0, step % 2 != 0 ? -1 : 0) }
            else if pose == "rest" { body = (0, BREATH[step % 8]) }
            else if work, let w = d.pics["work"] { if f != 0 { use(w) } }
            else if work { body = (0, f) }
            else if pose == "sleep", let s = d.pics["sleep"] { use(s) }
            else if pose == "sleep", let lg = legs { feetOnly = true; body = (0, lg.bottom - lg.legTop! - 1 + f) }
            else if pose == "sleep" { body = (0, f) }
            else if pose == "done" { use(d.pics["happy"]); all = (0, f != 0 ? 0 : -3) }
            else if pose == "dance" { use(d.pics["happy"]); all = (f != 0 ? 1 : -1, f != 0 ? -1 : 0); mirror = f != 0 }
            else if pose == "dangle", legs != nil { legL = (f != 0 ? 1 : -1, 0); legR = (f != 0 ? -1 : 1, 0) }

            let W = ART.W
            let x0 = ox + 14 - W / 2
            let y0 = oy + BOX.H - ART.H
            var layers: [(test: (Int, Int) -> Bool, at: (Int, Int))] = []
            if !picIsBase {
                layers.append(({ _, _ in true }, (all.0 + body.0, all.1 + body.1)))
            } else if let lg = legs {
                let legTop = lg.legTop!, split = lg.split, bottom = lg.bottom
                func leg(_ left: Bool, _ mv: (Int, Int)) -> (test: (Int, Int) -> Bool, at: (Int, Int)) {
                    ({ x, y in y >= legTop && (left ? Double(x) < split : Double(x) >= split) && (!feetOnly || y >= bottom - 1) }, (all.0 + mv.0, all.1 + mv.1))
                }
                layers.append(leg(true, legL))
                layers.append(leg(false, legR))
                layers.append(({ _, y in y < legTop }, (all.0 + body.0, all.1 + body.1)))
            } else {
                layers.append(({ _, _ in true }, (all.0 + body.0, all.1 + body.1)))
            }
            var details: [PRect] = []
            for (test, at) in layers {
                for y in 0..<ART.H {
                    var run: (x: Int, w: Int, c: String?)? = nil
                    for x in 0...W {
                        let sx = mirror ? W - 1 - x : x
                        let c: String? = x < W && test(sx, y) ? pic[y * W + sx] : nil
                        if let r = run, r.c == c { run!.w += 1; continue }
                        if let r = run, let rc = r.c { details.append(PRect(x0 + at.0 + r.x, y0 + at.1 + y, r.w, 1, rc)) }
                        run = (x, 1, c)
                    }
                }
            }
            groups = [PGroup(rects: [], details: details)]
            d.cache[key] = groups
        }
        if index != nil { return groups }
        var out = groups
        let b = bag(nil, col)
        propParts({ k, x, y in out.append(part(k, ox + x, oy + y, b)) }, pose, step % 2, 0)
        return out
    }

    /// The little knight of Number Dungeon, as his author drew him for this: a white helm with rounded
    /// corners and an off-centre black T, on the middle 32 columns of the board (Art.picture).
    static func knightArt() -> [String?] {
        var px = [String?](repeating: nil, count: ART.W * ART.H)
        guard let pic = Art.picture("knight") else { return px }
        for y in 0..<min(pic.h, ART.H) { for x in 0..<min(pic.w, legacyWidth) {
            if let c = pic.px[y * pic.w + x] { px[y * ART.W + (ART.W - legacyWidth) / 2 + x] = c }
        } }
        return px
    }

    // ---- Home-made characters ------------------------------------------------------
    public static let PARTS: [String: [(String, String)]] = [
        "head": [("face", "人臉"), ("cat", "貓貓"), ("bunny", "兔兔"), ("robot", "機器人"), ("droid", "暴走機器人"), ("ninja", "忍者頭巾"), ("astronaut", "太空頭盔"), ("helmet", "白盔")],
        "hat": [("none", "光頭"), ("hair", "短髮"), ("messy", "亂髮"), ("chef", "廚師帽"), ("spiky", "刺蝟頭"), ("crown", "王冠"), ("dragonhelm", "龍角頭盔"), ("starhat", "星星帽")],
        "body": [("shirt", "襯衫"), ("labcoat", "實驗袍"), ("fur", "毛茸茸"), ("metal", "金屬"), ("mech", "機甲"), ("gi", "忍者服"), ("apron", "圍裙"), ("suit", "太空衣"), ("plain", "素面"), ("jacket", "皮衣"), ("robe", "王袍"), ("armor", "鎧甲"), ("starrobe", "星空袍")],
        "extra": [("none", "無"), ("tail", "貓尾巴"), ("cape", "披風"), ("backpack", "背包"), ("specs", "眼鏡")],
    ]
    static func hasPart(_ kind: String, _ key: String?) -> Bool { PARTS[kind]?.contains { $0.0 == key } ?? false }

    public static func skinFor(head: String?, hat: String?, body: String?, extra: String?, colors C: [String: String]) -> Skin {
        let head = hasPart("head", head) ? head! : "face"
        let body = hasPart("body", body) ? body! : "shirt"
        let extra = hasPart("extra", extra) ? extra! : "none"
        let skin = C["skin"] ?? P("skin")
        let cloth = C["body"] ?? "#f4f4f6"
        let furry = head == "cat" || head == "bunny"
        let coat = furry || ["robot", "droid", "astronaut", "helmet"].contains(head) ? skin : cloth
        let cape = C["cape"] ?? "#b8323a"
        var sk = Skin(
            head: head,
            hat: head == "face" && hasPart("hat", hat) && hat != "none" ? hat : nil,
            body: body,
            specs: extra == "specs" && head == "face",
            tail: extra == "tail",
            cape: extra == "cape",
            backpack: extra == "backpack",
            c: [
                "skin": skin, "hair": C["hair"] ?? "#3a2a20", "body": cloth, "bodyShade": dark(cloth), "belly": lite(cloth), "trim": dark(cloth),
                "leg": C["leg"] ?? "#3b4256", "boot": C["boot"] ?? "#262a38", "hand": head == "face" || head == "ninja" ? skin : coat,
                "head": head == "ninja" ? cloth : coat, "headShade": dark(coat), "helmet": coat, "helmetShade": dark(coat),
                "plate": lite(coat), "face": "#16171c", "glow": "#d8f1ff",
                "cape": cape, "capeDark": dark(cape), "capeLite": lite(cape),
            ])
        if furry && sk.body == "fur" {
            let h = sk.c["head"]!
            sk.c["body"] = h; sk.c["bodyShade"] = dark(h); sk.c["belly"] = lite(h); sk.c["leg"] = h; sk.c["boot"] = dark(h)
        }
        return sk
    }
}
