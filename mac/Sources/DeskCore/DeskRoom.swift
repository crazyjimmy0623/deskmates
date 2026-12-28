import CoreGraphics
import DeskArt
import Foundation

// The room (room.js and editor.js, ported as DeskArt's RoomEngine), run by the island.
// The engine lives on one serial queue: drawing a frame never holds up the main thread, and nothing
// touches the engine from two threads. Coins, the save and the cast stay on the main thread; the
// engine reaches them through the closures below (spending hops to main and waits for the answer).
// The main thread only ever hands work to the queue asynchronously, or waits for it with a time limit
// (pictureNow, flush), so that wait cannot deadlock.
public final class DeskRoom {
    public struct Frame {
        public let picture: RoomPicture?    // on a surface (straight to the screen), or an image when there was none to be had
        public let tags: [RoomTag]
        public let light: String        // RoomEngine.lightKey: changes when the hour or weather does
        public let width, height, zoom: Int
        public let ms: Double           // how long drawing it took
    }

    private let queue = DispatchQueue(label: "desk.room", qos: .userInteractive)
    private let engine: RoomEngine
    private let surfaces = RoomSurfaces()
    private unowned let store: Store
    private unowned let progress: Progress
    private let lock = NSLock()
    private var coinsNow = 0
    private var ownedNow: [String] = []
    private var landNow = (max: LAND_MAX, next: nil as (level: Int, size: Int)?)
    private var saveWork: DispatchWorkItem?
    /// The room as last changed, until it is in the save (under the lock). Never what is only on screen: a house
    /// still going up, a room without the piece in hand, the first room nobody has touched.
    private var unsaved: String?
    /// Rooms handed over by reload() that the engine hasn't shown yet (main thread).
    private var loading = 0
    private var drawing = false
    private var restWork: DispatchWorkItem?
    private var hoverAt: (Double, Double, Bool)?
    private var hovering = false
    /// Stations the room has furniture for (read on the main thread by Actors.stationsHere).
    public private(set) var stations: Set<String> = []
    /// Screen pixels per point the picture is drawn for (set by fit).
    public private(set) var dpr: Double = 2

    init(store: Store, progress: Progress) {
        self.store = store
        self.progress = progress
        let json = store.room.isNull ? nil : (try? store.room.data(pretty: false)).map { String(decoding: $0, as: UTF8.self) }
        engine = RoomEngine(roomJSON: json)
        engine.hands = { InputPulse.shared.count }
        engine.fades = true
        stations = engine.stations
        refresh()
        engine.coins = { [weak self] in self.map { s in s.lock.withLock { s.coinsNow } } ?? 0 }
        engine.owned = { [weak self] in self.map { s in s.lock.withLock { s.ownedNow } } ?? [] }
        engine.landCap = { [weak self] in
            guard let self else { return (max: LAND_MAX, next: nil) }
            return self.lock.withLock { self.landNow }
        }
        engine.spend = { [weak self] n in
            guard let self else { return false }
            // Spending and the new balance are read in one go on main, so an older balance can't land later.
            return Self.onMain {
                let ok = self.progress.spend(Double(n)).error == nil
                let c = self.progress.coins, o = self.progress.owned
                self.lock.withLock { self.coinsNow = c; self.ownedNow = o }
                return ok
            }
        }
        engine.priceOf = { Catalog.priceOf($0) }
        engine.itemName = { id in Catalog.items.first { $0.id == id }?.name }
        engine.nameOf = { Catalog.nameOf($0) }
        engine.saveRoom = { [weak self, unowned engine] json in
            let stations = engine.stations
            self?.lock.withLock { self?.unsaved = json }
            DispatchQueue.main.async {
                guard let self, self.loading == 0 else { return }     // from the room that reload() is replacing
                self.stations = stations
                self.save(json)
            }
        }
    }

    private static func onMain<T>(_ work: () -> T) -> T { Thread.isMainThread ? work() : DispatchQueue.main.sync(execute: work) }

    /// Coins, what is unlocked and the time/weather settings, as the engine should see them (call on main when they change).
    func refresh() {
        let coins = progress.coins, owned = progress.owned
        let max = Catalog.landMaxFor(progress.openLevel)
        let next = Catalog.stages.first { ($0.land ?? 0) > max }.map { (level: $0.level, size: $0.land!) }
        let tod = store.settings["timeOfDay"].string ?? "clock", weather = store.settings["weather"].string ?? "auto"
        let skies = owned.filter { $0.hasPrefix("sky:") }.map { String($0.dropFirst(4)) }.sorted()
        lock.withLock { coinsNow = coins; ownedNow = owned; landNow = (max, next) }
        queue.async { [engine] in
            if engine.timeOfDay != tod { engine.timeOfDay = tod }
            if engine.weatherSetting != weather { engine.weatherSetting = weather }
            if engine.ownedSkies != skies { engine.ownedSkies = skies }
        }
    }

