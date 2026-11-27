import AppKit

// 除錯：KNIGHTNOTCH_TEST 一串滑鼠動作，直接送給卡片的視窗（不動真的滑鼠），用來自己測長按、拖曳。
// 一步一段，分號隔開，座標是面板左上角算起的點：
//   4            等幾秒
//   d:300,60     在那裡按下
//   m:500,60     按著移過去（0.4 秒走完）
//   u            放開
//   c:300,60     點一下
//   o、x         打開、收起卡片
// 例：KNIGHTNOTCH_PIN=1 KNIGHTNOTCH_TEST="4;d:300,150;0.7;m:600,150;2;u"
enum SelfTest {
    static let frames = ProcessInfo.processInfo.environment["KNIGHTNOTCH_FRAMES"] != nil     // 除錯：開合動畫每一格隔多久印出來（找掉格）
    static let bubble = ProcessInfo.processInfo.environment["KNIGHTNOTCH_BUBBLE"] != nil     // 除錯：假裝系統的島右邊多一顆小泡泡（放音樂時那顆），看電量、時間有沒有讓開
    static var down: Bool?      // 測試在跑時：假的滑鼠現在按著嗎（真的按鍵狀態不會跟著假事件變）
    static func run(_ window: @escaping () -> NSWindow?, expand: @escaping (Bool) -> Void = { _ in }) {
        guard let script = ProcessInfo.processInfo.environment["KNIGHTNOTCH_TEST"] else { return }
        var at = 0.0
        var last = CGPoint.zero
        var n = 0
        func send(_ type: NSEvent.EventType, _ p: CGPoint, after t: Double) {
            n += 1
            let number = n
            DispatchQueue.main.asyncAfter(deadline: .now() + t) {
                guard let w = window() else { return }
                let loc = CGPoint(x: p.x, y: w.frame.height - p.y)
                if let e = NSEvent.mouseEvent(with: type, location: loc, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: w.windowNumber, context: nil, eventNumber: number, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1) {
                    if type == .leftMouseDown { down = true } else if type == .leftMouseUp { down = false }
                    w.sendEvent(e)
                }
            }
        }
        func point(_ s: Substring) -> CGPoint? {
            let v = s.split(separator: ",").compactMap { Double($0) }
            return v.count == 2 ? CGPoint(x: v[0], y: v[1]) : nil
        }
        for step in script.split(separator: ";") {
            if let wait = Double(step) { at += wait; continue }
            let kind = step.prefix(1), rest = step.dropFirst(2)
            switch kind {
            case "d": if let p = point(rest) { send(.leftMouseDown, p, after: at); last = p }
            case "m":
                guard let p = point(rest) else { continue }
                for i in 1...12 {
                    let k = Double(i) / 12
                    send(.leftMouseDragged, CGPoint(x: last.x + (p.x - last.x) * k, y: last.y + (p.y - last.y) * k), after: at + 0.4 * k)
                }
                at += 0.4; last = p
            case "u": send(.leftMouseUp, last, after: at)
            case "c": if let p = point(rest) { send(.leftMouseDown, p, after: at); send(.leftMouseUp, p, after: at + 0.06); at += 0.06; last = p }
            case "o": DispatchQueue.main.asyncAfter(deadline: .now() + at) { expand(true) }
            case "x": DispatchQueue.main.asyncAfter(deadline: .now() + at) { expand(false) }
            default: break
            }
            at += 0.02
        }
    }
}
