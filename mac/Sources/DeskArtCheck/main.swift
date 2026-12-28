import DeskArt
import DeskCore
import Foundation
import ImageIO
import CoreGraphics

// deskart-check <dir>: draws every case in <dir>/cases.json with DeskArt and compares the fills
// with <dir>/js.txt (made by tools/deskart/record.js from Deskmates' JavaScript).
var args = Array(CommandLine.arguments.dropFirst())
// deskart-check shot <out.png> <room.json> [day|evening|night] [station] [skin] [fling|ufo]: a room drawn as the room window
// (fling: asleep, picked up and thrown to the right, drawn lying where they were knocked over; ufo: one half way over)
// draws it, a mate working at the station, to look at (a themed room for a preview, say).
if args.first == "shot" {
    guard args.count >= 3, let json = try? String(contentsOfFile: args[2], encoding: .utf8) else { print("usage: deskart-check shot <out.png> <room.json> [day|evening|night][+weather][@seconds] [station] [skin] [fling|ufo]"); exit(2) }
    let e = RoomEngine(roomJSON: json)
    var seed: Int64 = 7
    e.random = { seed = (seed * 16807) % 2147483647; return Double(seed) / 2147483647 }
    // "night+ufo": the time of day and a weather; "night+ufo@5000": and so many seconds on.
    let tod = (args.count > 3 ? args[3] : "day").split(separator: "@").map(String.init)
    let sky = tod[0].split(separator: "+").map(String.init)
    e.timeOfDay = sky[0]
    e.weatherSetting = sky.count > 1 ? sky[1] : "clear"
    e.fit(maxW: 900, maxH: 720)
    var now = 1_700_000_000_000.0 + (tod.count > 1 ? (Double(tod[1]) ?? 0) * 1000 : 0)
    let fling = args.count > 6 && args[6] == "fling"
    e.sync([RoomActor(id: "claude:a1", name: "", state: fling ? "sleep" : "work", station: args.count > 4 ? args[4] : "chat", skin: args.count > 5 ? args[5] : "office", hue: 35)], now: now)
    for _ in 0..<300 { now += 100; e.step(dt: 0.1, now: now) }
    if fling {
        // (Over the front of the picture, the ground floor or the grass before it.)
        e.grab("claude:a1", 0.3, 0.74, now: now)
        var fx = 0.3
        for _ in 0..<8 { now += 16; fx += 0.03; e.carry("claude:a1", fx, 0.75, now: now); e.step(dt: 0.016, now: now) }
        e.drop("claude:a1", fx, 0.75, now: now)
        var down = 0
        for _ in 0..<400 { now += 16; e.step(dt: 0.016, now: now); if e.tumbling("claude:a1") { down += 1; if down > 70 { break } } }
        print(down > 70 ? "knocked over" : "not knocked over (\(down) frames tumbling)")
    }
    if args.count > 6 && args[6] == "ufo" { e.ufo(now: now); now += 3000 }
    guard let img = e.render(now: now), CanvasBitmap.writePNG(img, URL(fileURLWithPath: args[1])) else { print("could not draw the room"); exit(1) }
    print("wrote \(args[1])")
    exit(0)
}
// deskart-check look <out.png> <skin>…: the skins side by side in every island pose, 8x, to look at.
// A skin can wear extras: office|glasses,mustache
if args.first == "look" {
    let skins = Array(args.dropFirst(2))
    guard args.count >= 3 else { print("usage: deskart-check look <out.png> <skin>…"); exit(2) }
    let poses = Cast.islandPoses
    let cw = Sprites.W * 2, ch = Sprites.H * 2, k = 8
    let cols = poses.map(\.frames).reduce(0, +)
    let ctx = CGContext(data: nil, width: cols * cw * k, height: skins.count * ch * k, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .none
    ctx.setFillColor(CGColor(red: 0.2, green: 0.22, blue: 0.27, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
    for (row, skin) in skins.enumerated() {
        var col = 0
        for p in poses { for f in 0..<p.frames {
            let look = skin.split(separator: "|", maxSplits: 1).map(String.init)
            if let img = Cast.characterImage(look[0], accessory: look.count > 1 ? look[1] : nil, prop: false, pose: p.pose, frame: f) {
                ctx.draw(img, in: CGRect(x: col * cw * k, y: (skins.count - 1 - row) * ch * k, width: cw * k, height: ch * k))
            }
            col += 1
        } }
    }
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: args[1]) as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    exit(CGImageDestinationFinalize(dest) ? 0 : 1)
}
if args.first == "sync" { exit(checkSync(Array(args.dropFirst()))) }
if args.first == "bench" { exit(benchRoom(Array(args.dropFirst()))) }
let mode = ["core", "iso", "room", "merge"].contains(args.first ?? "") ? args.removeFirst() : "sprites"
let dir = args.first ?? "/tmp/deskart"
let url = URL(fileURLWithPath: dir)
if mode == "core" { exit(checkCore(url)) }
if mode == "merge" { exit(checkMerge(url)) }
if mode == "iso" { exit(checkIso(url)) }
// DESKART_GPU=1: the cached room pictures do their light on the graphics card (what the app does)
if ProcessInfo.processInfo.environment["DESKART_GPU"] == "1" { FastFrame.useGPU = true }
if mode == "room" { exit(checkRoom(url)) }

struct Case: Decodable {
    let kind, skin, pose: String
    let frame, unit, facing: Int
    let hue: Int?
    let id: String?
    let prop: Bool?
    let accessory: String?
}
struct Recipe: Decodable {
    struct R: Decodable { let head, hat, body, extra: String?; let colors: [String: String]? }
    let id: String
    let recipe: R
}
struct Drawn: Decodable { let pal: [String]; let px: String; let w: Int? }
struct File: Decodable { let cases: [Case]; let recipes: [Recipe]; let fits: [String: [String: [Int]]]; let drawn: [String: Drawn] }

let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: url.appendingPathComponent("cases.json")))
for r in file.recipes {
    Sprites.skins["mix:\(r.id)"] = Sprites.skinFor(head: r.recipe.head, hat: r.recipe.hat, body: r.recipe.body, extra: r.recipe.extra, colors: r.recipe.colors ?? [:])
}
Sprites.fits = file.fits
for (id, a) in file.drawn { Sprites.drawn["draw:\(id)"] = Sprites.makeDrawn(["base": Sprites.decodeArt(pal: a.pal, px: a.px, width: a.w ?? 32)]) }

