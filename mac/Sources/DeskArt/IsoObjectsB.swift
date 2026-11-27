import Foundation

// iso.js OBJECTS, second half: home comforts, garden and yard, and everything that hangs on a wall
// (beanbag .. corkboard), in the JS key order.

private func chatStations() -> [IsoStation] { [IsoStation(-1, 0), IsoStation(-1, 1), IsoStation(2, 0), IsoStation(2, 1), IsoStation(0, 2), IsoStation(1, 2)] }

let objectsB: [(String, IsoObjDef)] = [
    // ---- Home comforts: somewhere to flop, to talk, to write and to play music.
    ("beanbag", IsoObjDef(w: 1, d: 1, h: 16, station: "rest", stations: front(1, 1), sit: [0, -9, 5], reads: []) { P, s in
        let c = "#e0913a"
        // A squashed sack: wide and low, a bump at the back, a dent where you sit.
        P.disc(6, 9, 3, 6, dk(c, 0.2))
        P.disc(10, 9, 3, 6, dk(c, 0.2))
        P.disc(6, 9, 5, 5.5, c)
        P.disc(10, 9, 5, 5.5, c)
        P.disc(8, 5, 8, 5, lt(c, 0.06))
        P.disc(8, 10, 6.5, 3.5, lt(c, 0.16))
        P.dot(6, 5, 11, lt(c, 0.3), 2, 1)
    }),
    ("armchair", IsoObjDef(w: 1, d: 1, h: 24, station: "rest", stations: front(1, 1), sit: [0, -7, 6], reads: []) { P, s in
        let c = "#7a8f4a"
        for (x, y) in [(2.0, 4.0), (13, 4), (2, 13), (13, 13)] { P.box(x, y, 0, 1, 1, 3, WOOD_D, false) }
        P.box(1, 3, 3, 14, 11, 5, dk(c, 0.12))
        P.box(1, 3, 8, 14, 4, 12, c)
        P.box(1, 3, 3, 3, 11, 10, c)
        P.box(12, 3, 3, 3, 11, 10, c)
        P.box(4, 7, 8, 8, 7, 3, lt(c, 0.1))
        P.box(5, 4, 13, 6, 2, 5, "#e8d9b0", false)
    }),
    // A low table under a quilt with oranges on top: where everyone sits and talks.
    ("kotatsu", IsoObjDef(w: 2, d: 2, h: 18, station: "chat", stations: chatStations(), reads: []) { P, s in
        let quilt = "#c2453f"
        // The quilt spreads out wider than the table top laid on it.
        P.box(0, 0, 0, 32, 32, 8, TLR(lt(quilt, 0.12), quilt, dk(quilt, 0.3)))
        var u = 3.0
        while u < 30 { P.left(u, 3, 2, 2, "#f4efe4", 32); P.right(32 - u, 3, 2, 2, "#e0cfb4", 32); u += 6 }
        P.box(3, 3, 8, 26, 26, 2, WOOD)
        P.disc(16, 16, 13, 4.5, "#a87048")
        P.disc(14, 15, 14.5, 2, "#f08a2a")
        P.disc(18, 16, 14.5, 2, "#f08a2a")
        P.disc(16, 18, 15, 2, "#f39a3a")
        P.dot(14, 15, 16.5, "#4f8f45", 1, 1)
        P.box(24, 7, 11, 3, 3, 3, "#f4f4f6")
        P.top(24, 7, 3, 3, "#7a4a2a", 14)
    }),
    ("nightstand", IsoObjDef(w: 1, d: 1, h: 26, reads: ["hour"]) { P, s in
        P.box(2, 4, 0, 12, 10, 12, WOOD)
        P.left(3, 6, 10, 4, dk(WOOD, 0.25), 14)
        P.left(3, 1, 10, 4, dk(WOOD, 0.25), 14)
        P.left(7, 8, 2, 1, "#d6b36a", 14.2)
        P.left(7, 3, 2, 1, "#d6b36a", 14.2)
        P.box(7, 8, 12, 2, 2, 5, "#c9ced8", false)
        P.box(5, 6, 17, 6, 6, 5, "#f1d9a8")
        let on = s.hour >= 18 || s.hour < 7
        P.top(6, 7, 4, 4, on ? "*#fff3d0" : "#fff3d0", 22)
        if on { P.glow(8, 9, 19, 14, "rgba(255,200,120,0.4)") }
    }),
    ("wardrobe", IsoObjDef(w: 2, d: 1, h: 58, reads: []) { P, s in
        let c = "#b07a4a"
        P.box(1, 3, 0, 30, 11, 50, c)
        P.left(3, 4, 12, 43, lt(c, 0.06), 14)
        P.left(17, 4, 12, 43, lt(c, 0.06), 14)
        P.left(15, 3, 2, 45, dk(c, 0.3), 14)
        P.left(13, 22, 1, 6, "#e8c25a", 14.3)
        P.left(18, 22, 1, 6, "#e8c25a", 14.3)
        P.left(1, 0, 30, 3, dk(c, 0.3), 14)
        P.box(0, 2, 50, 32, 13, 3, dk(c, 0.2))
    }),
    ("dresser", IsoObjDef(w: 2, d: 1, h: 34, reads: []) { P, s in
        let c = "#e8dcc4"
        P.box(1, 3, 0, 30, 11, 22, c)
        for r in 0..<3 {
            let z = 3 + D(r) * 6
            P.left(3, z, 26, 5, lt(c, 0.05), 14)
            P.left(3, z + 5, 26, 1, dk(c, 0.16), 14)
            P.left(9, z + 2, 2, 1, "#b08a5a", 14.2)
            P.left(21, z + 2, 2, 1, "#b08a5a", 14.2)
        }
        P.box(0, 2, 22, 32, 13, 2, dk(c, 0.08))
        // A vase of flowers and a framed photo on top.
        P.box(5, 6, 24, 4, 4, 5, "#5a8fd9")
        P.dot(7, 8, 30, "#4f8f45", 1, 1)
        P.dot(6, 7, 31, "#ff8fb1", 2, 1)
        P.dot(5, 8, 32, "#ffd65a", 1, 1)
        P.dot(8, 7, 32, "#ffffff", 1, 1)
        P.box(20, 6, 24, 7, 2, 8, "#8a5a36", false)
        P.left(21, 25, 5, 6, "#9fd0e8", 8.1)
        P.left(22, 25, 3, 3, "#5f9a4e", 8.2)
    }),
    // A writing desk with a typewriter: where diaries and documents get written.
    ("writingdesk", IsoObjDef(w: 2, d: 1, h: 34, anim: true, station: "write", stations: front(2, 1), reads: ["active", "frame"]) { P, s in
        for (x, y) in [(1.0, 3.0), (1, 11)] { P.box(x, y, 0, 2, 2, 10, WOOD_D, false) }
        P.box(20, 3, 0, 10, 10, 10, WOOD_D)
        P.left(21, 6, 8, 3, dk(WOOD_D, 0.25), 13)
        P.left(21, 1, 8, 3, dk(WOOD_D, 0.25), 13)
        P.box(0, 2, 10, 32, 12, 2, WOOD)
        P.box(8, 6, 12, 12, 7, 4, "#3d6a52")
        P.box(9, 4, 16, 10, 4, 2, "#2f5340")
        P.left(10, 18, 8, 6 + (s.active ? D(s.frame % 3) : 0), "#fbf6e6", 6)
        for i in 0..<5 { P.top(9 + D(i) * 2, 10, 1, 1, "#e8e4d8", 16) }
        P.top(9, 12, 10, 1, "#1c1a20", 16)
        P.box(23, 6, 12, 6, 5, 2, "#f4efe4", false)
        P.top(24, 7, 4, 1, "#9aa0b0", 14)
        // A banker's lamp: brass stem, a long green shade.
        P.box(2, 6, 12, 5, 4, 1, "#c9a24a", false)
        P.box(4, 7, 13, 1, 1, 6, "#c9a24a", false)
        P.box(1, 6, 19, 7, 3, 2, "#2f7a5a")
        P.top(1, 6, 7, 3, "#3f9a72", 21)
        if s.active { P.glow(4, 8, 17, 12, "rgba(255,220,150,0.35)") }
    }),
    ("turntable", IsoObjDef(w: 1, d: 1, h: 30, anim: true, station: "music", stations: front(1, 1), reads: ["active", "frame"]) { P, s in
        P.box(1, 3, 0, 14, 11, 14, WOOD_D)
        let sleeves = ["#c2453f", "#5aa7ff", "#ffd65a", "#7cc47f"]
        for i in 0..<4 { P.left(2 + D(i) * 3, 2, 2, 10, sleeves[i], 14) }
        P.box(1, 3, 14, 14, 11, 3, "#2a2530")
        P.disc(7, 8, 17.5, 4.5, "#141218")
        P.disc(7, 8, 17.6, 1.5, s.active && s.frame % 2 != 0 ? "#ffd65a" : "#e0405a")
        P.box(12, 5, 17, 1, 6, 1, "#c9ced8", false)
        if s.active {
            let b = D(s.frame % 3)
            P.dot(12, 4, 23 + b, "#2b2233", 1, 3)
            P.dot(11, 4, 23 + b, "#2b2233", 1, 1)
        }
    }),
    // An acoustic guitar leaning on its stand.
    ("guitar", IsoObjDef(w: 1, d: 1, h: 42, station: "music", stations: front(1, 1), reads: []) { P, s in
        P.box(3, 10, 0, 10, 2, 2, "#2a2b33", false)
        P.box(7, 6, 0, 2, 2, 16, "#2a2b33", false)
        // Body (two bouts and a waist), sound hole, bridge, neck and head.
        let body: [Double] = [8, 10, 12, 13, 14, 14, 14, 13, 12, 10, 9, 9, 10, 11, 12, 12, 11, 10, 8, 6]
        for (i, wd) in body.enumerated() { P.left(8 - wd / 2, 2 + D(i), wd, 1, "#d08a3a", 10) }
        P.left(1, 6, 14, 1, "#b8702a", 10.05)
        P.left(6.5, 14, 3, 3, "#3a2416", 10.1)
        P.left(5.5, 6, 5, 1, "#3a2416", 10.1)
        P.left(7, 22, 2, 12, "#6e4428", 10.1)
        P.left(6.5, 34, 3, 4, "#3a2416", 10.1)
        P.left(8, 6, 1, 29, "rgba(240,236,224,0.7)", 10.2)
    }),
    ("fan", IsoObjDef(w: 1, d: 1, h: 36, anim: true, reads: ["frame"]) { P, s in
        P.disc(8, 9, 1, 4.5, "#c9ced8")
        P.box(7.5, 8, 1, 1, 1, 19, "#c9ced8", false)
        P.box(6, 6, 18, 4, 4, 4, "#d9dde6", false)
        // A round cage facing out, three blades turning inside it.
        let cz = 28.0
        faceDisc(P, 8, cz, 7, "#7a8396", 10.4)
        faceDisc(P, 8, cz, 6, "#e4e8ee", 10.5)
        let turn = (D(s.frame % 6) / 6) * ((PI * 2) / 3)
        for k in 0..<3 {
            let a = turn + (D(k) * PI * 2) / 3
            var r = 1.5
            while r < 6 { P.left(8 + JSMath.cos(a) * r - 1, cz + JSMath.sin(a) * r - 1, 2.2, 2.2, "#5aa7ff", 10.8); r += 0.7 }
        }
        var a = 0.0
        while a < PI * 2 { P.left(8 + JSMath.cos(a) * 6.6, cz + JSMath.sin(a) * 6.6, 1, 1, "#7a8396", 11); a += 0.2 }
        P.left(7, cz - 1, 2, 2, "#4a5263", 11.2)
    }),
    ("lavalamp", IsoObjDef(w: 1, d: 1, h: 26, anim: true, reads: ["frame"]) { P, s in
        P.box(6, 6, 0, 4, 4, 4, "#3a3f50", false)
        P.box(6, 6, 4, 4, 4, 12, TLR("*#ff7fb8", "*#ff5fa0", "*#e0488a"), false)
        // Blobs of wax drifting up and down.
        let b = D(s.frame % 8)
        P.dot(7, 10, 6 + b, "*#ffd65a", 2, 2)
        P.dot(8, 9, 14 - b, "*#ffb347", 1, 2)
        P.box(6, 6, 16, 4, 4, 3, "#3a3f50", false)
        P.glow(8, 8, 10, 14, "rgba(255,95,160,0.45)")
    }),
    ("candles", IsoObjDef(w: 1, d: 1, h: 20, anim: true, reads: ["frame"]) { P, s in
        P.box(3, 4, 0, 10, 9, 1, "#c9a24a", false)
        for (i, (x, y, h)) in [(5.0, 6.0, 9.0), (10, 7, 6), (7, 10, 4)].enumerated() {
            P.box(x - 1, y - 1, 1, 2, 2, h, "#f4ecd8", false)
            let f = (s.frame + i) % 3
            P.dot(x, y, h + 4 + (f == 1 ? 1 : 0), "*#ffe28a", 1, 2)
            P.dot(x, y, h + 2, "*#ff9a3a", 1, 1)
        }
        P.glow(8, 8, 8, 16, "rgba(255,180,90,0.45)")
        P.glow(8, 8, 0, 18, "rgba(255,180,90,0.22)", true)
    }),
    ("plush", IsoObjDef(w: 1, d: 1, h: 20, reads: []) { P, s in
        let c = "#c08850"
        P.disc(5, 11, 2, 2, c)
        P.disc(11, 11, 2, 2, c)
        P.disc(8, 8, 6, 4.5, c)
        P.disc(4, 9, 7, 1.6, c)
        P.disc(12, 9, 7, 1.6, c)
        P.disc(8, 9, 6, 2.5, lt(c, 0.25))
        P.disc(8, 8, 13, 4, c)
        P.disc(5, 8, 16.5, 1.6, c)
        P.disc(11, 8, 16.5, 1.6, c)
        P.disc(8, 10, 12, 1.6, lt(c, 0.3))
        P.dot(6.5, 10, 14.5, "#2b2233", 1, 1)
        P.dot(9.5, 10, 14.5, "#2b2233", 1, 1)
        P.dot(8, 11, 12.5, "#2b2233", 1, 1)
        P.dot(7, 10, 9.5, "#e24a6a", 3, 1)
    }),
    // A kitchen counter: sink, stove and kettle. Residents come to make tea.
    ("kitchen", IsoObjDef(w: 2, d: 1, h: 32, anim: true, station: "coffee", stations: front(2, 1), reads: ["active", "frame"]) { P, s in
        P.box(0, 2, 0, 32, 12, 18, "#e8e4dc")
        for u in [2.0, 12, 22] { P.left(u, 2, 8, 13, "#f4f0e8", 14); P.left(u + 6, 9, 1, 3, "#9aa0aa", 14.2) }
        P.left(0, 0, 32, 2, "#5a5e6a", 14)
        P.box(0, 2, 18, 32, 12, 2, "#5a6273")
        P.top(3, 5, 10, 7, "#9aa6b8", 20)
        P.top(4, 6, 8, 5, "#6a7488", 20)
        P.box(7, 3, 20, 1, 1, 6, "#c9ced8", false)
        P.box(7, 3, 25, 1, 4, 1, "#c9ced8", false)
        P.top(18, 5, 12, 8, "#2a2b33", 20)
        P.disc(21, 10, 20.5, 2.2, s.active ? "*#ff6a3a" : "#4a4f5e")
        P.disc(27, 8, 20.5, 2.2, "#4a4f5e")
        P.box(25, 6, 20.5, 4, 3, 4, "#c2453f", false)
        P.box(28.5, 7, 22, 2, 1, 1, "#c2453f", false)
        if s.active { P.dot(27, 7, 28 + D(s.frame % 3), "#e6e9f0", 1, 2) }
    }),
    ("waterdispenser", IsoObjDef(w: 1, d: 1, h: 46, anim: true, station: "coffee", stations: front(1, 1), reads: ["active", "frame"]) { P, s in
        P.box(3, 4, 0, 10, 9, 26, "#e8e8ee")
        P.left(4, 10, 8, 8, "#cfd3dc", 13)
        P.left(5, 15, 2, 2, "#5aa7ff", 13.2)
        P.left(9, 15, 2, 2, "#e0405a", 13.2)
        P.left(5, 11, 6, 1, "#9aa0aa", 13.2)
        // The big upside-down bottle of water on top.
        let blue = TLR("#b8e0fa", "#8cc8f0", "#6aaedc")
        P.box(6, 7, 26, 4, 3, 2, blue, false)
        P.box(4, 5, 28, 8, 7, 11, blue, false)
        P.left(5, 30, 1, 7, "#e6f6ff", 12.1)
        if s.active { P.dot(8, 10, 30 + D(s.frame % 6), "#ffffff", 1, 1) }
    }),
    // ---- Garden and yard.
    ("bench", IsoObjDef(w: 2, d: 1, h: 24, station: "rest", stations: front(2, 1), sit: [0, -7, 5], reads: []) { P, s in
        let iron = "#2e3240"
        for x in [2.0, 28] { P.box(x, 4, 0, 2, 9, 7, iron, false); P.box(x, 3, 7, 2, 2, 13, iron, false) }
        for i in 0..<3 { P.box(1, 5 + D(i) * 3, 7, 30, 2, 1.5, i % 2 != 0 ? "#a8744a" : "#b8845a", false) }
        for i in 0..<3 { P.box(1, 3, 11 + D(i) * 3, 30, 1, 2, "#b8845a", false) }
    }),
    ("mailbox", IsoObjDef(w: 1, d: 1, h: 32, reads: []) { P, s in
        let blue = TLR("#5a9fe0", "#3a7ab8", "#2e6294")
        P.box(7, 7, 0, 2, 2, 18, "#6e4428", false)
        P.box(4, 3, 18, 8, 10, 6, blue, false)
        P.box(4.5, 3, 24, 7, 10, 1, blue, false)
        P.box(5.5, 3, 25, 5, 10, 1, blue, false)
        P.left(6, 20, 4, 1, "#1e4466", 13.1)
        P.box(12, 6, 21, 1, 1, 7, "#e0405a", false)
        P.box(12, 6, 26, 1, 3, 2, "#e0405a", false)
    }),
    ("fence", IsoObjDef(w: 1, d: 1, h: 20, reads: []) { P, s in
        let c = TLR("#f4efe4", "#e2dccb", "#b8b0a0")
        // Two rails behind, pickets with gaps between them in front.
        P.box(0, 6, 4, 16, 1, 2, c, false)
        P.box(0, 6, 10, 16, 1, 2, c, false)
        for x in [1.5, 5.5, 9.5, 13.5] { P.box(x, 7.5, 0, 1.5, 1.5, 13, c, false); P.box(x + 0.25, 7.5, 13, 1, 1.5, 1.5, c, false) }
    }),
    ("swing", IsoObjDef(w: 2, d: 1, h: 46, anim: true, station: "rest", stations: front(2, 1), sit: [0, -12, 8], reads: ["frame"]) { P, s in
        let wood = TLR("#b8845a", "#a0703f", "#7e5530")
        for x in [1.0, 29] { for y in [2.0, 12] { P.box(x, y, 0, 2, 2, 40, wood, false) } }
        P.box(0, 7, 40, 32, 2, 3, wood, false)
        // The seat sways back and forth on its ropes.
        let sways: [Double] = [0, 1.5, 2.5, 1.5, 0, -1.5, -2.5, -1.5]
        let k = s.frame % 8
        let sw = k >= 0 ? sways[k] : .nan // JS: undefined for a negative frame
        for zi in 14..<40 {
            let z = D(zi)
            let t = (40 - z) / 26
            P.dot(10, 8 + sw * t, z, "#d9c9a0", 1, 1)
            P.dot(22, 8 + sw * t, z, "#d9c9a0", 1, 1)
        }
        P.box(9, 6 + sw, 12, 14, 4, 2, TLR("#e05a4a", "#c2453f", "#9a3530"), false)
    }),
    ("fountain", IsoObjDef(w: 2, d: 2, h: 40, anim: true, reads: ["frame"]) { P, s in
        let stone = TLR("#d6d1c8", "#b0aba2", "#8c8880")
        // An eight-sided basin, a pillar and a bowl, water jumping from the top.
        P.box(5, 2, 0, 22, 28, 8, stone, false)
        P.box(2, 5, 0, 28, 22, 8, stone, false)
        P.top(6, 4, 20, 24, "#5aa7d9", 8)
        P.top(4, 6, 24, 20, "#5aa7d9", 8)
        let f = s.frame % 4
        P.top(7 + D(f) * 2, 8, 5, 1, "#a8dcf5", 8.1)
        P.top(20 - D(f), 22, 4, 1, "#a8dcf5", 8.1)
        P.box(13, 13, 8, 6, 6, 14, stone, false)
        P.box(10, 10, 22, 12, 12, 3, stone, false)
        P.top(11, 11, 10, 10, "#5aa7d9", 25)
        P.box(15, 15, 25, 2, 2, 5, stone, false)
        for i in 0..<4 { P.dot(13 + D(i) * 2.5, 16, 31 + D((i + f) % 3), "#d8f2ff", 1, 2) }
        P.dot(16, 16, 35 + D(f % 2), "#ffffff", 1, 3)
        for (x, y) in [(10, 18), (18, 22), (22, 14)] { P.dot(D(x), D(y), 12 + D((f * 3 + x) % 9), "rgba(160,215,245,0.9)", 1, 2) }
    }),
    ("well", IsoObjDef(w: 1, d: 1, h: 44, reads: []) { P, s in
        let stone = TLR("#a8a39a", "#8f8a82", "#77736a")
        P.box(1, 1, 0, 14, 14, 9, stone, false)
        var v = 2.0
        while v < 9 { P.left(1, v, 14, 1, "#6e6a62", 15); P.right(15, v, 14, 1, "#5e5a52", 15); v += 3 }
        P.top(3, 3, 10, 10, "#1c2a3a", 9)
        P.top(5, 5, 4, 3, "#2e4a66", 9.1)
        P.box(2, 7, 9, 1.5, 2, 22, WOOD_D, false)
        P.box(12.5, 7, 9, 1.5, 2, 22, WOOD_D, false)
        P.box(3, 7.5, 24, 10, 1, 1, "#8a6a44", false)
        P.box(7.5, 8, 17, 0.6, 0.6, 7, "#d9c9a0", false)
        P.box(6, 7, 13, 4, 3, 4, TLR("#a07040", "#8a5a36", "#6e4428"), false)
        let roof = TLR("#b8553f", "#a14b38", "#7e3a2c")
        for i in 0..<6 { P.box(-1, D(i) * 1.3, 31 + D(i), 18, 16 - D(i) * 2.6, 1, roof, false) }
    }),
    ("birdhouse", IsoObjDef(w: 1, d: 1, h: 46, anim: true, reads: ["frame"]) { P, s in
        P.box(7, 7, 0, 2, 2, 28, "#6e4428", false)
        P.box(4, 5, 28, 8, 7, 8, TLR("#e8c25a", "#d9a84a", "#b8862e"), false)
        P.left(7, 31, 2, 2, "#3a2416", 12.1)
        P.box(7.5, 12, 29.5, 1, 2, 1, "#6e4428", false)
        let roof = TLR("#d8564a", "#c2453f", "#9a3530")
        P.box(3, 4, 36, 10, 9, 1.5, roof, false)
        P.box(4, 5, 37.5, 8, 7, 1.5, roof, false)
        P.box(5.5, 6.5, 39, 5, 4, 1, roof, false)
        // A little bird comes and goes, hopping on the perch.
        if s.frame % 8 < 5 {
            let hop = D(s.frame % 2)
            P.disc(9, 13, 31 + hop, 1.6, "#5aa7ff")
            P.dot(10, 14, 31.5 + hop, "#ffd65a", 1, 1)
            P.dot(9, 14, 32.5 + hop, "#2b2233", 1, 1)
        }
    }),
    ("snowman", IsoObjDef(w: 1, d: 1, h: 36, reads: []) { P, s in
        let snow = "#f2f6fb"
        P.disc(8, 8, 5, 6, dk(snow, 0.05))
        P.disc(8, 8, 15, 4.5, snow)
        P.disc(8, 8, 23, 3.5, snow)
        P.disc(6, 8, 17, 1.4, "#ffffff")
        P.dot(6.5, 10, 24.5, "#2b2233", 1, 1)
        P.dot(9, 10, 24.5, "#2b2233", 1, 1)
        P.dot(7.5, 11, 23, "#f08a2a", 2, 1)
        P.dot(7, 10.5, 16, "#2b2233", 1, 1)
        P.dot(7, 10.5, 13, "#2b2233", 1, 1)
        P.box(5, 5, 19, 6, 6, 1.5, "#c2453f", false)
        P.box(9, 9, 15, 1.5, 1.5, 4, "#c2453f", false)
        for i in 0..<5 { P.dot(3 - D(i) * 0.8, 8, 16 + D(i), "#6e4428", 1, 1); P.dot(13 + D(i) * 0.8, 8, 16 + D(i), "#6e4428", 1, 1) }
        P.box(5.5, 5.5, 26, 5, 5, 1, "#2a2b33", false)
        P.box(6.5, 6.5, 27, 3, 3, 4, "#2a2b33", false)
    }),
    ("gnome", IsoObjDef(w: 1, d: 1, h: 24, reads: []) { P, s in
        P.box(6, 6, 0, 4, 4, 2, "#5a3a24", false)
        P.box(5.5, 5.5, 2, 5, 5, 5, TLR("#4f80c4", "#3f6fb0", "#2e5590"), false)
        P.disc(8, 9, 12, 2.6, "#f2c9a0")
        P.disc(8, 10, 8.5, 2.6, "#ffffff")
        P.dot(6.5, 10.5, 13.5, "#2b2233", 1, 1)
        P.dot(9, 10.5, 13.5, "#2b2233", 1, 1)
        P.dot(7.5, 11, 12, "#e8907a", 2, 1)
        for i in 0..<5 { P.box(5.5 + D(i) * 0.5, 5.5 + D(i) * 0.5, 14 + D(i) * 1.5, 5 - D(i), 5 - D(i), 1.5, "#d8462b", false) }
    }),
    ("flowerbed", IsoObjDef(w: 1, d: 1, h: 14, plant: true, reads: []) { P, s in
        P.box(1, 1, 0, 14, 14, 3, TLR("#5a3a24", "#6e4428", "#55331d"), false)
        let cols = ["#ff5a7a", "#ffd65a", "#ffffff", "#c27bff", "#ff9a3a"]
        for i in 0..<9 {
            let x = 3 + D(i % 3) * 5
            let y = 3 + jsFloor(D(i) / 3) * 5
            P.box(x, y, 3, 0.8, 0.8, 4, "#4f8f45", false)
            P.dot(x + 1, y, 5, "#62a656", 1, 1)
            P.dot(x - 0.5, y, 9, cols[(i * 2) % 5], 2, 2)
        }
    }),
    ("sunflower", IsoObjDef(w: 1, d: 1, h: 42, plant: true, reads: []) { P, s in
        P.box(7.5, 7.5, 0, 1, 1, 30, "#4f8f45", false)
        P.box(3.5, 7.5, 12, 4, 1, 1.5, "#62a656", false)
        P.box(8.5, 7.5, 19, 4, 1, 1.5, "#62a656", false)
        faceDisc(P, 8, 33, 7, "#ffc83d", 8.9)
        var a = 0.0
        while a < PI * 2 { P.left(8 + JSMath.cos(a) * 5.5 - 1, 33 + JSMath.sin(a) * 5.5 - 1, 2.5, 2.5, "#ffe066", 9); a += PI / 5 }
        faceDisc(P, 8, 33, 3.4, "#6e4428", 9.1)
        P.left(6.5, 33.5, 2, 1, "#8a5a36", 9.2)
    }),
    ("cactus", IsoObjDef(w: 1, d: 1, h: 34, plant: true, reads: []) { P, s in
        let g = TLR("#7cbf6a", "#5a9a4a", "#3f7a3a")
        P.box(6, 6, 0, 4, 4, 26, g, false)
        P.box(0.5, 7, 10, 6, 2, 2.5, g, false)
        P.box(0.5, 7, 12, 2.5, 2, 8, g, false)
        P.box(9.5, 6.5, 14, 6, 2, 2.5, g, false)
        P.box(13, 6.5, 16, 2.5, 2, 7, g, false)
        var z = 3.0
        while z < 25 { P.dot(7, 10, z, "#e8f0d0", 1, 1); z += 4 }
        P.dot(7.5, 8, 27, "#ff8fb1", 2, 1)
    }),
    ("hedge", IsoObjDef(w: 1, d: 1, h: 20, plant: true, reads: ["weather"]) { P, s in
        P.box(1, 1, 0, 14, 14, 14, TLR("#5fa552", "#4a8c42", "#3a7234"), false)
        for i in 0..<12 {
            P.left(1 + D((i * 5) % 12), 2 + D((i * 7) % 11), 2, 1, i % 2 != 0 ? "#5aa04e" : "#3f7a3a", 15)
            P.right(15 - D((i * 3) % 12), 2 + D((i * 5) % 11), 2, 1, i % 2 != 0 ? "#478a3e" : "#2f6228", 15)
        }
        if s.weather == "snow" { P.top(1, 1, 14, 14, "#eef3fa", 14) }
    }),
    // Pumpkins; after dark the big one turns into a lantern.
    ("pumpkin", IsoObjDef(w: 1, d: 1, h: 16, plant: true, reads: ["hour"]) { P, s in
        func gourd(_ x: Double, _ y: Double, _ z: Double, _ r: Double) {
            P.disc(x, y, z, r, "#e0782a")
            P.disc(x - r * 0.35, y, z + 0.5, r * 0.5, "#ef8a36")
            P.box(x - 0.5, y - 0.5, z + r * 0.75, 1, 1, 2, "#5a7a2a", false)
        }
        P.top(2, 11, 7, 1, "#4f8f45", 0.5)
        P.top(9, 3, 1, 6, "#4f8f45", 0.5)
        gourd(7, 7, 5, 4.5)
        gourd(12, 11, 3, 3)
        if s.hour >= 18 || s.hour < 6 {
            P.dot(5.5, 9, 6.5, "*#ffd65a", 1, 1)
            P.dot(8, 9, 6.5, "*#ffd65a", 1, 1)
            P.dot(6, 9, 4, "*#ffd65a", 3, 1)
            P.glow(7, 8, 5, 12, "rgba(255,170,60,0.45)")
        }
    }),
    // Wall-mounted: mount height z, drawn on the plane y = 0; `top` is the highest point drawn.
    ("hangplant", IsoObjDef(w: 1, d: 0, h: 60, top: 58, z: 30, wall: true, reads: []) { P, s in
        P.box(7, 0, 54, 2, 5, 1, "#5a4a3a", false)
        P.box(8, 4, 42, 1, 1, 12, "#c9a06a", false)
        P.box(5, 2, 34, 6, 5, 7, TLR("#c97a4a", "#b5693d", "#93522e"), false)
        P.disc(8, 5, 42, 4, "#4f8f45")
        P.disc(6, 5, 44, 2.5, "#62a656")
        for (u, len) in [(5, 12), (9, 16), (11, 9)] {
            for v in 0..<len { P.left(D(u + (v % 4 == 0 ? 1 : 0)), 34 - D(v), 1, 1, v % 3 != 0 ? "#4f8f45" : "#7cbf6a", 6.5) }
        }
    }),
    ("walllamp", IsoObjDef(w: 1, d: 0, h: 50, top: 46, z: 28, anim: true, wall: true, reads: ["hour"]) { P, s in
        P.box(7, 0, 34, 2, 4, 1, "#3a3f50", false)
        P.box(5, 3, 28, 6, 4, 8, "#2e3240", false)
        P.left(6, 29, 4, 6, s.hour >= 17 || s.hour < 7 ? "*#ffe7a8" : "#d9c9a0", 7.5)
        P.box(5, 3, 36, 6, 4, 2, "#2e3240", false)
        P.glow(8, 6, 32, 16, "rgba(255,214,140,0.45)")
        P.glow(8, 14, 0, 20, "rgba(255,214,140,0.2)", true)
    }),
    ("meter", IsoObjDef(w: 1, d: 0, h: 34, top: 30, z: 10, wall: true, reads: []) { P, s in
        P.box(3, 0, 12, 10, 3, 14, TLR("#9aa0aa", "#8a909c", "#6e7480"), false)
        P.left(5, 19, 6, 4, "#e8e4d8", 3.5)
        P.left(6, 21, 3, 1, "#2a2b33", 3.6)
        P.box(7, 1, 0, 1, 1, 12, "#2a2b33", false)
        P.box(11, 1, 26, 1, 1, 4, "#2a2b33", false)
    }),
    ("ivy", IsoObjDef(w: 1, d: 0, h: 60, top: 56, z: 0, wall: true, reads: []) { P, s in
        let greens = ["#3f7a3a", "#4f8f45", "#62a656"]
        for i in 0..<16 { P.left(D((i * 5) % 13), 2 + D((i * 11) % 50), 4, 3, greens[i % 3], 0.6) }
        var v = 2.0
        while v < 52 { P.left(6 + jsRound(2 * JSMath.sin(v / 6)), v, 1, 6, "#5a4a2a", 0.5); v += 6 }
    }),
    ("windowbox", IsoObjDef(w: 1, d: 0, h: 36, top: 32, z: 14, wall: true, reads: []) { P, s in
        P.left(2, 20, 12, 12, "#3a2a24", 0.5)
        P.left(3, 21, 10, 10, "#ffd9a0", 0.6)
        P.left(8, 21, 1, 10, "#3a2a24", 0.7)
        P.box(1, 0, 14, 14, 4, 4, TLR("#5a3a24", "#8a5a36", "#6e4428"), false)
        for i in 0..<4 { P.disc(3 + D(i) * 3.4, 2, 19, 2, i % 2 != 0 ? "#4f8f45" : "#62a656") }
        P.dot(4, 2, 21, "#ff8fb1", 1, 1)
        P.dot(11, 2, 21, "#ffd65a", 1, 1)
    }),
    ("banner", IsoObjDef(w: 1, d: 0, h: 60, top: 56, z: 24, wall: true, reads: []) { P, s in
        P.box(2, 0, 54, 12, 3, 1, "#5a4a3a", false)
        P.left(4, 26, 8, 28, "#3f7f8a", 2)
        P.left(4, 26, 4, 3, "#f4efe4", 2.1)
        P.left(6, 40, 4, 6, "#ffd65a", 2.1)
    }),
    ("potions", IsoObjDef(w: 1, d: 0, h: 60, top: 58, z: 30, anim: true, wall: true, reads: ["frame"]) { P, s in
        P.box(1, 0, 34, 14, 6, 2, WOOD, false)
        P.box(1, 0, 46, 14, 6, 2, WOOD, false)
        let cols = ["#7cff8c", "#c27bff", "#ff8fb1", "#7ad1ff"]
        for i in 0..<3 {
            P.box(2 + D(i) * 4, 2, 36, 3, 3, 5, cols[i], false)
            P.box(3 + D(i) * 4, 2, 48, 2, 2, 6, cols[(i + 1) % 4], false)
        }
        if s.frame % 4 == 0 { P.dot(4, 4, 42, "*#ffffff", 1, 1) }
        P.glow(8, 4, 42, 12, "rgba(194,123,255,0.25)")
    }),
    ("aircon", IsoObjDef(w: 1, d: 0, h: 80, top: 76, z: 60, anim: true, wall: true, reads: ["frame"]) { P, s in
        P.box(1, 0, 60, 14, 7, 12, "#c9ccd4", false)
        P.top(1, 0, 14, 7, "#e2e4ea", 72)
        var v = 62.0
        while v < 71 { P.left(3, v, 8, 1, "#9a9eaa", 7); v += 2 }
        P.disc(12, 7, 66, 2.5, "#8a8e9a")
        P.left(12, 66 - D(s.frame % 2), 1, 1, "#5a5e6a", 7.5)
        P.box(13, 2, 46, 1, 1, 14, "#6a7080", false)
    }),
    ("fridge", IsoObjDef(w: 2, d: 0, h: 60, top: 58, z: 0, wall: true, reads: ["frame"]) { P, s in
        P.box(1, 0, 0, 30, 6, 56, "#2a3044", false)
        P.top(1, 0, 30, 6, "#3a4258", 56)
        let fruit = ["#3a9bd9", "#ffffff", "#ff8fb1", "#ffd65a"]
        for u in [3.0, 17] {
            P.left(u, 4, 12, 48, "#bfefff", 6)
            P.left(u + 1, 5, 10, 46, "#7fd6ff", 6)
            var v = 14
            while v < 50 {
                P.left(u + 1, D(v), 10, 1, "#e6fbff", 6)
                for i in 0..<4 { P.left(u + 2 + D(i) * 2.5, D(v + 1), 1, D(4 + (i + v) % 3), fruit[(i + v) % 4], 6) }
                v += 12
            }
            P.left(u + 10, 26, 1, 6, "#e6fbff", 6.5)
        }
        P.left(1, 52, 30, 4, "#1c2030", 6)
        P.left(4, 53, 10, 2, s.frame % 6 != 0 ? "*#36f9ff" : "#2a4a55", 6.5)
        P.glow(16, 8, 28, 30, "rgba(110,200,255,0.4)")
    }),
    ("shopdoor", IsoObjDef(w: 1, d: 0, h: 40, top: 34, z: 0, wall: true, reads: []) { P, s in
        P.left(1, 0, 14, 30, "#3a2a24", 0.5)
        P.left(3, 0, 10, 27, "#5a3a2c", 1)
        P.left(4, 12, 8, 12, "#ffd9a0", 1.5)
        P.left(4, 18, 8, 1, "#5a3a2c", 2)
        P.left(11, 10, 1, 2, "#e8b13a", 2)
        // A striped canvas awning over the door.
        for i in 0..<4 { P.box(D(i) * 4, 0, 31, 4, 7, 2, i % 2 != 0 ? "#f4efe4" : "#3f7f8a", false) }
        P.left(0, 30, 16, 1, "#2a5a62", 7)
        P.glow(8, 2, 18, 12, "rgba(255,200,120,0.3)")
    }),
    ("sign", IsoObjDef(w: 1, d: 0, h: 60, top: 54, z: 40, wall: true, reads: ["hour"]) { P, s in
        P.left(1, 40, 14, 13, "#e8e4d8", 1)
        P.left(2, 41, 12, 11, "#c2453f", 1.5)
        P.left(4, 49, 8, 1, "#ffe9b0", 2)
        P.left(4, 46, 3, 2, "#ffe9b0", 2)
        P.left(9, 46, 3, 2, "#ffe9b0", 2)
        P.left(4, 43, 8, 1, "#ffe9b0", 2)
        if s.hour >= 18 || s.hour < 6 { P.glow(8, 2, 46, 12, "rgba(255,90,80,0.35)") }
    }),
    // Wall-mounted: mount height z, drawn on the plane y = 0.
    ("screens", IsoObjDef(w: 2, d: 0, h: 60, z: 40, wall: true, reads: ["frame"]) { P, s in
        let cols = ["*#36f9ff", "*#7cff8c", "*#ff3ea5"]
        for (i, (u, v, w, h)) in [(2, 44, 12, 9), (16, 46, 13, 8), (6, 55, 10, 6)].enumerated() {
            P.left(D(u), D(v), D(w), D(h), "#1c1f28", 1)
            P.left(D(u + 1), D(v + 1), D(w - 2), D(h - 2), "#0f2a3a", 1)
            var k = 0
            while k < h - 3 {
                P.left(D(u + 2), D(v + 2 + k), D(2 + (k * 3 + i + s.frame) % (w - 4)), 1, cols[(i + k) % 3], 1.5)
                k += 2
            }
        }
        P.glow(16, 2, 50, 20, "rgba(54,249,255,0.3)")
    }),
    ("pipes", IsoObjDef(w: 2, d: 0, h: 64, z: 6, wall: true, reads: ["frame"]) { P, s in
        P.box(2, 0, 8, 3, 3, 52, "#5a6075", false)
        P.box(8, 0, 30, 22, 3, 3, "#4a5063", false)
        P.box(2, 0, 56, 28, 3, 3, "#5a6075", false)
        P.box(24, 0, 8, 3, 3, 22, "#6a5040", false)
        P.left(5, 31, 3, 1, "#3a3f50", 3)
        P.left(26, 20, 2, 2, s.frame % 4 != 0 ? "*#7cff8c" : "#2a3a2a", 3)
        P.left(12, 36, 1, 20, "#1c1f28", 1)
        P.left(16, 30, 1, 26, "#1c1f28", 1)
    }),
    ("window", IsoObjDef(w: 2, d: 0, h: 70, z: 22, wall: true, reads: ["hour"]) { P, s in
        let night = s.hour < 6 || s.hour >= 19
        P.left(2, 22, 28, 34, "#d9c9a8", 0.5)
        P.left(4, 24, 24, 30, night ? "#1d2a4a" : "#ffe9b0", 0.5)
        P.left(4, 24, 24, 1, "#c9b48c", 0.5)
        P.left(15, 24, 2, 30, "#d9c9a8", 0.5)
        P.left(4, 38, 24, 2, "#d9c9a8", 0.5)
        if night { P.left(8, 46, 1, 1, "#ffffff", 0.5); P.left(22, 50, 1, 1, "#ffffff", 0.5); P.left(10, 32, 3, 3, "#f4f0d0", 0.5) }
        for v in 0..<6 { P.left(3, 50 + D(v), 26, 1, v % 2 != 0 ? "#3d3a4a" : "#4a4658", 1.5) }
        P.left(0, 20, 32, 2, "#a88a62", 1.5)
        if !night { P.glow(16, 4, 36, 30, "rgba(255,220,150,0.35)") }
    }),
    ("clock", IsoObjDef(w: 1, d: 0, h: 60, z: 40, wall: true, reads: ["hour"]) { P, s in
        P.left(3, 42, 10, 10, "#f4f0e6", 1)
        P.left(4, 43, 8, 8, "#ffffff", 1)
        let hr = jsMod(s.hour, 12)
        P.left(8, 47, 1, 3, "#2b2233", 1)
        P.left(hr < 6 ? 8 : 6, 47, 2, 1, "#2b2233", 1)
    }),
    ("poster", IsoObjDef(w: 1, d: 0, h: 60, z: 34, wall: true, reads: []) { P, s in
        P.left(2, 34, 12, 16, "#2a2f4a", 1)
        P.left(4, 40, 8, 6, "#ff8fb1", 1)
        P.left(5, 42, 6, 3, "#ffd65a", 1)
        P.left(4, 36, 8, 1, "#c9ced8", 1)
    }),
    ("whiteboard", IsoObjDef(w: 2, d: 0, h: 60, z: 30, wall: true, reads: ["meeting"]) { P, s in
        P.left(2, 30, 28, 20, "#c9ced8", 1)
        P.left(3, 31, 26, 18, "#ffffff", 1)
        P.left(5, 44, 12, 1, "#5aa7ff", 1)
        P.left(5, 40, 8, 1, "#7cc47f", 1)
        P.left(18, 36, 8, 8, s.meeting ? "#ff8fb1" : "#e8e8ee", 1)
        P.left(2, 29, 28, 1, "#8a91a3", 1.5)
    }),
    ("neon", IsoObjDef(w: 2, d: 0, h: 60, z: 36, wall: true, reads: ["frame"]) { P, s in
        let on = s.frame % 8 != 0
        P.left(3, 40, 26, 12, "#1a1426", 1)
        let c = on ? "*#ff3ea5" : "#5a2a44"
        P.left(5, 48, 8, 1, c, 1.5); P.left(5, 42, 1, 6, c, 1.5); P.left(12, 42, 1, 6, c, 1.5)
        P.left(16, 42, 10, 1, on ? "*#36f9ff" : "#2a4a55", 1.5); P.left(20, 42, 1, 7, on ? "*#36f9ff" : "#2a4a55", 1.5)
        if on { P.glow(16, 2, 46, 18, "rgba(255,62,165,0.35)") }
    }),
    ("shelf", IsoObjDef(w: 2, d: 0, h: 60, z: 38, wall: true, reads: []) { P, s in
        P.box(1, 0, 38, 30, 6, 2, WOOD, false)
        P.box(4, 1, 40, 3, 4, 7, "#5aa7ff", false)
        P.box(7, 1, 40, 3, 4, 8, "#c2453f", false)
        P.box(10, 1, 40, 2, 4, 6, "#7cc47f", false)
        P.box(18, 1, 40, 5, 4, 5, "#c0704a", false)
        P.disc(20, 3, 49, 3, "#4f9e57")
        P.box(26, 2, 40, 3, 3, 4, "#e8b13a", false)
    }),
    // ---- More for the walls.
    ("painting", IsoObjDef(w: 2, d: 0, h: 64, top: 58, z: 34, wall: true, reads: []) { P, s in
        P.left(3, 34, 26, 22, "#b8862e", 1)
        P.left(4, 35, 24, 20, "#d9a84a", 1.2)
        P.left(5, 36, 22, 18, "#9fd0f0", 1.4)
        P.left(5, 36, 22, 6, "#6aa857", 1.5)
        for k in 0..<7 { P.left(7 + D(k), 42 + D(k), 12 - D(k) * 2, 1, "#7a8fb0", 1.5) }
        for k in 0..<5 { P.left(15 + D(k), 42 + D(k), 10 - D(k) * 2, 1, "#8a9fc4", 1.55) }
        P.left(12, 47, 2, 1, "#ffffff", 1.6)
        P.left(22, 49, 3, 3, "#ffd65a", 1.6)
        P.left(8, 51, 4, 1, "#ffffff", 1.6)
        P.left(7, 38, 5, 1, "#5a9a4a", 1.6)
        P.left(18, 37, 6, 1, "#7cbf6a", 1.6)
    }),
    // Photos pegged on a line of twine, and a row taped under it.
    ("photowall", IsoObjDef(w: 2, d: 0, h: 64, top: 58, z: 30, wall: true, reads: []) { P, s in
        func sag(_ u: Double) -> Double { 54 - jsRound(JSMath.sin(((u - 2) / 28) * PI) * 2) }
        for u in 2..<30 { P.left(D(u), sag(D(u)), 1, 1, "#8a6a44", 1) }
        let pics: [(Double, String, Bool)] = [(3, "#5aa7ff", true), (12, "#ff8fb1", true), (21, "#7cc47f", true), (7, "#ffd65a", false), (16, "#c27bff", false)]
        for (i, (u, c, hung)) in pics.enumerated() {
            let v = hung ? sag(u + 3) - 9 : 31 + D(i % 2)
            P.left(u, v, 7, 8, "#fbf8f0", 1.2)
            P.left(u + 1, v + 2, 5, 5, c, 1.3)
            P.left(u + 2, v + 3, 2, 2, lt(c, 0.3), 1.4)
            if hung { P.left(u + 3, v + 7, 1, 2, "#c9a06a", 1.5) } else { P.left(u + 2, v + 7, 3, 1, "rgba(255,255,255,0.8)", 1.5) }
        }
    }),
    ("calendar", IsoObjDef(w: 1, d: 0, h: 60, top: 54, z: 34, wall: true, reads: []) { P, s in
        P.left(7.5, 51, 1, 2, "#5a4a3a", 1)
        P.left(3, 35, 10, 15, "#fbf8f0", 1)
        P.left(3, 46, 10, 4, "#d8462b", 1.2)
        P.left(5, 47, 6, 1, "#ffe9e0", 1.3)
        for r in 0..<4 { for c in 0..<4 { P.left(4 + D(c) * 2.4, 37 + D(r) * 2, 1, 1, "#9a8f80", 1.3) } }
        P.left(8.8, 41, 2, 2, "#d8462b", 1.4)
    }),
    ("stringlights", IsoObjDef(w: 2, d: 0, h: 64, top: 60, z: 48, anim: true, wall: true, reads: ["frame", "hour"]) { P, s in
        let night = s.hour >= 18 || s.hour < 7
        let cols = ["#ffd65a", "#ff8fb1", "#7ad1ff", "#7cff8c"]
        // Two swags of wire with a bulb every few units; at night they're lit and twinkle.
        for u in 0..<32 {
            let v = 57 - jsRound(JSMath.sin((D(u % 16) / 16) * PI) * 4)
            P.left(D(u), v, 1, 1, "#3a3f50", 1)
            if u % 4 != 2 { continue }
            let n = u / 4
            let lit = night && (n + s.frame) % 5 != 0
            P.left(D(u) - 0.5, v - 2, 1.5, 2, lit ? "*\(cols[n % 4])" : dk(cols[n % 4], 0.2), 1.3)
        }
        if night { P.glow(16, 2, 52, 22, "rgba(255,214,140,0.32)") }
    }),
    ("dartboard", IsoObjDef(w: 1, d: 0, h: 60, top: 54, z: 36, wall: true, reads: []) { P, s in
        faceDisc(P, 8, 45, 7, "#2a2b33", 1)
        faceDisc(P, 8, 45, 6, "#e8dcc0", 1.1)
        faceDisc(P, 8, 45, 4.5, "#c2453f", 1.2)
        faceDisc(P, 8, 45, 3, "#e8dcc0", 1.3)
        faceDisc(P, 8, 45, 1.6, "#3f8a4a", 1.4)
        P.left(7.5, 44.5, 1, 1, "#c2453f", 1.5)
        P.box(9, 1.5, 47, 1, 3, 1, "#c9ced8", false)
        P.box(9, 4.5, 47, 1, 1, 2, "#ffd65a", false)
        P.box(5, 1.5, 42, 1, 3, 1, "#c9ced8", false)
        P.box(5, 4.5, 42, 1, 1, 2, "#5aa7ff", false)
    }),
    ("corkboard", IsoObjDef(w: 2, d: 0, h: 60, top: 54, z: 32, wall: true, reads: []) { P, s in
        P.left(3, 32, 26, 20, "#8a5a36", 1)
        P.left(4, 33, 24, 18, "#c99a62", 1.2)
        for i in 0..<14 { P.left(5 + D((i * 7) % 22), 34 + D((i * 5) % 16), 1, 1, "#b5864e", 1.3) }
        let notes: [(Double, Double, Double, Double, String, String)] = [
            (6, 41, 7, 7, "#fff27a", "#e0405a"), (15, 43, 6, 6, "#ffb3c8", "#5aa7ff"),
            (22, 36, 5, 8, "#ffffff", "#7cc47f"), (9, 34, 6, 5, "#b8e6ff", "#ffd65a"),
        ]
        for (u, v, w, h, c, pin) in notes {
            P.left(u, v, w, h, c, 1.4)
            var k = 1.0
            while k < h - 2 { P.left(u + 1, v + k, w - 2, 1, dk(c, 0.2), 1.5); k += 2 }
            P.left(u + w / 2, v + h - 1, 1, 1, pin, 1.6)
        }
    }),
]
