import Foundation

// iso.js OBJECTS, first part (desk ... waterfall), and paintPlant. Ported line for line.

/// One plant you place, h tall.
func paintPlant(_ P: Pix, _ kind: String, _ h: Double, _ snowy: Bool = false) {
    func crown(_ h0: Double, _ parts: [(Double, Double, Double, Double, String)]) {
        for (x, y, zf, r, c) in parts { P.disc(x, y, h0 * zf, r, c) }
    }
    if kind == "jungle" {
        // Jungle undergrowth: big glossy leaves.
        for i in 0..<9 {
            P.disc(4 + D((i * 5) % 9), 4 + D((i * 3) % 9), (6 + D(i % 4) * 6) * (h / 30), 5 - D(i % 3), i % 2 != 0 ? "#2f7a3a" : "#4f9a4a")
        }
        return
    }
    if kind == "rock" {
        // A mossy boulder.
        crown(h, [(8, 8, 0.2, 7, "#6e7280"), (6, 9, 0.45, 6, "#858a98"), (10, 7, 0.5, 5, "#7a7e8c"), (7, 8, 0.75, 4, "#9aa0ae")])
        P.disc(9, 7, h * 0.9, 2.5, "#6f9a52")
        return
    }
    if kind == "bamboo" {
        // A clump of stalks with joints, leaves at the tips.
        for (x, y, hk) in [(4.0, 6.0, 1.0), (9, 4, 0.85), (7, 10, 0.92), (12, 9, 0.75)] {
            let top = h * hk
            var zz = 0.0
            while zz < top { P.box(x, y, zz, 2, 2, 6, jsMod(zz, 14) != 0 ? "#7fae4a" : "#6a9a3c", false); zz += 7 }
            zz = 7
            while zz < top { P.box(x - 0.5, y - 0.5, zz - 1, 3, 3, 1, "#a6c86a", false); zz += 7 }
            for k in 0..<5 {
                let a = D(k) * 1.3 + x
                P.disc(x + 1 + JSMath.cos(a) * 3, y + 1 + JSMath.sin(a) * 2, top - 6 + D(k) * 2.5, 2.2, k % 2 != 0 ? "#4f8a3a" : "#6aa64a")
            }
        }
        return
    }
    if kind == "birch" {
        // A white trunk with dark marks, a light airy crown.
        var zz = 0.0
        while zz < h * 0.62 { P.box(7, 7, zz, 2, 2, 3, jsMod(zz / 3, 4) == 1 ? "#3a3a40" : "#ecebe4", false); zz += 3 }
        crown(h, [(8, 8, 0.55, 7, "#8aa64a"), (5, 9, 0.66, 5, "#a6bf5a"), (11, 7, 0.7, 5, "#a6bf5a"), (8, 8, 0.82, 5, "#c8d86a"), (8, 8, 0.94, 3, "#e0e08a")])
        return
    }
    if kind == "maple" || kind == "sakura" {
        let C = kind == "maple"
            ? ["#a8402a", "#c85a2a", "#e07a30", "#f0a648"]
            : ["#d88aa8", "#e8a2bc", "#f4bcd0", "#fcdce6"]
        P.box(6.5, 6.5, 0, 3, 3, h * 0.4, kind == "sakura" ? "#5a3a3a" : "#6e4428", false)
        crown(h, [(8, 8, 0.5, 11, C[0]), (4, 9, 0.62, 8, C[1]), (12, 6, 0.66, 8, C[1]), (8, 8, 0.78, 8, C[2]), (7, 9, 0.9, 5, C[3])])
        return
    }
    // A pine: tiers of needles narrowing to a point, snow on each tier on snowy ground.
    P.box(7, 7, 0, 2, 2, h * 0.22, "#5a3a24", false)
    let z0 = h * 0.18
    var zz = z0
    while zz < h {
        let t = (zz - z0) / (h - z0)
        let r = 9 * (1 - t) + (jsMod(zz - z0, 12) < 4 ? 1.6 : 0)
        let cap = snowy && jsMod(zz - z0, 12) >= 2 && jsMod(zz - z0, 12) < 4
        P.disc(8, 8, zz, r, cap ? "#e8eef8" : jsMod(zz - z0, 12) < 4 ? "#2f5a3a" : "#3d6e47")
        P.disc(6.5, 8.5, zz, max(0, r - 3), cap ? "#ffffff" : "#4a7d52")
        zz += 1
    }
}