func num(_ d: Double) -> String { d == d.rounded() ? String(Int(d)) : String(d) }

let js = try String(contentsOf: url.appendingPathComponent("js.txt"), encoding: .utf8)
var jsBlocks: [(String, [String])] = []
for line in js.split(separator: "\n", omittingEmptySubsequences: true) {
    if line.hasPrefix("# ") { jsBlocks.append((String(line), [])) } else { jsBlocks[jsBlocks.count - 1].1.append(String(line)) }
}

var out: [String] = []
var bad = 0
for (i, c) in file.cases.enumerated() {
    let col = c.id.map { ActorColors.of($0) } ?? ActorColors.hue(c.hue ?? 210)
    let fx = c.kind == "fx" ? Sprites.fx(c.skin, c.frame) : nil
    let groups = fx?.groups ?? (c.kind == "mini"
        ? Sprites.buildMini(c.skin, c.pose, c.frame, col, accessory: c.accessory)
        : Sprites.buildCharacter(c.skin, c.pose, c.frame, col, accessory: c.accessory, prop: c.prop ?? true))
    let fills = Painter.fills(groups, unit: c.unit, facing: c.facing, width: fx?.w ?? (c.kind == "mini" ? Sprites.MINI.W : Sprites.W), at: Place(e: 3, f: 5))
    let mine = fills.map { "\($0.x) \($0.y) \($0.w) \($0.h) \($0.color) \(num($0.blur))" }
    let (head, theirs) = jsBlocks[i]
    out.append(head)
    out += mine
    if mine != theirs {
        bad += 1
        if bad <= 5 {
            let k = (0..<min(mine.count, theirs.count)).first { mine[$0] != theirs[$0] } ?? min(mine.count, theirs.count)
            print("✗ \(head)\n   fill \(k): swift \(k < mine.count ? mine[k] : "—")\n            js    \(k < theirs.count ? theirs[k] : "—")  (\(mine.count) vs \(theirs.count) fills)")
        }
    }
}
try (out.joined(separator: "\n") + "\n").write(to: url.appendingPathComponent("swift.txt"), atomically: true, encoding: .utf8)
// A contact sheet of the cast, to look at with eyes too.
if let ctx = Painter.context(64 * 4 * 6, 56 * 4 * 3) {
    let names = ["commander", "office", "scientist", "cat", "robot", "ninja", "chef", "droid", "astronaut", "knight", "draw:t", "mix:r2"]
    for (i, n) in names.enumerated() {
        let g = Sprites.buildCharacter(n, i % 3 == 0 ? "type" : i % 3 == 1 ? "rest" : "walk", 1, ActorColors.hue(i * 40), prop: true)
        let f = Painter.fills(g, unit: 8, facing: 1, width: Sprites.W, at: Place(e: Double(i % 6 * 256), f: Double(i / 6 * 224)))
        Painter.draw(f, in: ctx, height: 56 * 4 * 3)
    }
    if let img = ctx.makeImage(), let dest = CGImageDestinationCreateWithURL(url.appendingPathComponent("sheet.png") as CFURL, "public.png" as CFString, 1, nil) {
        CGImageDestinationAddImage(dest, img, nil)
        CGImageDestinationFinalize(dest)
    }
}
print(bad == 0 ? "✓ all \(file.cases.count) cases match" : "\(bad) of \(file.cases.count) cases differ")
exit(bad == 0 ? 0 : 1)

