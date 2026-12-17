import Foundation

/// Same on-disk format as packFrame and decodeMotion in src/shared/sprites.js.
public struct ImportedMotion {
    public struct Clip {
        public var frames: [[String?]]
        let durations: [Int]
        let once: Bool

        public func index(_ ms: Int) -> Int {
            var t = max(0, ms)
            if !once { t %= durations.reduce(0, +) }
            for (i, n) in durations.enumerated() {
                if t < n { return i }
                t -= n
            }
            return frames.count - 1
        }
    }
    private struct Raw: Decodable {
        struct Frame: Decodable { let px: String, pal: [String], ms: Int }
        let frames: [Frame], mode: String
    }
    public private(set) var clips = [String: Clip]()
    public var front: [String?] { clips["rest"]!.frames[0] }
    public func clip(_ key: String) -> Clip? {
        if key == "rest" && clips[key]?.frames.count == 1 { return nil }
        if let own = clips[key] { return own }
        return ["type","command","read","paint","game"].contains(key) ? clips["work"] : nil
    }
    public init?(_ data: Data) {
        let poses = ["rest","walk","work","type","command","read","paint","game","wait","done","sleep","dance","dangle","throw","fall","rise","jump"]
        guard data.count <= 740000, String(decoding: data, as: UTF8.self).utf16.count <= 185000,
              let raw = try? JSONDecoder().decode([String: Raw].self, from: data) else { return nil }
        let length = Sprites.ART.W * Sprites.ART.H
        var count = 0
        for (key, item) in raw {
            count += item.frames.count
            guard count <= 180, poses.contains(key), !item.frames.isEmpty, ["loop","once","pingpong"].contains(item.mode) else { return nil }
            var frames = [[String?]](), durations = [Int]()
            for f in item.frames {
                guard (1...60000).contains(f.ms), f.pal.count <= length, f.px.utf16.count <= 2 * length,
                      f.pal.allSatisfy({ [7,9].contains($0.utf8.count) && $0.first == "#" && $0.dropFirst().allSatisfy { $0.isASCII && $0.isHexDigit } }) else { return nil }
                var pic = [String?](), run = 0
                for unit in f.px.utf16 {
                    let u = Int(unit)
                    if (48...57).contains(u) {
                        run = run * 10 + u - 48
                        guard run > 0, run <= length else { return nil }
                        continue
                    }
                    guard (u == 46 || f.pal.indices.contains(u - 65)), pic.count + max(1, run) <= length else { return nil }
                    pic.append(contentsOf: repeatElement(u == 46 ? nil : f.pal[u - 65], count: max(1, run)))
                    run = 0
                }
                guard run == 0, pic.count == length else { return nil }
                frames.append(pic)
                durations.append(f.ms)
            }
            if item.mode == "pingpong" {
                frames += frames.dropFirst().dropLast().reversed()
                durations += durations.dropFirst().dropLast().reversed()
            }
            clips[key] = Clip(frames: frames, durations: durations, once: item.mode == "once")
        }
        guard clips["rest"]?.frames.first?.contains(where: { $0 != nil }) == true else { return nil }
    }
}

extension Sprites {
    public static func imported(_ skin: String) -> ImportedMotion? {
        lock.lock(); defer { lock.unlock() }
        return drawn[skin]?.motion
    }
}