let objectsA: [(String, IsoObjDef)] = [
    ("desk", IsoObjDef(w: 2, d: 1, h: 40, anim: true, station: "code", stations: front(2, 1), reads: ["active", "frame"]) { P, s in
        P.box(0, 2, 0, 32, 12, 12, WOOD)
        P.box(2, 4, 0, 2, 2, 10, WOOD_D)
        P.left(4, 1, 10, 8, dk(WOOD, 0.35), 14)
        P.left(6, 6, 6, 1, "#d6b36a", 14)
        P.left(20, 1, 10, 8, dk(WOOD, 0.35), 14)
        P.left(22, 6, 6, 1, "#d6b36a", 14)
        // Monitor, keyboard, mug.
        P.box(14, 4, 12, 4, 3, 4, METAL)
        P.box(8, 3, 16, 16, 3, 12, "#2a2f3a")
        P.left(9, 17, 14, 10, s.active ? "#16324a" : "#1b2030", 6)
        if s.active {
            let cols = ["#7cc47f", SCREEN, "#ffd65a", "#c27bff", SCREEN]
            for i in 0..<5 { P.left(10 + D((i % 3) * 2), 25 - D(i * 2), 4 + D((i * 5 + s.frame) % 7), 1, cols[i], 6) }
            P.glow(16, 6, 22, 14, "rgba(122,209,255,0.35)")
        }
        P.box(8, 9, 12, 14, 4, 1, "#c9ced8", false)
        for i in 0..<6 { P.top(9 + D(i * 2), 10, 1, 1, "#8a91a3", 13) }
        P.box(26, 6, 12, 3, 3, 4, "#f4f4f6")
        P.top(26, 6, 3, 3, "#7a4a2a", 16)
    }),
    ("server", IsoObjDef(w: 1, d: 1, h: 46, anim: true, station: "terminal", stations: front(1, 1), reads: ["active", "frame"]) { P, s in
        P.box(1, 2, 0, 14, 12, 40, "#2b2f3a")
        for i in 0..<6 {
            let z = 4 + D(i * 6)
            P.left(2, z, 12, 4, "#3d4352", 14)
            P.left(3, z + 1, 5, 1, "#22262f", 14)
            let on = s.active ? (s.frame + i * 2) % 5 != 0 : i % 3 == 0
            P.left(10, z + 2, 1, 1, on ? (i % 2 != 0 ? "#ffb347" : "#7cff8c") : "#2b2f3a", 14)
            P.left(12, z + 2, 1, 1, on && (s.frame + i) % 2 != 0 ? "#7cff8c" : "#2b2f3a", 14)
        }
        if s.active { P.glow(8, 14, 20, 10, "rgba(124,255,140,0.25)") }
    }),
    ("bookshelf", IsoObjDef(w: 2, d: 1, h: 52, station: "read", stations: front(2, 1), reads: []) { P, _ in
        P.box(0, 4, 0, 32, 10, 46, WOOD_D)
        P.left(2, 2, 28, 42, "#3e2717", 14)
        let colors = ["#c2453f", "#5aa7ff", "#7cc47f", "#ffd65a", "#c27bff", "#f0a35e", "#5e8fd9", "#e07a9a"]
        for shelf in 0..<4 {
            let z = 3 + D(shelf * 11)
            P.left(2, z - 1, 28, 1, WOOD, 14)
            var u = 3
            var n = shelf * 3
            while u < 28 {
                n += 1
                let bw = 2 + (n % 2)
                let bh = 6 + ((n * 5 + shelf) % 4)
                if (n * 7) % 11 != 3 { P.left(D(u), z, D(bw), D(bh), colors[(n * 3 + shelf) % colors.count], 14) }
                u += bw + (n % 4 == 0 ? 2 : 0)
            }
        }
    }),
    ("globe", IsoObjDef(w: 1, d: 1, h: 30, anim: true, station: "web", stations: front(1, 1), reads: ["active"]) { P, s in
        P.box(3, 4, 0, 10, 8, 12, WOOD)
        P.box(7, 7, 12, 2, 2, 4, "#c9a24a")
        P.disc(8, 8, 23, 6.5, "#3f7fc4")
        P.disc(6, 8, 25, 3, "#5fa55a")
        P.disc(11, 9, 21, 2, "#5fa55a")
        P.dot(4, 8, 27, "rgba(255,255,255,0.6)", 2, 1)
        if s.active { P.glow(8, 8, 23, 10, "rgba(90,167,255,0.3)") }
    }),
    ("table", IsoObjDef(w: 2, d: 2, h: 20, station: "meeting", stations: [IsoStation(-1, 0), IsoStation(-1, 1), IsoStation(2, 0), IsoStation(2, 1), IsoStation(0, 2), IsoStation(1, 2)], reads: []) { P, _ in
        for (x, y) in [(3.0, 3.0), (27, 3), (3, 27), (27, 27)] { P.box(x, y, 0, 2, 2, 12, WOOD_D) }
        P.box(1, 1, 12, 30, 30, 3, WOOD)
        P.top(10, 12, 6, 4, "#fbf6e6", 15)
        P.top(18, 16, 5, 6, "#fbf6e6", 15)
        P.box(22, 8, 15, 3, 3, 3, "#f4f4f6")
    }),
    ("bell", IsoObjDef(w: 2, d: 1, h: 26, anim: true, station: "wait", stations: front(2, 1), reads: ["active", "frame"]) { P, s in
        P.box(0, 3, 0, 32, 11, 16, "#c9a27a")
        P.left(2, 2, 28, 11, "#b08a64", 14)
        P.box(0, 2, 16, 32, 13, 2, WOOD_D)
        P.box(13, 7, 18, 6, 5, 1, "#8a6a20")
        P.disc(16, 9, 21 + (s.active && s.frame % 2 != 0 ? 1 : 0), 3, "#e8b13a")
        P.dot(15, 9, 23, "#fff3c4")
    }),
    ("sofa", IsoObjDef(w: 2, d: 1, h: 24, station: "rest", stations: front(2, 1), sit: [0, -8, 6], reads: []) { P, _ in
        let c = "#5a6fa8"
        P.box(0, 2, 0, 32, 12, 8, dk(c, 0.15))
        P.box(0, 2, 8, 32, 5, 14, c)
        P.box(0, 2, 0, 4, 12, 16, c)
        P.box(28, 2, 0, 4, 12, 16, c)
        P.box(4, 7, 8, 12, 7, 3, lt(c, 0.08))
        P.box(16, 7, 8, 12, 7, 3, lt(c, 0.08))
        P.box(6, 4, 11, 6, 3, 6, "#e8b13a")
    }),
    ("bed", IsoObjDef(w: 3, d: 2, h: 26, station: "rest", stations: front(3, 2), sit: [0, -12, 10], reads: []) { P, _ in
        P.box(0, 0, 0, 48, 30, 10, WOOD_D)
        P.box(0, 0, 0, 4, 30, 22, WOOD)
        P.box(2, 1, 10, 45, 28, 4, "#e9e4dc")
        P.box(14, 1, 12, 33, 28, 4, "#3d3a5c")
        P.left(14, 13, 33, 3, "#4b4870", 29)
        P.box(4, 4, 14, 9, 10, 3, "#f4f4f6")
        P.box(4, 16, 14, 9, 10, 3, "#f4f4f6")
    }),
    ("coffee", IsoObjDef(w: 1, d: 1, h: 34, anim: true, station: "coffee", stations: front(1, 1), reads: ["active", "frame"]) { P, s in
        P.box(0, 2, 0, 16, 12, 14, WOOD)
        P.left(2, 2, 12, 9, dk(WOOD, 0.3), 14)
        P.box(3, 3, 14, 10, 8, 14, "#2f3340")
        P.left(5, 17, 6, 4, "#16191f", 11)
        P.box(6, 8, 15, 3, 3, 3, "#f4f4f6")
        P.left(4, 24, 2, 2, s.active ? "#ff6b5a" : "#5a2a2a", 11)
        if s.active && s.frame % 2 != 0 { P.dot(7, 9, 21, "#e6e9f0", 1, 3) }
    }),
    ("vending", IsoObjDef(w: 1, d: 1, h: 48, anim: true, station: "coffee", stations: front(1, 1), reads: ["active"]) { P, s in
        P.box(0, 2, 0, 16, 12, 42, "#b8323e")
        P.left(2, 12, 9, 26, "#1d2a3a", 14)
        for r in 0..<4 { for i in 0..<3 { P.left(3 + D(i * 3), 14 + D(r * 6), 2, 3, ["#ffd65a", "#7cc47f", "#5aa7ff", "#ff8fb1"][(r + i) % 4], 14) } }
        P.left(12, 26, 3, 6, "#2a2f3a", 14)
        P.left(2, 4, 9, 4, "#16191f", 14)
        P.glow(6, 14, 26, 14, "rgba(122,209,255,0.3)")
        if s.active { P.left(12, 34, 3, 2, "#7cff8c", 14) }
    }),
    ("plant", IsoObjDef(w: 1, d: 1, h: 34, reads: []) { P, _ in
        P.box(4, 4, 0, 8, 8, 9, "#c0704a")
        P.top(5, 5, 6, 6, "#5a3a24", 9)
        P.disc(8, 8, 18, 5, "#3f8a4a")
        P.disc(5, 9, 22, 4, "#4f9e57")
        P.disc(11, 7, 23, 4, "#4f9e57")
        P.disc(8, 8, 27, 4, "#62b36a")
        P.dot(6, 8, 26, "#86d08c", 2, 1)
    }),
    ("lamp", IsoObjDef(w: 1, d: 1, h: 46, reads: []) { P, _ in
        P.box(5, 5, 0, 6, 6, 2, "#3a3f4c")
        P.box(7, 7, 2, 2, 2, 30, "#3a3f4c")
        P.box(3, 3, 30, 10, 10, 9, "#f1d9a8")
        P.top(4, 4, 8, 8, "#fff3d0", 39)
        P.glow(8, 8, 32, 26, "rgba(255,200,120,0.45)")
        P.glow(8, 8, 0, 26, "rgba(255,200,120,0.22)", true)
    }),
    ("rug", IsoObjDef(w: 2, d: 2, h: 1, flat: true, reads: []) { P, _ in
        P.top(1, 1, 30, 30, "#a9483f", 0.5)
        P.top(3, 3, 26, 26, "#c25b4f", 0.5)
        P.top(7, 7, 18, 18, "#e8b13a", 0.5)
        P.top(9, 9, 14, 14, "#c25b4f", 0.5)
    }),
    ("easel", IsoObjDef(w: 1, d: 1, h: 40, anim: true, station: "art", stations: front(1, 1), reads: ["active", "frame"]) { P, s in
        P.box(3, 6, 0, 2, 2, 30, WOOD)
        P.box(11, 6, 0, 2, 2, 30, WOOD)
        P.box(7, 2, 0, 2, 2, 28, WOOD_D)
        P.box(1, 5, 12, 14, 2, 18, "#fbf6e6")
        P.left(3, 22, 6, 3, "#5aa7ff", 7)
        P.left(8, 16, 5, 4, "#e07a9a", 7)
        P.left(4, 15, 3, 3, s.active && s.frame % 2 != 0 ? "#ffd65a" : "#7cc47f", 7)
    }),
    ("arcade", IsoObjDef(w: 1, d: 1, h: 44, anim: true, station: "game", stations: front(1, 1), reads: ["active", "frame"]) { P, s in
        P.box(1, 2, 0, 14, 12, 38, "#5b3fa3")
        P.box(1, 8, 14, 14, 6, 4, "#3a2a70")
        P.left(3, 22, 10, 10, "#141826", 14)
        P.left(4, 23, 8, 8, s.active ? ["#ff3ea5", "#36f9ff"][s.frame % 2] : "#1d2240", 14)
        P.top(4, 10, 2, 2, "#e0405a", 18)
        P.top(9, 10, 2, 2, "#5aa7ff", 18)
        P.left(2, 34, 12, 3, "#ffd65a", 14)
        if s.active { P.glow(8, 14, 27, 12, "rgba(255,62,165,0.35)") }
    }),
    ("tv", IsoObjDef(w: 2, d: 1, h: 34, anim: true, station: "game", stations: front(2, 1), reads: ["active", "frame"]) { P, s in
        P.box(2, 4, 0, 28, 10, 10, WOOD_D)
        P.left(4, 2, 10, 6, dk(WOOD_D, 0.3), 14)
        P.left(18, 2, 10, 6, dk(WOOD_D, 0.3), 14)
        P.box(4, 6, 10, 24, 2, 18, "#1c1f28")
        P.left(5, 11, 22, 16, s.active ? ["#3f7fc4", "#7cc47f"][Int(jsMod(jsFloor(D(s.frame) / 2), 2))] : "#141826", 8)
        if s.active { P.glow(16, 8, 19, 16, "rgba(90,167,255,0.35)") }
    }),
    ("piano", IsoObjDef(w: 2, d: 1, h: 34, station: "music", stations: front(2, 1), reads: []) { P, _ in
        P.box(0, 2, 0, 32, 10, 28, "#2a2530")
        P.box(0, 8, 12, 32, 6, 3, "#2a2530")
        P.top(1, 9, 30, 4, "#f4f4f6", 15)
        for i in 0..<10 where i % 7 != 2 && i % 7 != 6 { P.top(3 + D(i * 3), 9, 1, 2, "#1c1a20", 15.2) }
        P.left(8, 18, 16, 6, "#fbf6e6", 8)
    }),
    ("aquarium", IsoObjDef(w: 2, d: 1, h: 38, anim: true, reads: ["frame"]) { P, s in
        P.box(0, 3, 0, 32, 10, 14, WOOD_D)
        P.box(1, 4, 14, 30, 8, 18, "#5ec4e8")
        P.top(1, 4, 30, 8, "#8fd8ef", 32)
        P.left(4, 15, 24, 2, "#e8d9a0", 12)
        P.left(6, 17, 2, 6, "#3f8a4a", 12)
        P.left(24, 17, 2, 8, "#3f8a4a", 12)
        let fx = D((s.frame * 2) % 20)
        P.left(6 + fx, 24, 3, 2, "#f0a35e", 12)
        P.left(20 - fx / 2, 20, 3, 2, "#ffd65a", 12)
        P.glow(16, 8, 24, 16, "rgba(94,196,232,0.35)")
    }),
    ("trophy", IsoObjDef(w: 1, d: 1, h: 40, reads: []) { P, _ in
        P.box(1, 3, 0, 14, 11, 34, WOOD)
        P.left(3, 4, 10, 28, "#3e2717", 14)
        P.left(5, 6, 6, 4, "#e8b13a", 14)
        P.left(6, 10, 4, 4, "#e8b13a", 14)
        P.left(4, 18, 3, 6, "#c9ced8", 14)
        P.left(9, 18, 3, 6, "#c27b4a", 14)
        P.left(5, 26, 6, 4, "#e8b13a", 14)
    }),
    ("fireplace", IsoObjDef(w: 2, d: 1, h: 40, anim: true, reads: ["frame"]) { P, s in
        P.box(0, 2, 0, 32, 12, 32, "#8a4a3a")
        P.box(-1, 1, 32, 34, 14, 3, "#5c3328")
        P.left(8, 2, 16, 16, "#1c1414", 14)
        let f = D(s.frame % 3)
        P.left(10, 2, 12, 6 + f, "#e0602a", 14)
        P.left(12, 3, 8, 8 - f, "#ffb347", 14)
        P.left(14, 4, 4, 4 + f, "#fff0a0", 14)
        var v = 22.0
        while v < 31 { P.left(0, v, 32, 1, "#6e3a2c", 14); v += 4 }
        P.glow(16, 14, 8, 22, "rgba(255,140,60,0.45)")
    }),
    ("catbed", IsoObjDef(w: 1, d: 1, h: 14, anim: true, reads: ["frame"]) { P, s in
        P.box(2, 3, 0, 12, 11, 5, "#c25b4f")
        P.top(4, 5, 8, 7, "#e8c9a0", 5)
        P.disc(8, 8, 8, 3.5, "#f0a35e")
        P.disc(10, 9, 10, 2, "#f0a35e")
        if s.frame % 4 == 0 { P.dot(12, 6, 14, "#ffffff", 1, 1) }
    }),
    ("boxes", IsoObjDef(w: 1, d: 1, h: 24, reads: []) { P, _ in
        P.box(1, 3, 0, 12, 10, 10, "#b98a56")
        P.top(6, 3, 2, 10, "#d6b07a", 10)
        P.box(3, 4, 10, 9, 8, 8, "#c99a62")
        P.top(7, 4, 1, 8, "#e0c08c", 18)
    }),
    ("workstation", IsoObjDef(w: 2, d: 1, h: 46, anim: true, station: "code", stations: front(2, 1), reads: ["active", "frame"]) { P, s in
        P.box(0, 3, 0, 32, 11, 12, "#2b2f3a")
        P.left(2, 2, 28, 7, "#22262f", 14)
        P.left(4, 9, 24, 1, "*#36f9ff", 14)
        func scr(_ x: Double, _ z: Double, _ w: Double, _ h: Double, _ on: Bool) {
            P.box(x, 3, z, w, 2, h, "#1c1f28")
            P.left(x + 1, z + 1, w - 2, h - 2, on ? "#0f2a3a" : "#141826", 5)
        }
        scr(2, 22, 13, 10, s.active)
        scr(17, 22, 13, 10, s.active)
        scr(9, 33, 14, 9, s.active)
        if s.active {
            for i in 0..<4 {
                P.left(4, 24 + D(i * 2), 3 + D((i * 3 + s.frame) % 7), 1, "*#36f9ff", 5)
                P.left(19, 24 + D(i * 2), 2 + D((i * 5 + s.frame) % 8), 1, i % 2 != 0 ? "*#7cff8c" : "*#ff3ea5", 5)
            }
            P.left(11, 35 + D(s.frame % 4), 10, 1, "*#c27bff", 5)
            P.glow(16, 6, 30, 22, "rgba(54,249,255,0.35)")
        }
        P.box(8, 9, 12, 16, 4, 1, "#3a3f50", false)
        for i in 0..<7 { P.top(9 + D(i * 2), 10, 1, 1, i % 3 != 0 ? "#5a6075" : "*#ff3ea5", 13) }
    }),
    ("holo", IsoObjDef(w: 1, d: 1, h: 40, anim: true, station: "web", stations: front(1, 1), reads: ["frame"]) { P, s in
        P.box(3, 3, 0, 10, 10, 4, "#2b2f3a")
        P.top(5, 5, 6, 6, "*#36f9ff", 4)
        let r = 5 + D(s.frame % 2)
        P.disc(8, 8, 22, r, "rgba(54,249,255,0.35)")
        P.disc(8, 8, 22, r - 2, "rgba(120,255,255,0.45)")
        P.dot(8, 8, 26, "#e0ffff", 2, 1)
        P.dot(6, 8, 20 + D(s.frame % 3), "#e0ffff", 1, 1)
        P.glow(8, 8, 18, 18, "rgba(54,249,255,0.4)")
    }),
    ("bin", IsoObjDef(w: 1, d: 1, h: 20, reads: []) { P, _ in
        P.box(3, 4, 0, 10, 9, 14, "#5a6273")
        P.box(2, 3, 14, 12, 11, 2, "#6c7588")
        var u = 5.0
        while u < 12 { P.left(u, 2, 1, 10, "#4a5161", 13); u += 3 }
        P.box(9, 6, 16, 4, 3, 3, "#e8e4d8")
    }),
    ("streetlamp", IsoObjDef(w: 1, d: 1, h: 76, reads: ["hour"]) { P, s in
        P.box(5, 5, 0, 6, 6, 3, "#2e3240")
        P.box(7, 7, 3, 2, 2, 57, "#3a3f50")
        P.box(4, 4, 62, 8, 8, 3, "#2e3240")
        P.box(5, 5, 58, 6, 6, 4, "#fff0c0", false)
        let on = s.hour >= 17 || s.hour < 7
        P.top(5, 5, 6, 6, on ? "*#fff4cc" : "#c9c1a0", 58)
        P.glow(8, 8, 56, on ? 34 : 16, on ? "rgba(255,220,150,0.5)" : "rgba(255,220,150,0.15)")
        if on { P.glow(8, 8, 0, 34, "rgba(255,210,140,0.32)", true) }
    }),
    ("telescope", IsoObjDef(w: 1, d: 1, h: 34, anim: true, station: "web", stations: [IsoStation(0, 1)], reads: ["active", "frame"]) { P, s in
        for (x, y) in [(5.0, 5.0), (11, 6), (8, 11)] { P.box(x, y, 0, 1, 1, 16, "#5a4a3a", false) }
        P.box(6, 6, 16, 4, 4, 3, "#3a3f50")
        for i in 0..<7 { P.box(4 + D(i), 9 - D(i) * 0.6, 18 + D(i) * 1.6, 3, 3, 3, i == 6 ? "#c9a24a" : "#3f6fb0", false) }
        if s.active && s.frame % 3 == 0 { P.dot(14, 3, 32, "*#ffffff", 1, 1) }
    }),
    ("tree", IsoObjDef(w: 1, d: 1, h: 84, plant: true, reads: ["weather"]) { P, s in
        P.box(6, 6, 0, 4, 4, 30, TLR("#6e4428", "#6e4428", "#55331d"), false)
        for (x, y, z, r, c) in [(8.0, 8.0, 40.0, 11.0, "#3f7a3a"), (4, 9, 50, 8, "#4f8f45"), (12, 6, 54, 8, "#4f8f45"), (8, 8, 62, 8, "#62a656"), (7, 9, 70, 5, "#7cbf6a")] { P.disc(x, y, z, r, c) }
        P.dot(3, 9, 54, "#9fd88a", 2, 1)
        P.dot(10, 7, 66, "#9fd88a", 2, 1)
        if s.weather == "snow" {
            for (x, y, z, r) in [(8.0, 8.0, 46.0, 7.0), (4, 9, 55, 5), (12, 6, 59, 5), (8, 8, 67, 5), (7, 9, 73, 3)] { P.disc(x, y, z, r, "#eef3fa") }
        }
    }),
    ("bush", IsoObjDef(w: 1, d: 1, h: 22, plant: true, reads: ["weather"]) { P, s in
        for (x, y, z, r, c) in [(8.0, 8.0, 7.0, 7.0, "#3f7a3a"), (5, 9, 10, 5, "#4f8f45"), (11, 7, 11, 5, "#4f8f45"), (8, 8, 14, 4, "#62a656")] { P.disc(x, y, z, r, c) }
        if s.weather == "snow" {
            for (x, y, z, r) in [(8.0, 8.0, 17.0, 3.5), (5, 9, 13, 3), (11, 7, 14, 3)] { P.disc(x, y, z, r, "#eef3fa") }
        }
        P.dot(6, 9, 15, "#ff8fb1", 1, 1)
        P.dot(11, 7, 16, "#ffd65a", 1, 1)
    }),
    // Trees and greenery to plant anywhere, the same ones as the scenery behind.
    ("pine", IsoObjDef(w: 1, d: 1, h: 92, plant: true, reads: ["weather"]) { P, s in paintPlant(P, "pine", 88, s.weather == "snow") }),
    ("birch", IsoObjDef(w: 1, d: 1, h: 80, plant: true, reads: []) { P, _ in paintPlant(P, "birch", 76) }),
    ("maple", IsoObjDef(w: 1, d: 1, h: 78, plant: true, reads: []) { P, _ in paintPlant(P, "maple", 74) }),
    ("sakura", IsoObjDef(w: 1, d: 1, h: 78, plant: true, reads: []) { P, _ in paintPlant(P, "sakura", 74) }),
    ("bamboo", IsoObjDef(w: 1, d: 1, h: 88, plant: true, reads: []) { P, _ in paintPlant(P, "bamboo", 84) }),
    ("jungle", IsoObjDef(w: 1, d: 1, h: 30, plant: true, reads: []) { P, _ in paintPlant(P, "jungle", 30) }),
    ("rock", IsoObjDef(w: 1, d: 1, h: 20, plant: true, reads: []) { P, _ in paintPlant(P, "rock", 20) }),
    ("lilypad", IsoObjDef(w: 1, d: 1, h: 4, flat: true, onWater: true, reads: []) { P, _ in
        P.top(3, 4, 9, 8, "#5aa85a", 0.5)
        P.top(7, 4, 2, 4, "#4f8f45", 0.6)
        P.dot(10, 10, 2, "#ff8fb1", 2, 1)
    }),
    ("boat", IsoObjDef(w: 2, d: 1, h: 14, onWater: true, reads: []) { P, _ in
        P.box(2, 3, -2, 28, 10, 7, TLR("#8a4a2e", "#c25b3a", "#9a432a"), false)
        P.box(4, 4, 4, 24, 8, 1, "#6e3a24", false)
        P.box(15, 7, 5, 1, 1, 16, "#5a4a3a", false)
        P.left(16, 12, 7, 8, "#f4efe4", 7.5)
    }),
    ("cauldron", IsoObjDef(w: 1, d: 1, h: 26, anim: true, station: "art", stations: front(1, 1), reads: ["frame"]) { P, s in
        P.disc(8, 8, 8, 6.5, "#2a2833")
        P.box(3, 3, 0, 10, 10, 3, "#3a3844", false)
        P.top(3, 4, 10, 8, "#7cff8c", 13)
        let b = D(s.frame % 3)
        P.dot(6 + b, 7, 15 + b, "#c8ffd0", 1, 1)
        P.dot(10 - b, 9, 17 - b, "#9dff8a", 1, 1)
        P.glow(8, 8, 14, 14, "rgba(124,255,140,0.35)")
    }),
    ("planter", IsoObjDef(w: 2, d: 1, h: 26, reads: []) { P, _ in
        P.box(1, 3, 0, 30, 10, 9, TLR("#5a3a24", "#8a5a36", "#6e4428"), false)
        P.top(2, 4, 28, 8, "#4a3020", 9)
        for i in 0..<6 {
            P.disc(4 + D(i * 5), 8, 13 + D((i % 2) * 2), 3.5, i % 2 != 0 ? "#4f8f45" : "#62a656")
            P.dot(4 + D(i * 5), 8, 17 + D((i % 2) * 2), ["#ff8fb1", "#c27bff", "#ffd65a"][i % 3], 1, 1)
        }
    }),
    ("crate", IsoObjDef(w: 1, d: 1, h: 20, reads: []) { P, _ in
        P.box(2, 3, 0, 12, 11, 11, TLR("#c99a62", "#b98a56", "#9a7046"), false)
        P.left(2, 5, 12, 1, "#8a6038", 14)
        P.left(7, 0, 1, 11, "#8a6038", 14)
        P.box(4, 5, 11, 8, 7, 6, TLR("#d6b07a", "#c99a62", "#a97c4e"), false)
    }),
    ("barrel", IsoObjDef(w: 1, d: 1, h: 20, reads: []) { P, _ in
        P.disc(8, 8, 2, 5.5, "#6e4428")
        P.box(3, 3, 0, 10, 10, 15, TLR("#9a6640", "#8a5a36", "#6e4428"), false)
        P.left(3, 3, 10, 1, "#4a4f5e", 13)
        P.left(3, 11, 10, 1, "#4a4f5e", 13)
        P.top(4, 4, 8, 8, "#a87048", 15)
    }),
    ("chair", IsoObjDef(w: 1, d: 1, h: 22, reads: []) { P, _ in
        for (x, y) in [(4.0, 5.0), (11, 5), (4, 11), (11, 11)] { P.box(x, y, 0, 1, 1, 8, WOOD_D, false) }
        P.box(3, 4, 8, 10, 9, 2, WOOD)
        P.box(3, 3, 10, 10, 2, 10, WOOD)
    }),
    ("stool", IsoObjDef(w: 1, d: 1, h: 16, reads: []) { P, _ in
        P.box(7, 7, 0, 2, 2, 10, "#5a6075", false)
        P.box(5, 9, 3, 6, 1, 1, "#5a6075", false)
        P.disc(8, 8, 11, 4.5, "#c25b4f")
        P.top(5, 6, 6, 4, "#d6705f", 12)
    }),
    ("signboard", IsoObjDef(w: 1, d: 1, h: 24, reads: []) { P, _ in
        P.box(3, 7, 0, 10, 2, 20, TLR("#3a2a24", "#2a2b33", "#1c1d22"), false)
        P.left(4, 3, 8, 14, "#1f2a24", 9)
        P.left(5, 13, 6, 1, "#f4efe4", 9.5)
        P.left(5, 10, 4, 1, "#ffd65a", 9.5)
        P.left(5, 7, 5, 1, "#f4efe4", 9.5)
    }),
    ("watertank", IsoObjDef(w: 1, d: 1, h: 46, reads: []) { P, _ in
        for (x, y) in [(3.0, 3.0), (12, 3), (3, 12), (12, 12)] { P.box(x, y, 0, 1, 1, 14, "#4a4f5e", false) }
        P.box(2, 2, 14, 12, 12, 2, "#5a6075", false)
        P.disc(8, 8, 18, 6, "#9aa6b8")
        P.box(2, 2, 16, 12, 12, 20, TLR("#b8c2d0", "#9aa6b8", "#7f8a9c"), false)
        P.left(2, 22, 12, 1, "#7f8a9c", 14)
        P.left(2, 29, 12, 1, "#7f8a9c", 14)
        P.disc(8, 8, 37, 5, "#c9d1dc")
    }),
    ("antenna", IsoObjDef(w: 1, d: 1, h: 56, anim: true, reads: ["frame"]) { P, s in
        P.box(6, 6, 0, 4, 4, 2, "#4a4f5e", false)
        P.box(7, 7, 2, 1, 1, 46, "#6a7080", false)
        for z in [24.0, 34, 42] { P.box(3, 7, z, 10, 1, 1, "#6a7080", false) }
        P.dot(7, 7, 49, s.frame % 4 < 2 ? "*#ff5a5a" : "#6a2a2a", 2, 2)
        if s.frame % 4 < 2 { P.glow(7, 7, 49, 6, "rgba(255,90,90,0.4)") }
    }),
    ("books", IsoObjDef(w: 1, d: 1, h: 14, reads: []) { P, _ in
        let c = ["#c2453f", "#5aa7ff", "#7cc47f", "#ffd65a", "#c27bff"]
        for i in 0..<5 { P.box(4 + D(i % 2), 5 - D(i % 2), D(i) * 2.4, 8, 6, 2.4, c[i], false) }
        P.box(11, 9, 0, 3, 3, 6, "#e8e4d8", false)
    }),
    ("palm", IsoObjDef(w: 1, d: 1, h: 96, plant: true, reads: ["weather"]) { P, s in
        // A ringed trunk leaning out, a crown of drooping fronds and coconuts.
        for i in 0..<14 {
            let lean = D(i * i) * 0.03
            P.box(6 + lean, 6, D(i * 5), 4, 4, 5, i % 2 != 0 ? TLR("#a8865a", "#8a6a44", "#6e5236") : TLR("#bf9c6c", "#a07e54", "#7e6040"), false)
        }
        let cx = 6 + 13 * 13 * 0.03 + 2
        for k in 0..<7 {
            let a = (D(k) / 7) * PI * 2 + 0.3
            for j in 1..<11 {
                let J = D(j)
                P.disc(cx + JSMath.cos(a) * J * 1.5, 8 + JSMath.sin(a) * J * 1.1, 72 - J * J * 0.18, max(0.8, 2.4 - J * 0.15), k % 2 != 0 ? "#3f8a3a" : j % 3 != 0 ? "#56a64a" : "#6fbf5a")
            }
        }
        for (dx, dy) in [(-1.0, 1.0), (1, 2), (0, -1)] { P.disc(cx + dx, 8 + dy, 68, 1.6, "#6e4a2a") }
        if s.weather == "snow" { P.disc(cx, 8, 74, 3, "#eef3fa") }
    }),
    ("umbrella", IsoObjDef(w: 1, d: 1, h: 46, reads: []) { P, _ in
        P.box(7, 7, 0, 2, 2, 36, "#e8e4d8", false)
        // A canopy rising to a point, in eight panels of red and white.
        var r = 10.0
        while r >= 0 {
            var a = 0.0
            while a < PI * 2 {
                let panel = jsMod(jsFloor(((a + 0.2) / (PI * 2)) * 8), 2)
                P.disc(8 + JSMath.cos(a) * r, 8 + JSMath.sin(a) * r, 34 + (10 - r) * 0.7, 0.9, panel != 0 ? "#f4efe4" : "#e24a4a")
                a += 0.6 / max(1, r)
            }
            r -= 0.5
        }
        P.disc(8, 8, 41.5, 1.2, "#e8e4d8")
    }),
    ("lounger", IsoObjDef(w: 1, d: 1, h: 18, station: "rest", stations: front(1, 1), reads: []) { P, _ in
        for (x, y) in [(3.0, 3.0), (12, 3), (3, 13), (12, 13)] { P.box(x, y, 0, 1, 1, 4, "#6e4a2a", false) }
        P.box(2, 4, 4, 12, 10, 2, TLR("#4fb3d9", "#3a8fb0", "#2e7290"), false)
        var y = 5.0
        while y < 14 { P.top(2, y, 12, 1, "#f4efe4", 6); y += 3 }
        P.box(2, 2, 6, 12, 3, 9, TLR("#4fb3d9", "#3a8fb0", "#2e7290"), false)
        P.box(4, 8, 6, 5, 3, 2, "#f4efe4", false)
    }),
    ("surfboard", IsoObjDef(w: 1, d: 1, h: 40, reads: []) { P, _ in
        // Stood on its tail against the wall behind it.
        for vi in 0..<34 {
            let v = D(vi)
            let half = v < 4 ? 1 + v * 0.6 : v > 26 ? max(0.5, (34 - v) * 0.45) : 3.5
            P.left(8 - half, v, half * 2, 1, vi % 9 == 4 ? "#ffd65a" : "#4fb3d9", 3)
        }
        P.left(7, 2, 2, 30, "rgba(255,255,255,0.35)", 3.1)
    }),
    ("tiki", IsoObjDef(w: 1, d: 1, h: 46, anim: true, reads: ["frame"]) { P, s in
        P.box(7, 7, 0, 2, 2, 32, TLR("#c9a06a", "#a8865a", "#8a6a44"), false)
        for v in [8.0, 18, 26] { P.box(6.5, 6.5, v, 3, 3, 1, "#6e4a2a", false) }
        P.box(5.5, 5.5, 32, 5, 5, 3, "#6e4a2a", false)
        let f = s.frame % 3
        P.dot(7, 7, 38 + D(f), "*#ffd65a", 2, 3)
        P.dot(6 + D(f % 2), 7, 37, "*#ff8a3a", 3, 2)
        P.glow(8, 8, 37, 18, "rgba(255,170,90,0.5)")
        P.glow(8, 8, 0, 22, "rgba(255,170,90,0.25)", true)
    }),
    ("campfire", IsoObjDef(w: 1, d: 1, h: 26, anim: true, reads: ["frame"]) { P, s in
        for k in 0..<8 {
            let a = (D(k) / 8) * PI * 2
            P.disc(8 + JSMath.cos(a) * 6, 8 + JSMath.sin(a) * 6, 1.5, 2, k % 2 != 0 ? "#8a8478" : "#77736a")
        }
        P.box(3, 7, 1, 10, 2, 2, TLR("#8a5a36", "#6e4428", "#55331d"), false)
        P.box(7, 3, 1, 2, 10, 2, TLR("#8a5a36", "#6e4428", "#55331d"), false)
        // Flames flicker through three shapes.
        let f = s.frame % 3
        P.disc(8, 8, 5, 3.5 - D(f) * 0.4, "*#ff8a3a")
        P.disc(8 - (f == 1 ? 1 : 0), 8, 8 + D(f), 2.4, "*#ffb347")
        P.disc(8 + (f == 2 ? 1 : 0), 8, 11 + D(f), 1.4, "*#ffe28a")
        P.dot(6 + D(f * 2), 8, 15 + D(f * 2), "*#ffd65a", 1, 1)
        P.glow(8, 8, 8, 22, "rgba(255,150,70,0.55)")
        P.glow(8, 8, 0, 30, "rgba(255,150,70,0.3)", true)
    }),
    ("logpile", IsoObjDef(w: 1, d: 1, h: 16, reads: []) { P, _ in
        let end = TLR("#9a6a40", "#8a5a36", "#d9b07a")
        for (y, z) in [(3.0, 0.0), (8, 0), (5.5, 4.5), (10.5, 4.5), (8, 9)] {
            if y > 12 { continue }
            P.box(1, y, z, 14, 4, 4, end, false)
            P.right(y + 3, z + 1, 2, 2, "#b8875a", 15)
        }
    }),
    ("mushroom", IsoObjDef(w: 1, d: 1, h: 14, plant: true, reads: []) { P, _ in
        for (x, y, hgt, r) in [(5.0, 6.0, 6.0, 3.2), (10, 9, 4, 2.4), (7, 11, 3, 1.8)] {
            P.box(x - 0.5, y - 0.5, 0, 1.5, 1.5, hgt, "#f4efe4", false)
            P.disc(x, y, hgt + 1, r, "#d9413a")
            P.dot(x - 1, y, hgt + 2, "#ffffff", 1, 1)
            P.dot(x + 1, y - 1, hgt + 1.5, "#ffffff", 1, 1)
        }
    }),
    ("lantern", IsoObjDef(w: 1, d: 1, h: 46, anim: true, reads: ["hour"]) { P, s in
        P.box(7, 7, 0, 2, 2, 38, "#3a3f50", false)
        P.box(7, 7, 38, 6, 2, 1, "#3a3f50", false)
        P.box(10, 7, 26, 4, 4, 8, "#2e3240", false)
        let on = s.hour >= 17 || s.hour < 7
        P.left(10.5, 27, 3, 6, on ? "*#ffd27a" : "#c9b48a", 11.5)
        P.glow(12, 9, 30, on ? 22 : 10, on ? "rgba(255,200,120,0.5)" : "rgba(255,200,120,0.12)")
        if on { P.glow(12, 9, 0, 24, "rgba(255,200,120,0.25)", true) }
    }),
    ("waterfall", IsoObjDef(w: 1, d: 1, h: 52, anim: true, onWater: true, reads: ["frame"]) { P, s in
        // Water spills over a mossy lip from the ground behind, down into the pool, and foams.
        P.box(1, 0, 32, 14, 3, 2, TLR("#6fa85a", "#77736a", "#5a564e"), false)
        for v in 0..<34 {
            let k = (v + s.frame * 3) % 8
            P.left(2, D(v) - 2, 12, 1, k < 2 ? "rgba(240,252,255,0.92)" : k < 5 ? "rgba(130,205,240,0.88)" : "rgba(95,175,230,0.88)", 2.5)
            if (v + s.frame * 2) % 11 == 0 { P.left(4 + D(v % 5), D(v) - 2, 1, 2, "rgba(255,255,255,0.95)", 2.6) }
        }
        for i in 0..<6 { P.disc(3 + D(i) * 2.2, 5 + D(i % 2), 0.5, 2.4, "rgba(255,255,255,0.85)") }
        P.dot(4 + D((s.frame * 5) % 9), 6, 3 + D(s.frame % 3) * 2, "#ffffff", 1, 1)
    }),
]
