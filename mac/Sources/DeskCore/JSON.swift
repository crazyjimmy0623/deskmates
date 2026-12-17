import Foundation

// The save file as a JSON tree: everything Deskmates wrote survives a load and save, including
// fields this app doesn't know about. Typed access goes through the helpers below.
public enum JSON: Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSON])
    case object([String: JSON])

    public init(any: Any?) {
        switch any {
        case nil, is NSNull: self = .null
        case let n as NSNumber where CFGetTypeID(n) == CFBooleanGetTypeID(): self = .bool(n.boolValue)
        case let n as NSNumber: self = .number(n.doubleValue)
        case let s as String: self = .string(s)
        case let a as [Any]: self = .array(a.map { JSON(any: $0) })
        case let o as [String: Any]: self = .object(o.mapValues { JSON(any: $0) })
        default: self = .null
        }
    }

    public var any: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let b): return b
        case .number(let d): return d == d.rounded() && abs(d) < 1e15 ? Int(d) as Any : d as Any
        case .string(let s): return s
        case .array(let a): return a.map(\.any)
        case .object(let o): return o.mapValues(\.any)
        }
    }

    public static func parse(_ data: Data) throws -> JSON { JSON(any: try JSONSerialization.jsonObject(with: data)) }
    public func data(pretty: Bool = true) throws -> Data {
        try JSONSerialization.data(withJSONObject: any, options: pretty ? [.prettyPrinted, .sortedKeys] : [])
    }

    public subscript(key: String) -> JSON {
        get { if case .object(let o) = self { return o[key] ?? .null }; return .null }
        set {
            var o: [String: JSON]
            if case .object(let cur) = self { o = cur } else { o = [:] }
            o[key] = newValue
            self = .object(o)
        }
    }

    /// Drops a key from an object (JS `delete o.key`).
    public mutating func remove(_ key: String) {
        if case .object(var o) = self { o[key] = nil; self = .object(o) }
    }

    public var string: String? { if case .string(let s) = self { return s }; return nil }
    public var double: Double? { if case .number(let d) = self { return d }; return nil }
    public var int: Int? { double.map { Int($0) } }
    public var bool: Bool? { if case .bool(let b) = self { return b }; return nil }
    public var array: [JSON]? { if case .array(let a) = self { return a }; return nil }
    public var object: [String: JSON]? { if case .object(let o) = self { return o }; return nil }
    public var isNull: Bool { self == .null }

    /// JS truthiness, for code ported from JavaScript.
    public var truthy: Bool {
        switch self {
        case .null: return false
        case .bool(let b): return b
        case .number(let d): return d != 0 && !d.isNaN
        case .string(let s): return !s.isEmpty
        default: return true
        }
    }

    /// Deskmates' mergeDefaults: objects merge key by key, arrays and values are taken as they are,
    /// a missing value (nil, JS undefined) falls back to the default; an explicit null stays null.
    public static func merge(_ defaults: JSON, _ value: JSON?) -> JSON {
        switch defaults {
        case .array:
            if case .array = value { return value! }
            return defaults
        case .object(let d):
            var out: [String: JSON] = value?.object ?? [:]
            for (k, v) in d { out[k] = merge(v, out[k]) }
            return .object(out)
        default:
            return value ?? defaults
        }
    }
}