// ---- core: DeskCore's progress against progress.js (tools/deskart/record-core.js) ----
func checkCore(_ url: URL) -> Int32 {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("deskcore-\(getpid()).json")
    try? FileManager.default.removeItem(at: tmp)
    let store = Store(url: tmp)
    // Someone who drew the old glass-house block: loading progress gives them the glass wall.
    store.editProgress { $0["owned"] = .array(($0["owned"].array ?? []) + [.string("block:glass")]) }
    let p = Progress(store: store)
    var seed: Int64 = 12345
    p.random = { seed = (seed * 16807) % 2147483647; return Double(seed) / 2147483647 }
    var toasts: [String] = []
    p.onToast = { t, _ in toasts.append(t) }
    let tools = ["Edit", "Read", "Bash", "Grep", "Write", "Glob"]
    for i in 0..<260 { p.onTool(actorId: "a1", tool: tools[i % 6].lowercased(), rawTool: tools[i % 6]) }
    for i in 0..<120 { p.onTurn(actorId: "a1", actorName: i % 3 != 0 ? "MonsterMealTime" : "Deskmates") }
    for _ in 0..<3 { p.onFailure() }
    p.onPermission()
    p.onHelpers(6)
    for i in 0..<60 { p.onActiveMinute(station: i < 40 ? "code" : "web") }
    p.onFocusDone(minutes: 25); p.onFocusDone(minutes: 10)
    for _ in 0..<12 { p.onBug(actorId: "a1") }
    for _ in 0..<11 { p.onChest(actorId: "a1") }
    p.onUfo()
    _ = p.spend(7); _ = p.spend(-3)
    store.editProgress { $0["coins"] = .number(($0["coins"].double ?? 0) + 400) }
    // Out of any festival, then two 10-pulls at Christmas (some from its set not owned yet).
    let off = Progress.calendar.date(from: DateComponents(year: 2026, month: 7, day: 1, hour: 12))!
    let xmas = Progress.calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 12))!
    var pulls = [p.pull(1, now: off), p.pull(10, now: off), p.pull(10, now: off), p.pull(1, now: off), p.pull(10, now: xmas), p.pull(10, now: xmas)]
    // Ten duplicates in a row: the next pull is something not owned yet.
    store.editProgress { $0["dupes"] = .number(10) }
    pulls.append(p.pull(1, now: off))
    // Two of the level-ups' free pulls taken (the third stays waiting in progress.gifts).
    let gifts = [p.gift(), p.gift()]
    // Hooks into actors: a Claude session working and finishing.
    let actors = Actors(store: store)
    var turns = 0
    actors.onTurn = { _, _ in turns += 1 }
    for raw: [String: Any] in [
        ["hook_event_name": "SessionStart", "session_id": "s1", "cwd": "/Users/x/Proj", "source": "startup"],
        ["hook_event_name": "UserPromptSubmit", "session_id": "s1", "cwd": "/Users/x/Proj", "prompt": "fix   the\n bug please"],
        ["hook_event_name": "PreToolUse", "session_id": "s1", "cwd": "/Users/x/Proj", "tool_name": "Edit", "tool_input": ["file_path": "/a/b/c.swift"]],
        ["hook_event_name": "Stop", "session_id": "s1", "cwd": "/Users/x/Proj"],
    ] { if let ev = Hooks.summarize(raw) { actors.claude(ev) } }
    let a = actors.map["claude:s1"]
    let hooksOK = a?.name == "Proj" && a?.state == "done" && a?.label == "Edit · c.swift" && a?.prompt == "fix the bug please" && turns == 1
    print(hooksOK ? "✓ hooks: a Claude session works and finishes" : "✗ hooks: \(a?.state ?? "-") \(a?.label ?? "-") \(a?.prompt ?? "-") turns \(turns)")
    if !hooksOK { return 1 }
    _ = EventServer(); _ = Activity(); _ = Desk.deskmatesRunning
    // The cast: a drawing saved and worn, a recipe previewed, a sheet drawn, the 夥伴 page's data.
    let cast = Cast(store: store, progress: p, actors: actors)
    let (art, _) = cast.art(skin: "knight")
    let saved = cast.saveDrawing(id: nil, px: art)
    if let id = saved.id { cast.equip(target: "ai", skin: "draw:\(id)") }
    let col = cast.collection()
    let castOK = saved.error == nil && art.contains { $0 != nil } && store.settings["characters"]["ai"]["skin"].string == "draw:\(saved.id ?? "")"
        && col["homemade"].array?.count == 1 && cast.preview(recipe: .object(["head": .string("cat")])) != nil
        && cast.islandMates().allSatisfy { cast.sheet($0) != nil }
    print(castOK ? "✓ cast: draw, wear, preview, sheets, collection" : "✗ cast: \(saved) \(col["homemade"])")
    if !castOK { return 1 }
    // 每個專案的 AI 夥伴各一套：換了就自己穿、清單裡標 own；改回後跟 AI 夥伴一樣
    cast.equip(target: "project:demo", skin: "office")
    let own = cast.collection()["people"].array?.first { $0["target"].string == "project:demo" }
    cast.forgetProject("demo")
    let gone = store.settings["characters"]["projects"]["demo"].isNull
    let projOK = own?["own"].truthy == true && gone
    print(projOK ? "✓ cast: per-project look, forget" : "✗ cast: per-project \(String(describing: own))")
    if !projOK { return 1 }
    try? FileManager.default.removeItem(at: tmp)

    guard let theirs = try? JSON.parse(Data(contentsOf: url.appendingPathComponent("core-js.json"))) else { print("no core-js.json"); return 2 }
    var mine = store.progress
    mine["achievements"] = .array((store.progress["achievements"].object ?? [:]).keys.sorted().map { .string($0) })
    var bad = 0
    func same(_ name: String, _ a: JSON, _ b: JSON) {
        if a != b { bad += 1; print("✗ \(name)\n   swift \(String(data: (try? a.data(pretty: false)) ?? Data(), encoding: .utf8)!.prefix(600))\n   js    \(String(data: (try? b.data(pretty: false)) ?? Data(), encoding: .utf8)!.prefix(600))") }
    }
    for key in Set((mine.object ?? [:]).keys).union((theirs["progress"].object ?? [:]).keys).sorted() {
        same("progress.\(key)", mine[key], theirs["progress"][key])
    }
    same("toasts", .array(toasts.map { .string($0) }), theirs["toasts"])
    let pj: JSON = .array(pulls.map { r in r.error.map { .object(["error": .string($0)]) } ?? .object(["results": .array(r.results.map { .object(["id": .string($0.id), "duplicate": .bool($0.duplicate)]) })]) })
    same("pulls", pj, theirs["pulls"])
    let gj: JSON = .array(gifts.map { r in .object(["results": .array(r.results.map { .object(["id": .string($0.id), "duplicate": .bool($0.duplicate)]) }), "level": r.level.map { .number(Double($0)) } ?? .null]) })
    same("gifts", gj, theirs["gifts"])
    // The festivals on, every day of ten years, kept where it changes.
    var festivals: [String] = []
    var day = Progress.calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 12))!
    while Progress.calendar.component(.year, from: day) < 2036 {
        let on = Catalog.festivalsAt(day)
        let line = on.isEmpty ? "-" : on.map { "\($0.id) \($0.from)..\($0.to) \($0.year)" }.joined(separator: " + ")
        if !(festivals.last?.hasSuffix(" \(line)") ?? false) {
            let c = Progress.calendar.dateComponents([.year, .month, .day], from: day)
            festivals.append(String(format: "%04d-%02d-%02d ", c.year!, c.month!, c.day!) + line)
        }
        day = Progress.calendar.date(byAdding: .day, value: 1, to: day)!
    }
    same("festivals", .array(festivals.map { .string($0) }), theirs["festivals"])
    // An old save is kept beside itself before it is changed; a current one is not copied.
    do {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("deskcore-old-\(getpid())")
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let old = dir.appendingPathComponent("old.json"), now = dir.appendingPathComponent("now.json")
        let oldText = #"{"settings":{"layoutVersion":9},"progress":{"coins":77},"room":{"zones":[]}}"#
        try? oldText.write(to: old, atomically: true, encoding: .utf8)
        try? #"{"settings":{"layoutVersion":13},"progress":{"coins":5}}"#.write(to: now, atomically: true, encoding: .utf8)
        let a = Store(url: old); a.flush()
        let b = Store(url: now); b.flush()
        let kept = try? String(contentsOfFile: old.path + ".before-v13", encoding: .utf8)
        let ok = kept == oldText && a.progress["coins"].int == 77 && a.room.isNull && !FileManager.default.fileExists(atPath: now.path + ".before-v13")
        if ok { print("✓ old save: kept beside itself before the upgrade") } else { bad += 1; print("✗ old save backup: kept \(kept ?? "nil")") }
        try? FileManager.default.removeItem(at: dir)
    }
    // The real save, copied: loading and writing it keeps every value that was in it.
    let real = Store.defaultURL
    if let raw = try? JSON.parse(Data(contentsOf: real)) {
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("deskcore-save-\(getpid()).json")
        try? FileManager.default.removeItem(at: copy)
        try? FileManager.default.copyItem(at: real, to: copy)
        let st = Store(url: copy)
        st.flush()
        let back = (try? JSON.parse(Data(contentsOf: copy))) ?? .null
        try? FileManager.default.removeItem(at: copy)
        // Every leaf of the original is still there with the same value (defaults may add keys).
        func lost(_ a: JSON, _ b: JSON, _ path: String) -> [String] {
            if let o = a.object {
                return o.flatMap { k, v in lost(v, b.object?[k] ?? .null, path + "." + k) }
            }
            return a == b ? [] : [path]
        }
        // The v11 change is meant to touch these (free characters now pulled, the office worker stays), and the
        // settings of the strip and the corner room are dropped (Store.load); everything else must come back.
        let migrated = ["save.settings.roomBounds", "save.progress.owned", "save.settings.layoutVersion", "save.settings.characters",
                        "save.settings.mode", "save.settings.scale", "save.settings.roomPos", "save.settings.roomZoom"]
        let missing = lost(raw, back, "save").filter { p in !migrated.contains { p.hasPrefix($0) } }
        let owned = Set(back["progress"]["owned"].array?.compactMap(\.string) ?? [])
        let rawOwned = Set(raw["progress"]["owned"].array?.compactMap(\.string) ?? [])
        let gone: Set<String> = ["skin:scientist", "skin:cat", "skin:robot", "skin:droid"]
        // 已經升級過的存檔：之後抽到的那幾個照留，一個都不能少
        let leave = (raw["settings"]["layoutVersion"].double ?? 0) < 11 ? gone : []
        // Things taken out of the catalog (the glass-house block, the plots) leave the collection on load.
        let retired = rawOwned.filter { id in !Catalog.items.contains { $0.id == id } }
        let ownedOK = rawOwned.subtracting(leave).subtracting(retired).subtracting(["skin:commander", "skin:clawd"]).isSubset(of: owned) && owned.isDisjoint(with: leave) && owned.contains("skin:office") && !owned.contains("skin:clawd")
        if !ownedOK { bad += 1; print("✗ v11/v12: owned \(owned.sorted())") }
        if missing.isEmpty { print("✓ real save: loads and writes back with nothing lost") } else { bad += 1; print("✗ real save lost: \(missing.prefix(10))") }
    }
    print(bad == 0 ? "✓ core: progress, toasts and pulls match" : "\(bad) parts differ")
    return bad == 0 ? 0 : 1
}