    /// The room in the save was replaced from outside (Sync took another computer's): show that one,
    /// and whatever of the old one was still waiting to be saved is dropped.
    func reload() {
        saveWork?.cancel()
        saveWork = nil
        let json = store.room.isNull ? nil : (try? store.room.data(pretty: false)).map { String(decoding: $0, as: UTF8.self) }
        // Anything the engine said about the old room before it gets to this is already in line on main
        // ahead of the count going back down, and is dropped there.
        loading += 1
        queue.async { [weak self, engine] in
            engine.setRoom(json: json)
            self?.lock.withLock { self?.unsaved = nil }      // of the room this one replaced
            let stations = engine.stations
            DispatchQueue.main.async { self?.stations = stations; self?.loading -= 1 }
        }
    }

    // Saved 0.4 s after the last change (dragging furniture around writes once).
    private func save(_ json: String) {
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self, let v = try? JSON.parse(Data(json.utf8)) else { return }
            self.lock.withLock { if self.unsaved == json { self.unsaved = nil } }
            self.store.setRoom(v)
        }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }

    // ---- The cast ---------------------------------------------------------------------------

    /// Everyone in the room now (the full actor list, as room.js gets it).
    func sync(_ list: [ActorView]) {
        let actors = list.map { a in
            RoomActor(id: a.id, kind: a.kind, name: a.name, state: a.state, station: a.station, skin: a.skin, accessory: a.accessory,
                      hue: a.hue, say: a.say, label: a.label, icon: a.icon, helpers: a.helpers)
        }
        let now = Self.now()
        queue.async { [engine] in engine.sync(actors, now: now) }
    }

    /// Carried out of the window: gone from the room at once, not walking off.
    public func lift(_ id: String) {
        queue.async { [engine] in engine.remove(id) }
    }

    /// The room as it is now, drawn at once and waited for on main (one picture, a few ms): the room window
    /// closing tucks it back into the island (Tuck), after the ones in it were lifted out to fly back themselves.
    /// Waits at most 0.15 s, like flush(): the engine may be waiting on main to spend coins, and then neither would
    /// ever go on. nil when it took longer.
    public func pictureNow() -> CGImage? {
        let now = Self.now()
        var picture: CGImage?
        let sem = DispatchSemaphore(value: 0)
        queue.async { [engine] in picture = engine.render(now: now); sem.signal() }
        return sem.wait(timeout: .now() + 0.15) == .success ? picture : nil
    }

    /// Carried in and let go at (x, y) (0…1 of the picture): they drop from the hand onto the tile below,
    /// as if picked up in the room. Call after the cast that has them in it.
    public func arrive(_ id: String, x: Double, y: Double) {
        let now = Self.now()
        queue.async { [engine] in
            engine.unfade(id)
            engine.grab(id, x, y)
            engine.drop(id, x, y, now: now)
        }
    }

    /// One character walks over to another for a chat (Deskmates' talk effect, 6 s).
    func talk(_ from: String, to: String) {
        let now = Self.now()
        queue.async { [engine] in engine.talk(from, to: to, duration: 6000, now: now) }
    }

    /// A parcel opened (RoomStage): its sparks where it stood, (x, y) the bottom of the box in the picture's room pixels
    public func parcelPop(x: Double, y: Double, near id: String) {
        queue.async { [engine] in engine.parcelPop(x, y, near: id) }
    }

    /// A bug to fight (Fx): they stand and fight it till `until`
    public func fight(_ id: String, until: Date) {
        let ms = until.timeIntervalSince1970 * 1000
        queue.async { [engine] in engine.fight(id, until: ms) }
    }

    /// A UFO flies over the room (Fx): seen when the window is open, gone by before it is opened later
    public func ufo() {
        let now = Self.now()
        queue.async { [engine] in engine.ufo(now: now) }
    }

    public static func now() -> Double { Date().timeIntervalSince1970 * 1000 }

    // ---- Pictures ---------------------------------------------------------------------------

    /// Fit the picture into maxW x maxH points; `done` gets the size in pixels (on main).
    public func fit(maxW: Double, maxH: Double, dpr: Double, done: @escaping (_ w: Int, _ h: Int, _ zoom: Int) -> Void) {
        self.dpr = dpr
        queue.async { [engine] in
            if engine.dpr != dpr { engine.dpr = dpr }
            let r = engine.fit(maxW: maxW, maxH: maxH)
            DispatchQueue.main.async { done(r.width, r.height, r.zoom) }
        }
    }

    /// Move everyone along and draw the picture; skipped (done not called) while the last one is still drawing.
    public func frame(now: Double = DeskRoom.now(), done: @escaping (Frame) -> Void) {
        restWork?.cancel()
        restWork = nil
        guard !drawing else { return }
        drawing = true
        queue.async { [weak self, engine, surfaces] in
            let t0 = DispatchTime.now().uptimeNanoseconds
            let pic = engine.frame(now: now, to: surfaces)
            let ms = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6
            let f = Frame(picture: pic, tags: engine.tags(now: now), light: engine.lightKey(now: now),
                          width: engine.width, height: engine.height, zoom: engine.zoom, ms: ms)
            DispatchQueue.main.async {
                self?.drawing = false
                done(f)
            }
        }
    }

    /// Nobody is looking (closed, minimized, covered up): half a minute on, what the picture is drawn with goes
    /// (some 300 MB for a big room), unless a frame is asked for before then. On main, like frame().
    public func rest(after seconds: Double = 30) {
        restWork?.cancel()
        let w = DispatchWorkItem { [engine, surfaces] in
            autoreleasepool { engine.forgetPicture(); surfaces.drain() }
        }
        restWork = w
        queue.asyncAfter(deadline: .now() + seconds, execute: w)
    }

    /// A catalog thing as a picture (obj:, block:, floor:, wall:, land:, bp:), 1 fine pixel = 1 pixel.
    public func icon(_ id: String, done: @escaping (CGImage?) -> Void) {
        queue.async { [engine] in
            let img = engine.icon(id)
            DispatchQueue.main.async { done(img) }
        }
    }

    /// Several at once, back together on main (the ones it can't draw left out).
    public func icons(_ ids: [String], done: @escaping ([String: CGImage]) -> Void) {
        queue.async { [engine] in
            var out: [String: CGImage] = [:]
            for id in ids { if let img = engine.icon(id) { out[id] = img } }
            DispatchQueue.main.async { done(out) }
        }
    }

    // ---- Building (editor.js) ---------------------------------------------------------------

    /// One build step (edit, pick, flip, erase, click, land, plan, state); the state after it, on main.
    public func build(_ op: @escaping (RoomEngine) -> RoomBuildState, done: @escaping (RoomBuildState) -> Void) {
        queue.async { [engine] in
            let s = op(engine)
            DispatchQueue.main.async { done(s) }
        }
    }

    /// Picking a character up, carrying them with the pointer, and letting go (fractions of the picture).
    public func grab(_ id: String, _ fx: Double, _ fy: Double) {
        let now = Self.now()
        queue.async { [engine] in engine.grab(id, fx, fy, now: now) }
    }
    public func carry(_ id: String, _ fx: Double, _ fy: Double) {
        let now = Self.now()
        queue.async { [engine] in engine.carry(id, fx, fy, now: now) }
    }
    public func drop(_ id: String, _ fx: Double, _ fy: Double) {
        let now = Self.now()
        queue.async { [engine] in engine.drop(id, fx, fy, now: now) }
    }

    /// Where a parcel lands for `actor` (RoomEngine.parcelSpot), on the main thread; nil: nobody there yet.
    public func parcelSpot(_ id: String, near actor: String?, keep: Set<String>, done: @escaping ((x: Double, y: Double)?) -> Void) {
        queue.async { [engine] in
            let p = engine.parcelSpot(id, near: actor, keep: keep)
            DispatchQueue.main.async { done(p) }
        }
    }

    public func letGo() {
        let now = Self.now()
        queue.async { [engine] in engine.letGo(now: now) }
    }

    /// The pointer over the picture (fractions 0...1): only the latest position is sent, one at a time.
    /// `shift`: Shift held (a floor click then repaints the whole storey).
    public func hover(_ fx: Double, _ fy: Double, shift: Bool = false, done: @escaping (RoomBuildState) -> Void) {
        hoverAt = (fx, fy, shift)
        guard !hovering else { return }
        sendHover(done)
    }

    private func sendHover(_ done: @escaping (RoomBuildState) -> Void) {
        guard let (fx, fy, shift) = hoverAt else { return }
        hoverAt = nil
        hovering = true
        queue.async { [weak self, engine] in
            let s = engine.hover(fx, fy, shift: shift)
            DispatchQueue.main.async {
                guard let self else { return }
                self.hovering = false
                done(s)
                self.sendHover(done)
            }
        }
    }

    /// The pointer left the picture: a hover still waiting is dropped.
    public func leave(done: @escaping (RoomBuildState) -> Void) {
        hoverAt = nil
        build({ $0.leave() }, done: done)
    }

    /// Writes what was changed in the room and isn't in the save yet (quitting, or another computer's save coming in):
    /// edits still queued on the engine are waited for, at most 1 s (the engine may be waiting on main to spend coins,
    /// and main is the one waiting here).
    func flush() {
        saveWork?.cancel()
        saveWork = nil
        let sem = DispatchSemaphore(value: 0)
        queue.async { sem.signal() }
        // Not caught up, with another room on its way in: what there is may still be of the old one.
        guard sem.wait(timeout: .now() + 1) == .success || loading == 0 else { return }
        let json = lock.withLock { () -> String? in defer { unsaved = nil }; return unsaved }
        guard let json, let v = try? JSON.parse(Data(json.utf8)), v != store.room else { return }
        store.setRoom(v)
    }
}
