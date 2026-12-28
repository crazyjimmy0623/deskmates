import AppKit
import Foundation
import Network

// Where the cast's events come from, replacing Deskmates' activity.js, foreground-mac.js and server.js.

/// The front app (its menu-bar name, and its file name when that differs) and how long since the
/// last key or mouse input. Only app names are read, never window titles or contents.
public final class Activity {
    public var onForeground: (_ app: String, _ alias: String) -> Void = { _, _ in }
    public var onIdle: (_ seconds: Double) -> Void = { _ in }
    private var observer: NSObjectProtocol?
    private var timer: Timer?

    public init() {}

    public func start() {
        stop()
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.report(app)
        }
        report(NSWorkspace.shared.frontmostApplication)
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.onIdle(Activity.idleSeconds) }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        InputPulse.shared.start()
    }

    public func stop() {
        if let o = observer { NSWorkspace.shared.notificationCenter.removeObserver(o) }
        observer = nil
        timer?.invalidate()
        timer = nil
        InputPulse.shared.stop()
    }

    private func report(_ app: NSRunningApplication?) {
        let name = app?.localizedName ?? ""
        let file = app?.bundleURL?.deletingPathExtension().lastPathComponent ?? ""
        onForeground(name, file == name ? "" : file)
    }

    public static var idleSeconds: Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }
}

/// Your hands, without reading them: a key or a click pressed since the last look, from the time since
/// the last of each kind (as the idle time: no permission asked, never which key), looked at 12 times a
/// second. Your mate types along on the island and at its desk (Windows: foreground.ps1 'input').
public final class InputPulse {
    public static let shared = InputPulse()
    /// Presses so far (keys and clicks; a few inside one look count once) and when the last was (uptime)
    public private(set) var count = 0
    public private(set) var at: Double = 0
    private var last: [UInt32: Double] = [:]
    private var timer: Timer?

    public func start() {
        guard timer == nil else { return }
        last = [:]
        let t = Timer(timeInterval: 1.0 / 12, repeats: true) { [weak self] _ in self?.look() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Pressing away now: a press in the last `within` seconds (none ever: nothing to follow)
    public func typing(within: Double = 2) -> Bool { count > 0 && ProcessInfo.processInfo.systemUptime - at < within }

    private func look() {
        let now = ProcessInfo.processInfo.systemUptime
        var hit = false
        for type in [CGEventType.keyDown, .leftMouseDown, .rightMouseDown] {
            let when = now - CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: type)
            if let before = last[type.rawValue], when > before + 0.02 { hit = true }
            last[type.rawValue] = when
        }
        if hit { count += 1; at = now }
    }
}

/// The local endpoint Claude Code hooks, Codex and other tools post to (127.0.0.1:47321, the port
/// Deskmates used, so installed hooks keep working). Always answers an empty 204, so a hook's
/// response can never steer Claude; anything from a browser (Origin / Sec-Fetch-Site) is refused.
public final class EventServer {
    /// (DESKMATES_PORT, as on Windows: a test build with a home of its own runs beside the one in use.)
    public static let port: UInt16 = ProcessInfo.processInfo.environment["DESKMATES_PORT"].flatMap(UInt16.init) ?? 47321
    static let maxBody = 20 * 1024 * 1024
    /// POST path -> handler with the parsed JSON body (on the main queue).
    public internal(set) var routes: [String: (Any) -> Void] = [:]   // Desk 的 init 設一次，之後只在背景讀
    private var listener: NWListener?
    public private(set) var listening = false
    public var onState: (Bool) -> Void = { _ in }

    private var stopped = true
    private var generation = 0
    /// Bound right now (read straight from the listener, before onState hops to main).
    public var bound: Bool { listener?.state == .ready }

    public init() {}

    /// Keeps trying until it gets the port: right after Deskmates quits, its closed connections hold
    /// 47321 (TIME_WAIT) for up to half a minute and the listener cannot bind yet.
    public func start() {
        stopped = false
        generation += 1
        listen()
    }

    private func listen() {
        guard !stopped, listener == nil else { return }
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: Self.port)!)
        params.allowLocalEndpointReuse = true
        guard let l = try? NWListener(using: params) else { return }
        l.newConnectionHandler = { [weak self] c in self?.serve(c) }
        l.stateUpdateHandler = { [weak self] st in
            DispatchQueue.main.async {
                guard let self, self.listener === l else { return }
                switch st {
                case .ready: self.listening = true; self.onState(true)
                case .failed, .waiting:
                    self.listening = false
                    self.onState(false)
                    l.cancel()
                    self.listener = nil
                    let g = self.generation
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                        guard let self, self.generation == g else { return }
                        self.listen()
                    }
                case .cancelled: self.listening = false; self.onState(false)
                default: break
                }
            }
        }
        l.start(queue: .global(qos: .utility))
        listener = l
    }

    public func stop() { stopped = true; generation += 1; listener?.cancel(); listener = nil }

    private func serve(_ c: NWConnection) {
        c.start(queue: .global(qos: .utility))
        var buf = Data()
        func reply(_ status: String, _ body: String = "") {
            let head = "HTTP/1.1 \(status)\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
            c.send(content: Data(head.utf8), completion: .contentProcessed { _ in c.cancel() })
        }
        func read() {
            c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, done, err in
                guard let self else { c.cancel(); return }
                if let data { buf.append(data) }
                guard let headEnd = buf.range(of: Data("\r\n\r\n".utf8)) else {
                    if done || err != nil || buf.count > 64 * 1024 { c.cancel() } else { read() }
                    return
                }
                let head = String(decoding: buf[..<headEnd.lowerBound], as: UTF8.self)
                let lines = head.components(separatedBy: "\r\n")
                let first = lines.first?.split(separator: " ") ?? []
                guard first.count >= 2 else { reply("400 Bad Request"); return }
                let method = String(first[0]), path = String(first[1])
                var headers: [String: String] = [:]
                for l in lines.dropFirst() {
                    guard let i = l.firstIndex(of: ":") else { continue }
                    headers[l[..<i].lowercased()] = l[l.index(after: i)...].trimmingCharacters(in: .whitespaces)
                }
                if method == "GET" && path == "/health" { reply("200 OK", "ok"); return }
                if headers["origin"] != nil || headers["sec-fetch-site"] != nil { reply("403 Forbidden"); return }
                guard method == "POST", let handler = self.routes[path] else { reply("404 Not Found"); return }
                let length = Int(headers["content-length"] ?? "") ?? 0
                // A negative length would trap in prefix(_:) below and take the whole app down.
                guard length >= 0 else { reply("400 Bad Request"); return }
                guard length <= Self.maxBody else { reply("204 No Content"); return }
                let have = buf.count - headEnd.upperBound
                if have < length && !done && err == nil { read(); return }
                let body = buf[headEnd.upperBound...].prefix(length)
                reply("204 No Content")
                // Malformed payloads are ignored: the cast must never get in the way.
                if let json = try? JSONSerialization.jsonObject(with: body) {
                    DispatchQueue.main.async { handler(json) }
                }
            }
        }
        read()
    }
}
