import Foundation

// JSON that keeps key order, the way JS objects do: rooms are hashed and cached by their
// JSON.stringify text, so the order of a zone's keys is part of what a room is.

public indirect enum JSONV: Equatable {
    case null, bool(Bool), num(Double), str(String), arr([JSONV]), obj([(String, JSONV)])

    public static func == (a: JSONV, b: JSONV) -> Bool { a.stringify() == b.stringify() }

    public subscript(key: String) -> JSONV? {
        if case .obj(let kv) = self { return kv.first { $0.0 == key }?.1 }
        return nil
    }
    public var string: String? { if case .str(let s) = self { return s }; return nil }
    public var number: Double? { if case .num(let n) = self { return n }; return nil }
    public var array: [JSONV]? { if case .arr(let a) = self { return a }; return nil }
    public var entries: [(String, JSONV)]? { if case .obj(let kv) = self { return kv }; return nil }
    /// JS truthiness.
    public var truthy: Bool {
        switch self {
        case .null: return false
        case .bool(let b): return b
        case .num(let n): return n != 0 && !n.isNaN
        case .str(let s): return !s.isEmpty
        default: return true
        }
    }

    /// JSON.stringify.
    public func stringify() -> String {
        var out = ""
        write(&out)
        return out
    }
    func write(_ out: inout String) {
        switch self {
        case .null: out += "null"
        case .bool(let b): out += b ? "true" : "false"
        case .num(let n): out += n.isFinite ? jsNum(n) : "null"
        case .str(let s): JSONV.quote(s, &out)
        case .arr(let a):
            out += "["
            for (i, v) in a.enumerated() { if i > 0 { out += "," }; v.write(&out) }
            out += "]"
        case .obj(let kv):
            out += "{"
            for (i, (k, v)) in kv.enumerated() { if i > 0 { out += "," }; JSONV.quote(k, &out); out += ":"; v.write(&out) }
            out += "}"
        }
    }
    static func quote(_ s: String, _ out: inout String) {
        out += "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if u.value < 0x20 { out += String(format: "\\u%04x", u.value) } else { out.unicodeScalars.append(u) }
            }
        }
        out += "\""
    }

    /// JSON.parse, keeping key order.
    public static func parse(_ text: String) throws -> JSONV {
        var p = Parser(Array(text.utf8))
        let v = try p.value()
        p.ws()
        guard p.i == p.u.count else { throw ParseError.junk(p.i) }
        return v
    }
    public enum ParseError: Error { case junk(Int), bad(Int) }

    struct Parser {
        let u: [UInt8]
        var i = 0
        init(_ u: [UInt8]) { self.u = u }
        mutating func ws() { while i < u.count, u[i] == 32 || u[i] == 9 || u[i] == 10 || u[i] == 13 { i += 1 } }
        mutating func lit(_ s: String) -> Bool {
            let b = Array(s.utf8)
            guard i + b.count <= u.count, Array(u[i..<i + b.count]) == b else { return false }
            i += b.count
            return true
        }
        mutating func value() throws -> JSONV {
            ws()
            guard i < u.count else { throw ParseError.bad(i) }
            switch u[i] {
            case 123:
                i += 1
                var kv: [(String, JSONV)] = []
                ws()
                if i < u.count, u[i] == 125 { i += 1; return .obj(kv) }
                while true {
                    ws()
                    guard case .str(let k) = try value() else { throw ParseError.bad(i) }
                    ws()
                    guard i < u.count, u[i] == 58 else { throw ParseError.bad(i) }
                    i += 1
                    let v = try value()
                    if let at = kv.firstIndex(where: { $0.0 == k }) { kv[at].1 = v } else { kv.append((k, v)) }
                    ws()
                    guard i < u.count else { throw ParseError.bad(i) }
                    if u[i] == 44 { i += 1; continue }
                    if u[i] == 125 { i += 1; return .obj(kv) }
                    throw ParseError.bad(i)
                }
            case 91:
                i += 1
                var a: [JSONV] = []
                ws()
                if i < u.count, u[i] == 93 { i += 1; return .arr(a) }
                while true {
                    a.append(try value())
                    ws()
                    guard i < u.count else { throw ParseError.bad(i) }
                    if u[i] == 44 { i += 1; continue }
                    if u[i] == 93 { i += 1; return .arr(a) }
                    throw ParseError.bad(i)
                }
            case 34:
                i += 1
                var bytes: [UInt8] = []
                var units: [UInt16] = []
                func flush() { if !units.isEmpty { bytes += Array(String(decoding: units, as: UTF16.self).utf8); units = [] } }
                while i < u.count, u[i] != 34 {
                    if u[i] == 92 {
                        i += 1
                        guard i < u.count else { throw ParseError.bad(i) }
                        let c = u[i]
                        if c == 117 {
                            guard i + 4 < u.count, let v = UInt16(String(decoding: u[(i + 1)...(i + 4)], as: UTF8.self), radix: 16) else { throw ParseError.bad(i) }
                            units.append(v); i += 5; continue
                        }
                        flush()
                        switch c {
                        case 98: bytes.append(8)
                        case 102: bytes.append(12)
                        case 110: bytes.append(10)
                        case 114: bytes.append(13)
                        case 116: bytes.append(9)
                        default: bytes.append(c)
                        }
                        i += 1
                    } else { flush(); bytes.append(u[i]); i += 1 }
                }
                flush()
                guard i < u.count else { throw ParseError.bad(i) }
                i += 1
                return .str(String(decoding: bytes, as: UTF8.self))
            default:
                if lit("true") { return .bool(true) }
                if lit("false") { return .bool(false) }
                if lit("null") { return .null }
                let s = i
                while i < u.count, (u[i] >= 48 && u[i] <= 57) || u[i] == 45 || u[i] == 43 || u[i] == 46 || u[i] == 101 || u[i] == 69 { i += 1 }
                guard i > s, let n = Double(String(decoding: u[s..<i], as: UTF8.self)) else { throw ParseError.bad(i) }
                return .num(n)
            }
        }
    }
}
