import Foundation

// Procedural pixel art for the cast, ported from Deskmates' sprites.js line for line.
// Characters live on a 32x28 logical grid (64x56 fine pixels), facing right. A drawing is a list of
// groups; each group's rects get a one-pixel edge in a darker shade of their own colour (no black
// outlines), then the group's details go on top. Colours are CSS strings; a leading * glows.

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

    static let PAL: [String: String] = [
        "line": "#2b2233", "eye": "#2b2233", "shine": "#ffffff", "gold": "#e8b13a", "belt": "#4a3424",
        "wood": "#9c6b3c", "woodDark": "#7a522c", "grip": "#6b4423", "steel": "#9aa3b2", "steelDark": "#6d7685",
        "page": "#fbf6e6", "ink": "#cdbf9f", "cover": "#8a4b2a", "spark": "#ffd65a", "blush": "#f5a3a3",
        "screen": "#7ad1ff", "skin": "#f6cfa6",
    ]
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
    ]

    static let SH = "rgba(40,20,60,0.2)"
    static let SH2 = "rgba(40,20,60,0.36)"
    static let HL = "rgba(255,255,255,0.3)"
    static let HL2 = "rgba(255,255,255,0.6)"
    static func glow(_ c: String) -> String { "*\(c)" }
    static func twinkle(_ x: Int, _ y: Int, _ c: String) -> [PRect] { [PRect(x, y - 1, 1, 3, c), PRect(x - 1, y, 3, 1, c)] }

    static let BREATH = [0, 0, 1, 1, 1, 0, 0, 0]
    static let WALK_SWAY = [0, 1, 0, -1]
    static let WALK_FLAP = [2, 3, 2, 1]
    static let BOX = (W: 28, H: 36)

    static func dark(_ c: String) -> String { Tone.dark(c) }
    static func lite(_ c: String) -> String { Tone.lite(c) }
    static func shade(_ c: String) -> String { Tone.shade(c) }

    // Rows of letters into detail runs; outer pixels of each layer take a deeper shade of their colour.
    static func layer(_ groups: inout [PGroup], _ rows: [String], _ pal: [Character: String], _ ox: Int, _ oy: Int, edge: Bool = true) {
        let grid = rows.map { Array($0) }
        func at(_ x: Int, _ y: Int) -> Character {
            guard y >= 0, y < grid.count, x >= 0, x < grid[y].count else { return "." }
            return grid[y][x]
        }
        func solid(_ ch: Character) -> Bool { ch != "." && ch != " " && pal[ch] != nil }
        var details: [PRect] = []
        for (y, row) in grid.enumerated() {
            var run: (x: Int, w: Int, color: String?)? = nil
            for x in 0...row.count {
                let ch = at(x, y)
                var color = solid(ch) ? pal[ch] : nil
                if let cc = color, edge, !cc.hasPrefix("*"),
                   ![at(x - 1, y), at(x + 1, y), at(x, y - 1), at(x, y + 1)].allSatisfy(solid) { color = shade(cc) }
                if let r = run, r.color == color { run!.w += 1; continue }
                if let r = run, let rc = r.color { details.append(PRect(ox + r.x, oy + y, r.w, 1, rc)) }
                run = (x, 1, color)
            }
        }
        groups.append(PGroup(rects: [], details: details))
    }

    /// {a: base} -> {a: base, A: shadow}, plus extras passed through.
    static func pal(_ base: [Character: String], _ extra: [Character: String] = [:]) -> [Character: String] {
        var out = extra
        for (k, v) in base {
            out[k] = v
            let K = Character(k.uppercased())
            if out[K] == nil { out[K] = dark(v) }
        }
        return out
    }

    static let FACE: [String] = [
        "....kkkkkkkkkkkkkkkk....",
        "..kkkkkkkkkkkkkkkkkkkk..",
        ".kkkkkkkkkkkkkkkkkkkkkk.",
    ] + Array(repeating: "kkkkkkkkkkkkkkkkkkkkkkkk", count: 12) + [
        ".Kkkkkkkkkkkkkkkkkkkkkk.",
        "..KKkkkkkkkkkkkkkkkkkk..",
        "....KKKKKKKKKKKKKKKK....",
    ]
    static let HELM: [String] = [
        "WWWWWWWWWWWWWWWWWWWWWWWW",
        "WWWWWWWWWWWWWWWWWWWWWWWW",
        "WWWWHHHHWWWWWWWWWWWWWWWW",
        "WWWWHHHHWWWWWWWWWWWWWWWW",
        "WWHHWWWWWWWWWWWWWWWWWWWW",
        "WWHHWWWWWWWWWWWWWWWWWWWW",
        "WWHHWWVVVVVVVVVVVVVVVVWW",
        "WWHHWWVVVVVVVVVVVVVVVVWW",
        "WWWWWWVVVVVVVVVVVVVVVVWW",
        "WWWWWWVVVVVVVVVVVVVVVVWW",
    ] + Array(repeating: "WWWWWWWWWWWWVVVVWWWWWWWW", count: 4) + Array(repeating: "SSWWWWWWWWWWVVVVWWWWWWWW", count: 4) + [
        "..SSSSSSSSSSVVVVSSSSSS..",
        "..SSSSSSSSSSVVVVSSSSSS..",
    ]
    static let HAIR: [String: [String]] = [
        "hair": [
            "........hhhhhhhhhh........",
            ".....hhhhhhhhhhhhhhhh.....",
            "...hhhhhh++++hhhhhhhhhh...",
            "..hhhhh++++hhhhhhhhhhhhh..",
            ".hhhhhhhhhhhhhhhhhhhhhhhh.",
            ".hhhhhhhhhhhhhhhhhhhhhhhhh",
            "hhhhhhhhhHhhhhhhhhhHhhhhhh",
            "hhhhhHHh.hhh....hhh..hhhh.",
            "hhhhH.....h..........hh...",
            "hhhH......................",
            ".hH.......................",
        ],
        "messy": [
            "....h...hh.....h..........",
            "...hhh.hhhh...hhh...h.....",
            "..hhhhhhhhhhhhhhhhhhhh....",
            ".hhhh++++hhhhhhhhhhhhhh...",
            "hhhhhhhhhhhhhhhhhhhhhhhhh.",
            "hhhhhhhhhhhhhhhhhhhhhhhhhh",
            "hhhhhhHhhhhHhhhhhhHhhhhhhh",
            "hhhhhH..hhh......hh...hhhh",
            "hhhhH.................hhh.",
            "hhhH..................h...",
            "hhH.......................",
            ".h........................",
        ],
    ]
    static let CHEF_HAT: [String] = [
        ".....wwwww..wwwww.....",
        "...wwwwwwwwwwwwwwwww..",
        "..wwwwwwwwwwwwwwwwwww.",
        ".wwwwwwwwwwwwwwwwwwwww",
        ".wwwWwwwwwWwwwwwWwwwww",
        ".wwwWwwwwwWwwwwwWwwww.",
        "..wwWwwwwwWwwwwwWwww..",
        "..wwwwwwwwwwwwwwwwww..",
        "..WWWWWWWWWWWWWWWWWW..",
        "..wwwwwwwwwwwwwwwwww..",
        "..wwwwwwwwwwwwwwwwww..",
        "..WWWWWWWWWWWWWWWWWW..",
    ]
    static let ROBOT_HEAD: [String] = [
        "..aaaaaaaaaaaaaaaaaaaa..",
        ".a++aaaaaaaaaaaaaaaaaaa.",
        "aa+aaaaaaaaaaaaaaaaaaaaa",
    ] + Array(repeating: "aaasssssssssssssssssssaa", count: 11) + [
        "aaaaaaaaaaaaaaaaaaaaaaaa",
        "AaaaaaaaaaaaaaaaaaaaaaaA",
        ".AAAAAAAAAAAAAAAAAAAAAA.",
    ]
    static let DROID_HEAD: [String] = [
        "..aaaaaaaaaaaaaaaaaaaa..",
        ".aaaaaaaaaaaaaaaaaaaaaa.",
        "aa+++aaaaaaaaaaaaaaaaaaa",
    ] + Array(repeating: "aaffffffffffffffffffffaa", count: 9) + [
        "AaaaaaaaaaaaaaaaaaaaaaaA",
        ".AAaffffffffffffffffaAA.",
        "..AaftfftfftfftfftfaAA..",
        "...AAaaaaaaaaaaaaaaAA...",
    ]
    static let HORN = ["a..", "aa.", "aa.", "aaa", "aaa"]
    static let ASTRO_HELMET: [String] = [
        ".....wwwwwwwwwwwwwwww.....",
        "...wwwwwwwwwwwwwwwwwwww...",
        "..ww+++wwwwwwwwwwwwwwwww..",
        ".ww+wwwwwwwwwwwwwwwwwwwww.",
        ".wwwwvvvvvvvvvvvvvvvvvwww.",
    ] + Array(repeating: "wwwwvvvvvvvvvvvvvvvvvvvwww", count: 9) + [
        ".wwwwvvvvvvvvvvvvvvvvvwww.",
        ".Wwwwwwwwwwwwwwwwwwwwwwww.",
        "..WWwwwwwwwwwwwwwwwwwwWW..",
        "...WWWWWWWWWWWWWWWWWWWW...",
    ]
    static let EAR_L = [".a...", ".aa..", ".apa.", "aappa"]
    static let EAR_R = ["...a.", "..aa.", ".apa.", "appaa"]

    static let TORSO_SHAPE: [String] = [
        "....xxxxxxxxxx....",
        "...xxxxxxxxxxxx...",
        "...xxxxxxxxxxxx...",
        "..xxxxxxxxxxxxxx..",
        "..xxxxxxxxxxxxxx..",
        ".xxxxxxxxxxxxxxxx.",
        ".xxxxxxxxxxxxxxxx.",
    ] + Array(repeating: "xxxxxxxxxxxxxxxxxx", count: 5) + [
        ".xxxxxxxxxxxxxxxx.",
    ]
    typealias O = (Int, Int, Int, Int, Character)
    static let OUTFIT: [String: [O]] = [
        "plain": [(3, 0, 10, 1, "r"), (12, 1, 1, 1, "g")],
        "shirt": [(8, 1, 2, 6, "c"), (8, 6, 2, 1, "C"), (5, 1, 2, 1, "A"), (11, 1, 2, 1, "A"), (0, 8, 16, 1, "d"), (11, 8, 2, 1, "t"), (0, 9, 16, 3, "l"), (8, 10, 1, 2, "L")],
        "labcoat": [(6, 1, 4, 8, "c"), (6, 8, 4, 1, "C"), (5, 2, 1, 10, "A"), (10, 2, 1, 10, "A"), (12, 4, 1, 3, "p"), (6, 9, 4, 3, "l")],
        "fur": [(2, 1, 12, 1, "c"), (7, 2, 2, 1, "g"), (5, 3, 7, 7, "b"), (4, 4, 9, 5, "b")],
        "metal": [(3, 2, 10, 4, "s"), (4, 3, 1, 1, "x"), (6, 3, 1, 1, "y"), (8, 3, 1, 1, "z"), (3, 7, 10, 1, "A"), (3, 9, 10, 1, "A")],
        "mech": [(3, 1, 10, 7, "b"), (5, 2, 6, 5, "f"), (6, 3, 4, 3, "e"), (7, 4, 2, 1, "E"), (2, 9, 12, 1, "f"), (4, 10, 1, 1, "f"), (8, 10, 1, 1, "f"), (12, 10, 1, 1, "f")],
        "gi": [(5, 1, 1, 2, "b"), (6, 2, 1, 2, "b"), (7, 3, 2, 2, "b"), (10, 1, 1, 2, "b"), (9, 2, 1, 2, "b"), (0, 7, 16, 2, "c"), (10, 7, 2, 2, "C"), (10, 9, 1, 3, "C")],
        "apron": [(4, 1, 1, 3, "c"), (11, 1, 1, 3, "c"), (3, 4, 10, 8, "c"), (6, 6, 4, 2, "C"), (3, 4, 10, 1, "C")],
        "suit": [(3, 3, 2, 2, "c"), (7, 3, 5, 3, "s"), (8, 4, 1, 1, "x"), (10, 4, 1, 1, "y"), (0, 7, 16, 1, "t"), (6, 9, 1, 3, "A")],
    ]
    private static var torsoCache: [String: [String]] = [:]
    static func torsoRows(_ body: String) -> [String] {
        if let hit = torsoCache[body] { return hit }
        var g = TORSO_SHAPE.map { $0.map { $0 == "x" ? Character("a") : Character(".") } }
        for (x0, y, w0, h0, ch) in OUTFIT[body] ?? OUTFIT["shirt"]! {
            let (x, w) = x0 == 0 && w0 == 16 ? (0, 18) : (x0 + 1, w0)
            let h = y + h0 >= 12 ? h0 + 1 : h0
            for j in y..<(y + h) where j < g.count {
                for i in x..<(x + w) where i < g[j].count && g[j][i] != "." { g[j][i] = ch }
            }
        }
        for r in g.indices {
            guard let first = g[r].firstIndex(where: { $0 != "." }) else { continue }
            for i in first..<(first + 3) where i < g[r].count && g[r][i].isLowercase && g[r][i].isLetter {
                g[r][i] = Character(g[r][i].uppercased())
            }
        }
        let rows = g.map { String($0) }
        torsoCache[body] = rows
        return rows
    }

    // Props and effects around the body. No arms: props float in front of it.
    static func poseProps(_ g: ([PRect], [PRect]) -> Void, _ pose: String, _ frame: Int, _ col: ActorColors, _ B: Int) {
        func sparks(_ pts: [(Int, Int, String)]) { g([], pts.flatMap { twinkle($0.0, $0.1, $0.2) }) }
        func note(_ x: Int, _ y: Int, _ c: String) { g([], [PRect(x, y, 1, 6, c), PRect(x + 1, y, 2, 1, c), PRect(x + 2, y + 1, 1, 1, c), PRect(x - 3, y + 5, 3, 2, c)]) }
        switch pose {
        case "done":
            sparks(frame != 0 ? [(16, -10, P("shine")), (26, -6, P("spark")), (-2, -2, P("spark")), (28, -12, P("spark"))]
                   : [(18, -6, P("spark")), (27, -11, P("shine")), (0, -9, P("spark")), (-3, 0, P("shine"))])
        case "wait":
            g([], frame != 0 ? [PRect(30, 7, 2, 1, HL2), PRect(30, 11, 2, 1, HL2)] : [PRect(22, 7, 2, 1, HL2), PRect(22, 11, 2, 1, HL2)])
        case "game":
            g([PRect(13, 24 + B, 13, 5, "#3a3f4c"), PRect(13, 28 + B, 3, 3, "#3a3f4c"), PRect(23, 28 + B, 3, 3, "#3a3f4c")],
              [PRect(15, 26 + B, 3, 1, "#c9ced8"), PRect(16, 25 + B, 1, 3, "#c9ced8"), PRect(21, 25 + B, 2, 2, "#5aa7ff"), PRect(23, 27 + B, 2, 2, "#ffd65a"),
               PRect(13, 24 + B, 13, 1, HL), PRect(18, 26 + B - frame, 3, 2, "#e0405a")])
        case "read":
            var lines: [PRect] = []
            for i in 0..<4 {
                lines.append(PRect(15, 23 + i * 2 + B, i == 3 ? 2 : 4, 1, P("ink")))
                if i != (frame != 0 ? 1 : 3) { lines.append(PRect(21, 23 + i * 2 + B, i == 3 ? 2 : 4, 1, P("ink"))) }
            }
            g([PRect(13, 21 + B, 14, 10, P("cover"))],
              [PRect(14, 22 + B, 5, 8, P("page")), PRect(21, 22 + B, 5, 8, P("page")), PRect(19, 22 + B, 2, 8, SH2)] + lines + [PRect(13, 21 + B, 14, 1, HL)])
        case "dance":
            note(frame != 0 ? 27 : -2, frame != 0 ? -8 : -10, col.main)
        default:
            break
        }
    }

    static func buildBody(_ skinId: String, _ pose: String, _ step: Int, _ col: ActorColors, _ accessory: String?, _ ox: Int, _ oy: Int) -> [PGroup] {
        // Drawn as a whole picture: the extra is fitted to its head.
        if let d = drawn[skinId] { return withAccessory(drawnBody(d, pose, step, col, ox, oy), accessory, col) }
        let sk = skins[skinId] ?? skins["commander"]!
        let c = sk.c
        func cc(_ k: String) -> String { c[k] ?? "" }
        var groups: [PGroup] = []
        func L(_ rows: [String], _ p: [Character: String], _ x: Int, _ y: Int, _ edge: Bool = true) { layer(&groups, rows, p, ox + x, oy + y, edge: edge) }
        func g(_ rects: [PRect], _ details: [PRect] = []) { groups.append(PGroup(rects: rects.map { $0.moved(ox, oy) }, details: details.map { $0.moved(ox, oy) })) }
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

        if sk.cape {
            let flap = pose == "walk" ? WALK_FLAP[step % 4] : pose == "dance" ? frame * 2 : sway
            let x0 = 3 - flap
            func wave(_ i: Int) -> Int { (step + i) % 3 == 0 ? 1 : 0 }
            let hem = [0, 2, 4, 6].enumerated().map { i, dx in PRect(x0 + dx - 1, 33 + B, 2, 1 + wave(i), cc("cape")) }
            if !sleeping {
                g([PRect(6, 19 + B, 6, 3, cc("cape")), PRect(x0 + 1, 21 + B, 9 + flap, 6, cc("cape")), PRect(x0, 26 + B, 9 + flap, 7, cc("cape"))] + hem,
                  [PRect(x0, 27 + B, 1, 6, cc("capeDark")), PRect(x0 + 3, 24 + B, 1, 9, cc("capeDark")), PRect(x0 + 6, 25 + B, 1, 8, cc("capeDark")),
                   PRect(x0 + 4, 23 + B, 1, 9, cc("capeLite")), PRect(7, 19 + B, 4, 1, cc("capeLite"))])
            }
        }
        if sk.tail {
            let tip = pose == "walk" ? WALK_SWAY[step % 4] : frame
            g([PRect(1 + tip, 13 + B, 2, 4, cc("body")), PRect(1, 16 + B, 2, 9, cc("body")), PRect(2, 24 + B, 6, 2, cc("body"))],
              [PRect(1 + tip, 13 + B, 2, 2, cc("bodyShade")), PRect(1, 19 + B, 2, 1, cc("bodyShade"))])
        }
        if sk.backpack {
            g([PRect(2, 20 + B, 6, 9, cc("body"))], [PRect(2, 21 + B, 1, 7, cc("bodyShade")), PRect(4, 23 + B, 2, 3, "#8a93a6"), PRect(4, 24 + B, 1, 1, glow("#3dffb0"))])
        }

        func legPal(_ back: Bool) -> [Character: String] {
            back ? ["l": dark(cc("leg")), "L": dark(dark(cc("leg"))), "s": dark(cc("boot")), "S": dark(dark(cc("boot")))]
                 : ["l": cc("leg"), "L": dark(cc("leg")), "s": cc("boot"), "S": dark(cc("boot"))]
        }
        func leg(_ x: Int, _ lift: Int, _ back: Bool) { L(Array(repeating: "llllL", count: 2 - lift) + ["ssssss", "SSSSSS"], legPal(back), x, 32) }
        if sleeping {
            L(["llllllllL", "llllllllLsss", "LLLLLLLLLsss", ".........SSS"], legPal(false), 9, 32)
        } else if pose == "walk" {
            let w = [(5, 0, 17, 0), (8, 1, 14, 0), (16, 0, 6, 0), (13, 0, 9, 1)][step % 4]
            leg(w.0, w.1, true)
            leg(w.2, w.3, false)
        } else if pose == "dangle" {
            L(["llllL", "llllL", "sssss", "SSSSS"], legPal(true), 7, 32)
            L(["llllL", "llllL", "sssss", "SSSSS"], legPal(false), 16, 32)
        } else {
            leg(6, 0, true)
            leg(16, 0, false)
        }

        // Torso
        var tp: [Character: String] = [
            "a": cc("body"), "A": cc("bodyShade"), "b": c["plate"] ?? c["belly"] ?? cc("bodyShade"), "c": col.main, "C": col.dark,
            "t": c["trim"] ?? "#8a93a6", "d": "#2a2b33", "l": cc("leg"), "L": dark(cc("leg")), "g": P("gold"),
            "s": c["face"] ?? "#2c3442", "e": glow(c["glow"] ?? P("screen")), "E": glow("#ffffff"),
            "x": glow(sk.body == "suit" ? "#3dffb0" : col.main), "y": glow("#5ef0ff"), "z": glow(P("spark")),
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
        // Same order as JS Object.keys: insertion order of the literal, then the later keys.
        let order: [Character] = ["a", "A", "b", "c", "C", "t", "d", "l", "L", "g", "s", "e", "E", "x", "y", "z", "f", "p", "r", "R", "B", "T", "D", "+", "q", "Q"]
        for k in order {
            let K = Character(k.uppercased())
            if K != k, tp[K] == nil, let v = tp[k] { tp[K] = v.hasPrefix("*") ? v : dark(v) }
        }
        L(torsoRows(sk.body), tp, 5, 19 + B)

        // Head
        let H = B + (["robot": 4, "droid": 3, "astronaut": 3][sk.head] ?? 0)
        func eyeDots(_ color: String = P("eye"), _ at: [(Int, Int)] = [(8, 12), (22, 12)]) -> [PRect] {
            at.map { x, y in sleeping ? PRect(x - 1, y + 1 + H, 4, 1, color) : PRect(x, y + H, 2, 2, color) }
        }
        let blush = [PRect(5, 14 + H, 3, 2, P("blush")), PRect(23, 14 + H, 2, 2, P("blush"))]
        switch sk.head {
        case "helmet":
            L(HELM, ["W": cc("helmet"), "S": cc("helmetShade"), "H": P("shine"), "V": P("line")], 2, H)
        case "face":
            L(FACE, ["k": cc("skin"), "K": dark(cc("skin"))], 2, 1 + H)
            g([], eyeDots() + blush + [PRect(15, 15 + H, 2, 1, dark(dark(cc("skin"))))])
        case "cat":
            let ear: [Character: String] = ["a": cc("body"), "p": "#f6b8b8"]
            L(EAR_L, ear, 4, -3 + H)
            L(EAR_R, ear, 17, -3 + H)
            L(FACE, ["k": cc("body"), "K": cc("bodyShade")], 2, 1 + H)
            g([], [PRect(12, 2 + H, 1, 3, cc("bodyShade")), PRect(14, 2 + H, 1, 4, cc("bodyShade")), PRect(16, 2 + H, 1, 3, cc("bodyShade"))]
              + eyeDots("#3a3020")
              + [PRect(12, 13 + H, 7, 3, cc("belly")), PRect(14, 13 + H, 2, 1, "#e07a7a"), PRect(13, 15 + H, 1, 1, "#b07050"), PRect(16, 15 + H, 1, 1, "#b07050"),
                 PRect(5, 14 + H, 3, 2, P("blush")), PRect(25, 11 + H, 3, 1, "#a08a78"), PRect(25, 13 + H, 3, 1, "#a08a78")])
        case "robot":
            g([PRect(14, -4 + H, 2, 4, cc("bodyShade"))], [])
            g([PRect(13, -7 + H, 4, 3, col.main)], [PRect(14, -6 + H, 2, 1, glow(col.main))])
            L(ROBOT_HEAD, ["a": cc("head"), "A": cc("bodyShade"), "s": "#1b2b3a", "+": lite(cc("head"))], 2, H)
            g([PRect(0, 7 + H, 2, 4, cc("bodyShade"))], eyeDots("#7ff4ff", [(9, 10), (21, 10)]) + [PRect(14, 13 + H, 3, 1, "rgba(94,240,255,0.55)")])
        case "droid":
            let E = glow(cc("glow"))
            L(HORN, ["a": cc("plate")], 4, -5 + H)
            L(HORN.map { String($0.reversed()) }, ["a": cc("plate")], 21, -5 + H)
            L(DROID_HEAD, ["a": cc("head"), "A": cc("headShade"), "f": cc("face"), "t": "#c9ced8", "+": lite(cc("head"))], 2, -1 + H)
            g([], eyeDots(sleeping ? "#5a6070" : cc("glow"), [(6, 7), (21, 7)]) + [PRect(4, -5 + H, 1, 1, E), PRect(23, -5 + H, 1, 1, E)])
        case "ninja":
            let tail = frame != 0 ? [(-3, 6 + H, 6, 2), (-5, 9 + H, 5, 2)] : [(-3, 5 + H, 6, 2), (-4, 8 + H, 5, 2)]
            g(tail.map { PRect($0.0, $0.1, $0.2, $0.3, col.main) }, [])
            L(FACE, ["k": cc("head"), "K": cc("bodyShade")], 2, 1 + H)
            g([PRect(4, 9 + H, 22, 6, cc("skin"))], eyeDots() + [PRect(22, 14 + H, 2, 1, P("blush")), PRect(2, 4 + H, 24, 2, col.main), PRect(2, 4 + H, 24, 1, lite(col.main))])
        case "astronaut":
            L(ASTRO_HELMET, ["w": cc("head"), "W": cc("bodyShade"), "v": "#2a3b66", "+": P("shine")], 1, -1 + H)
            g([], eyeDots("#dfe8ff", [(8, 11), (21, 11)]) + [PRect(6, 4 + H, 4, 1, "#6a84c0"), PRect(5, 5 + H, 1, 3, "#6a84c0"), PRect(0, 7 + H, 1, 3, glow("#3dffb0")), PRect(6, 13 + H, 3, 1, "rgba(245,163,163,0.6)")])
        default:
            break
        }
        func hairPal(_ color: String) -> [Character: String] { ["h": color, "H": dark(color), "+": lite(color)] }
        if sk.hat == "hair" || sk.hat == "chef" { L(HAIR["hair"]!, hairPal(cc("hair")), 1, -1 + H) }
        if sk.hat == "messy" { L(HAIR["messy"]!, hairPal(cc("hair")), 1, -1 + H) }
        if sk.hat == "chef" { L(CHEF_HAT, ["w": "#ffffff", "W": "#d9dde6"], 3, -10 + H) }
        if sk.specs { g([], glassesAt(H, "#6a5040")) }

        poseProps({ g($0, $1) }, pose, frame, col, B)

        for part in accessoryParts(accessory, col) { g(part.rects.map { $0.moved(0, H) }, part.details.map { $0.moved(0, H) }) }
        return groups
    }

    /// One part of an extra: what it hangs on (the top of the head, the eyes, or the back of the head
    /// at eye height), its shapes and the marks on them.
    struct AccessoryPart { var at: String; var rects: [PRect]; var details: [PRect] }

    /// An extra, drawn for the stock head (top of the hair at y 0, the bean eyes on row 12, the middle
    /// at x 14). The same letters as accessoryParts in src/shared/sprites.js.
    static func accessoryParts(_ acc: String?, _ col: ActorColors) -> [AccessoryPart] {
        // Letter art: a letter a colour, `s` fine pixels a side (2: the body's own pixel size). With an
        // edge it is a shape of its own (rects); without, marks on the face (details). `lit` letters
        // glow, over `under` when given.
        func pix(_ at: String, _ x0: Int, _ y0: Int, _ rows: [String], _ colours: [Character: String],
                 s: Int = 2, edge: Bool = true, lit: String = "", under: String? = nil) -> AccessoryPart {
            var rects: [PRect] = [], details: [PRect] = []
            for (y, line) in rows.enumerated() {
                let row = Array(line)
                var x = 0
                while x < row.count {
                    let ch = row[x]
                    guard let colour = colours[ch] else { x += 1; continue }
                    var e = x
                    while e + 1 < row.count, row[e + 1] == ch { e += 1 }
                    let (rx, ry, rw) = (x0 + x * s, y0 + y * s, (e - x + 1) * s)
                    if lit.contains(ch) {
                        if let under { rects.append(PRect(rx, ry, rw, s, under)) }
                        details.append(PRect(rx, ry, rw, s, glow(colour)))
                    } else if edge { rects.append(PRect(rx, ry, rw, s, colour)) } else { details.append(PRect(rx, ry, rw, s, colour)) }
                    x = e + 1
                }
            }
            return AccessoryPart(at: at, rects: rects, details: details)
        }
        switch acc {
        case "partyhat":
            // A striped cone in your colour, lit from the left, a pompom on its tip, a beaded brim.
            return [pix("top", 7, -16, [
                "......yy......",
                ".....yyyY.....",
                ".....yYYY.....",
                "......mM......",
                "......lM......",
                ".....wwWW.....",
                ".....wwWW.....",
                "....lmmMMM....",
                "....lmmMMM....",
                "...wwwwWWWW...",
                "...wwwwWWWW...",
                "..lmmmmMMMMM..",
                "..lmmmmMMMMM..",
                ".wwwwwwWWWWWW.",
                ".wwwwwwWWWWWW.",
                "yYyYyYyYyYyYyY",
            ], ["m": col.main, "M": col.dark, "l": lite(col.main), "w": "#ffffff", "W": "#d3d8e6", "y": "#ffe066", "Y": "#e0a93a"], s: 1)]
        case "flower":
            return [pix("top", 17, -5, [
                "..pp.pp..",
                ".pppPppp.",
                ".ppyyypp.",
                "..PyYyP..",
                ".ppyyypp.",
                "gpppPppp.",
                "ggpp.pp..",
                ".gG......",
            ], ["p": "#ff8fb1", "P": "#e0608c", "y": "#ffe066", "Y": "#f0b54d", "g": "#6cc06a", "G": "#3f8f4a"], s: 1)]
        case "glasses":
            // Round frames around the bean eyes, the lenses lightly tinted with a glint.
            let lens = [".ffff.", "fsttTf", "fsttTf", "fttttf", "fTtttf", ".ffff."]
            let f = "#4a3340"
            let c: [Character: String] = ["f": f, "t": "rgba(196,232,255,0.32)", "T": "rgba(150,200,240,0.42)", "s": "rgba(255,255,255,0.85)"]
            return [pix("eyes", 6, 10, lens, c, s: 1, edge: false), pix("eyes", 20, 10, lens, c, s: 1, edge: false),
                    AccessoryPart(at: "eyes", rects: [], details: [PRect(12, 12, 8, 1, f), PRect(2, 12, 4, 1, f), PRect(12, 11, 8, 1, "rgba(255,255,255,0.18)")])]
        case "sunglasses":
            // Wayfarers: one thick bar over two dark lenses, a streak of light across each.
            let lens = ["kkkkkkkkk", "ksshkkkkk", "kkshhkkkk", "kkkkkkkkk", ".kkkkkkk.", "..nnnnn.."]
            let k = "#17161f"
            let c: [Character: String] = ["k": k, "n": "#2c2440", "s": "#b4b3cc", "h": "#5e5c7a"]
            return [pix("eyes", 3, 10, lens, c, s: 1, edge: false), pix("eyes", 17, 10, lens, c, s: 1, edge: false),
                    AccessoryPart(at: "eyes", rects: [], details: [PRect(0, 10, 28, 2, k), PRect(1, 10, 26, 1, "#3a3852")])]
        case "headphones":
            // The band over the head, a padded cup in your colour over the ear.
            return [pix("top", 1, -3, [
                "....hhhhhhhhhhhhhhhhhh....",
                "..bbbbbbbbbbbbbbbbbbbbbb..",
                ".bbb..................bbb.",
                "bbb....................bbb",
                "bb......................bb",
            ], ["b": "#3a3a46", "h": "#6f6f84"], s: 1), pix("back", 0, 5, [
                ".mmmm.",
                "mmllmM",
                "mmlmmM",
                "mmmmmM",
                "mmmmmM",
                "mmmmmM",
                "mmmmMM",
                "mMMMMM",
                ".MMMM.",
            ], ["m": col.main, "M": col.dark, "l": lite(col.main)], s: 1)]
        case "halo":
            // A ring seen from a little above: dimmer round the back, bright in front.
            return [pix("top", 6, -9, [
                "...dddddddddd...",
                ".dd..........dd.",
                "y..............y",
                ".yy..........yy.",
                "...yyyyyyyyyy...",
            ], ["y": "#ffe680", "d": "#e8a93c"], s: 1, lit: "yd"), AccessoryPart(at: "top", rects: [], details: [PRect(9, -5, 3, 1, "#ffffff")])]
        case "bow":
            return [pix("top", 15, -6, [
                "ll........pp",
                "lppp....pppp",
                "pppppprrpppP",
                "pppPPprrpPPP",
                "pppppprrpppP",
                "pppp....pppP",
                "pp........PP",
            ], ["p": "#ff6fa8", "P": "#d94a86", "r": "#b8326a", "l": "#ffb3d2"], s: 1)]
        case "vr":
            // A visor across the eyes, its screen lit cyan running to magenta, a strap round the back.
            return [AccessoryPart(at: "back", rects: [PRect(1, 11, 6, 3, "#3a3d4c")], details: [PRect(1, 11, 6, 1, HL)]), pix("eyes", 4, 8, [
                "hhhhhhhhhhhh",
                "vcccccccqppv",
                "vcccccccqppv",
                "VVVVVVVVVVVV",
            ], ["h": "#565a70", "v": "#2b2d3a", "V": "#1d1f2a", "c": "#36f9ff", "q": "#8f9bff", "p": "#ff3ea5"], lit: "cqp", under: "#2b2d3a"),
                    AccessoryPart(at: "eyes", rects: [], details: [PRect(6, 10, 4, 1, "#ffffff")])]
        default:
            return []
        }
    }

    /// An extra on a character drawn as a whole picture (one drawn by hand, the knight): its head found
    /// in the picture as it stands in this frame (the top row, the middle of the rows under it, where
    /// it narrows into the body), and the extra moved there. As withAccessory in sprites.js.
    static func withAccessory(_ groups: [PGroup], _ acc: String?, _ col: ActorColors) -> [PGroup] {
        let parts = accessoryParts(acc, col)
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
        var out = groups
        for p in parts {
            let (mx, my) = p.at == "top" ? (dx, top + 1) : p.at == "eyes" ? (dx, eyes - 12) : (left - 2, eyes - 12)
            out.append(PGroup(rects: p.rects.map { $0.moved(mx, my) }, details: p.details.map { $0.moved(mx, my) }))
        }
        return out
    }

    static func glassesAt(_ A: Int, _ color: String, _ tint: Bool = false) -> [PRect] {
        func ring(_ x: Int) -> [PRect] {
            [PRect(x - 2, 10 + A, 6, 1, color), PRect(x - 2, 15 + A, 6, 1, color), PRect(x - 2, 10 + A, 1, 6, color), PRect(x + 3, 10 + A, 1, 6, color)]
            + (tint ? [PRect(x - 1, 11 + A, 4, 4, "rgba(191,227,255,0.35)"), PRect(x - 1, 11 + A, 1, 1, P("shine"))] : [PRect(x - 1, 11 + A, 1, 1, HL2)])
        }
        return ring(8) + ring(22) + [PRect(12, 12 + A, 8, 1, color), PRect(2, 12 + A, 4, 1, color)]
    }

    // Full-size character: the body box sits bottom-left of a 64x56 canvas with room for props.
    static let OX = 15, OY = 18
    /// skins / drawn / torsoCache are shared by the island (main thread) and the room (its own queue):
    /// building a character and changing the looks both hold this.
    public static let lock = NSRecursiveLock()

    public static func buildCharacter(_ skinId: String, _ pose: String, _ frame: Int, _ col: ActorColors, accessory: String? = nil, prop: Bool = true) -> [PGroup] {
        lock.lock(); defer { lock.unlock() }
        var groups: [PGroup] = []
        func g(_ rects: [PRect], _ details: [PRect] = []) { groups.append(PGroup(rects: rects, details: details)) }
        let f = frame % 2
        if pose == "type" && prop {
            g([PRect(37, 42, 20, 4, P("wood")), PRect(39, 46, 2, 8, P("woodDark")), PRect(53, 46, 2, 8, P("woodDark"))],
              [PRect(37, 42, 20, 1, HL), PRect(37, 45, 20, 1, SH), PRect(43, 43, 6, 1, "rgba(60,30,10,0.18)")])
            var keys: [PRect] = []
            for i in 0..<6 { keys.append(PRect(42 + i * 2, 40, 1, 1, (i + f) % 4 != 0 ? "#8a91a3" : P("shine"))) }
            g([PRect(41, 40, 14, 2, "#c9ced8"), PRect(51, 28, 4, 12, "#3a3f4c")], keys + [PRect(52, 30, 2, 8, glow(P("screen"))), PRect(52, 31 + f * 3, 2, 1, P("shine"))])
        }
        if pose == "command" && prop {
            g([PRect(47, 42, 4, 12, "#4a4f5e"), PRect(42, 52, 14, 2, "#4a4f5e")], [PRect(47, 42, 1, 12, HL)])
            let blink = f != 0 ? glow("#3dffb0") : "#0d2a1a"
            g([PRect(42, 26, 16, 14, "#d6cfb8"), PRect(40, 40, 16, 2, "#bdb59c")], [
                PRect(44, 28, 12, 9, "#0d2a1a"), PRect(45, 29, 6, 1, glow("#3dffb0")), PRect(45, 31, 4, 1, glow("#3dffb0")), PRect(45, 33, 8, 1, glow("#3dffb0")),
                PRect(45, 35, 2, 1, glow("#3dffb0")), PRect(48, 35, 1, 1, blink),
                PRect(42, 26, 16, 1, HL), PRect(56, 28, 2, 12, SH), PRect(42, 40, 14, 1, SH),
            ])
        }
        if pose == "paint" && prop {
            g([PRect(46, 24, 2, 30, P("wood")), PRect(56, 24, 2, 30, P("wood"))], [PRect(47, 24, 1, 30, SH)])
            g([PRect(42, 18, 18, 18, P("page"))], [
                PRect(46, 22, 6, 2, col.main), PRect(48, 26, 8, 2, "#5aa7ff"), PRect(44, 30, 4, 2, "#7cc47f"), PRect(50, 30, 2, 1, "#ffd65a"),
            ] + (f != 0 ? [PRect(52, 22, 4, 4, P("spark"))] : [PRect(44, 24, 2, 4, "#e0405a")]) + [PRect(42, 34, 18, 2, SH)])
        }
        groups += buildBody(skinId, pose, frame, col, accessory, OX, OY)
        if pose == "paint" { g([PRect(43, 37, 6, 2, P("wood"))], [PRect(47, 37 - f * 2, 2, 2, col.main)]) }
        if pose == "command" && prop && f != 0 { g([], twinkle(44, 38, P("spark")) + twinkle(48, 36, P("shine"))) }
        return groups
    }

    // Mini characters (room mode): the same art without props.
    public static let MINI = (W: 14, H: 23, anchor: 7, feet: 23)
    static let MINI_OY = MINI.H * RES - BOX.H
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
        var pics: [String: [String?]] = [:]
        var legs: Legs?
        var cache: [String: [PGroup]] = [:]
        var base: [String?] { pics["base"]! }
    }
    struct Legs { let top, bottom: Int; let legTop: Int?; let split: Double }

    /// 小騎士，和我們的遊戲《怪物食光》的米亞（金髮、護目鏡、紅領巾）和邦邦（拿湯勺的大黑獸）：照遊戲的像素圖重畫成這格，
    /// 和 src/shared/sprites.js 的 DRAWN.mia／DRAWN.bunbun 同一串
    public static var drawn: [String: Drawn] = [
        "knight": makeDrawn(["base": knightArt()]),
        "mia": makeDrawn(["base": decodeArt(pal: ["#b1932d", "#f6cc3f", "#5a3418", "#d4fafa", "#4fc8d0", "#7a4a24", "#e0a92a", "#fde3c6", "#1d4a2a", "#ffffff", "#2fa84a", "#f5a3a3", "#c8504a", "#b6a38f", "#9c2422", "#d8322f", "#b0aeaa", "#f4f2ec", "#3172d8", "#ffd65a", "#2458b0", "#23529c", "#4d2a13", "#6b3a1a"], px: "49.2a29.a2.a31.a24.8a22.2a8b2a18.2a12b2a15.a6c4b6ca13.abc2d2ec4bc2d2ecba10.4fc4ec4fc4ec4f8.4fc4ec4fc4ec4f8.a3b6c4b6c3ba8.a22ba8.a22ba7.a5bg5bg5bg6ba7.a3bghg3bghg3bghg4ba8.a2bg3hgbg3hgbg3hg3ba8.a2b5hg5hg5hg2ba8.a2b3h3i6h3i3h2ba8.a2b3hj2k6hj2k3h2ba7.a3b3h3k6h3k3h3ba6.a3b3h3k6h3k3h3ba6.a3bh2l12h2lh3ba7.a2b8h2m8h2ba8.a2bn16hn2ba8.3a.2n12h2n.3a8.a5.o10po5.a12.2qrs8psr2q16.q2rs8rs2rq16.q2rs8rs2rq16.nhst8stshn16.nh12shn16.2n3s6u3s2n18.v2s6u2sv20.v10sv20.v10sv20.v10sv20.v4s2v4sv21.n2hn2.n2hn22.n2hn2.n2hn22.4j2.4j21.w3xw2.w3xw20.w3xw2.w3xw20.5w2.5w10.")]),
        "bunbun": makeDrawn(["base": decodeArt(pal: ["#26252d", "#706f79", "#9b9aa8", "#3a3944", "#c9ced8", "#f2f2f2", "#f0a640", "#4f4e58", "#e8e8ee"], px: "72.a15.a15.a15.a14.3a13.3a13.3a13.3a13.bca13.acb13.b2ca12.b2ca11.a3ca11.a3ca11.a3ca2.6a3.a3ca11.a3c11a.a3ca10.2a2c2a3d9a3c2a9.abc2ad13ac2ba11.18a13.20a12.e19a11.ae20a10.ae20a8.3ae3a2f8a2f6a6.a.2ae3a2f8a2f6a7.3ae21a8.2ae21a8.2ae21a.a6.2ae5afafafaf9a2.a5.2ae4a10f7a.a6.2ae3af10af6a8.2ae2af12af5a8.2ae21a7.3ae21a3b3.a.e3ge3a8c7a3cb5.e3ge2a10c6a3cb5.5ea12c5a3cb7.4a12c4a.b2cb7.4a12c4a.b2cb8.3a12c3a2.2bcb9.3a10c3a5.2h10.3a8c3a20.2a6c2a20.15a17.6a3.6a17.6a3.6a17.6a3.6a17.6a3.6a17.i.i.i4.i.i.i9.")]),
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
        let key = "\(pose):\(pose == "walk" ? step % 4 : pose == "rest" ? step % 8 : step % 2):\(ox):\(oy)"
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
            if pose == "walk", let w = d.pics["walk"] { if step % 2 != 0 { pic = d.base } else { use(w) }; body = (0, step % 2) }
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
        var out = groups
        poseProps({ r, dt in out.append(PGroup(rects: r.map { $0.moved(ox, oy) }, details: dt.map { $0.moved(ox, oy) })) }, pose, step % 2, col, 0)
        return out
    }

    /// The little knight of Number Dungeon, as his author drew him for this (art/knight.aseprite, layer knight-edit-here):
    /// white helm with rounded corners, off-centre black T. One string per row, 32 cells wide.
    static func knightArt() -> [String?] {
        let rows = [
            "................................",
            "................................",
            "................................",
            "................................",
            "................................",
            ".....abbbbbbbbbbbbbbbbbbbba.....",
            "....abbbbbbbbbbbbbbbbbbbbbba....",
            "....bbbbbbbbbbbbbbbbbbbbbbbb....",
            "....bbbbbbbbbbbbbbbbbbbbbbbb....",
            "....bbbbbbbbbbbbbbbbbbbbbbbb....",
            "....bbbbbbbbbbbbbbbbbbbbbbbb....",
            "....bbbbbbccccccccccccccccbb....",
            "....bbbbbbccccccccccccccccbb....",
            "....bbbbbbccccccccccccccccbb....",
            "....bbbbbbccccccccccccccccbb....",
            "....bbbbbbbbbbbbccccbbbbbbbb....",
            "....bbbbbbbbbbbbccccbbbbbbbb....",
            "....bbbbbbbbbbbbccccbbbbbbbb....",
            "....bbbbbbbbbbbbccccbbbbbbbb....",
            "....bbbbbbbbbbbbccccbbbbbbbb....",
            "....bbbbbbbbbbbbccccbbbbbbbb....",
            "....bbbbbbbbbbbbccccbbbbbbbb....",
            "....bbbbbbbbbbbbccccbbbbbbbb....",
            "....bbbbbbbbbbbbccccbbbbbbbb....",
            ".....bbbbbbbbbbbccccbbbbbbb.....",
            "......bbbbbbbbbbccccbbbbbb......",
            "..........bbbbbbbbbbbb..........",
            "..........bbbbbbbbbbbb..........",
            "..........bbbbbbbbbbbb..........",
            "..........bbbbbbbbbbbb..........",
            "..........bbbbbbbbbbbb..........",
            "..........bbbbbbbbbbbb..........",
            ".......bbbbbbbbbbbbbbb..........",
            ".......bbbbbbbbbbbbbbb..........",
            ".......bbbbbbbbbbbbbbb..........",
            ".......bbbbbbbbbbbbbbbbbb.......",
            ".......bbbbbbbbbbbbbbbbbb.......",
            ".......bbbbbbbbbbbbbbbbbb.......",
            ".......bbbbbb......bbbbbb.......",
            ".......bbbbbb......bbbbbb.......",
            ".......bbbbbb......bbbbbb.......",
            ".......bbbbbb......bbbbbb.......",
            ".......bbbbbb......bbbbbb.......",
            ".......bbbbbb......bbbbbb.......",
        ]
        let colors: [Character: String] = ["a": "#ffffff", "b": "#fffeff", "c": "#000000"]
        var px = [String?](repeating: nil, count: ART.W * ART.H)
        for (y, row) in rows.enumerated() where y < ART.H { for (x, ch) in row.enumerated() where x < legacyWidth {
            if let c = colors[ch] { px[y * ART.W + (ART.W - legacyWidth) / 2 + x] = c }
        } }
        return px
    }

    // ---- Home-made characters ------------------------------------------------------
    public static let PARTS: [String: [(String, String)]] = [
        "head": [("face", "人臉"), ("cat", "貓貓"), ("robot", "機器人"), ("droid", "暴走機器人"), ("ninja", "忍者頭巾"), ("astronaut", "太空頭盔"), ("helmet", "白盔")],
        "hat": [("none", "光頭"), ("hair", "短髮"), ("messy", "亂髮"), ("chef", "廚師帽")],
        "body": [("shirt", "襯衫"), ("labcoat", "實驗袍"), ("fur", "毛茸茸"), ("metal", "金屬"), ("mech", "機甲"), ("gi", "忍者服"), ("apron", "圍裙"), ("suit", "太空衣"), ("plain", "素面")],
        "extra": [("none", "無"), ("tail", "貓尾巴"), ("cape", "披風"), ("backpack", "背包"), ("specs", "眼鏡")],
    ]
    static func hasPart(_ kind: String, _ key: String?) -> Bool { PARTS[kind]?.contains { $0.0 == key } ?? false }

    public static func skinFor(head: String?, hat: String?, body: String?, extra: String?, colors C: [String: String]) -> Skin {
        let head = hasPart("head", head) ? head! : "face"
        let body = hasPart("body", body) ? body! : "shirt"
        let extra = hasPart("extra", extra) ? extra! : "none"
        let skin = C["skin"] ?? P("skin")
        let cloth = C["body"] ?? "#f4f4f6"
        let furry = head == "cat"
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
