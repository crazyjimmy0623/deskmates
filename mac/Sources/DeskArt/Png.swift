import Foundation
import Compression

/// src/shared/png.js: PNG files into RGBA pixels (8-bit colour, palette and grey at any depth, every
/// filter, no interlacing), step for step, so both sides get the same bytes. Inflating is the
/// system's (DEFLATE gives one answer whoever unpacks it).
public struct PngImage {
    public let w: Int, h: Int
    /// RGBA, 4 bytes a pixel, not premultiplied.
    public let data: [UInt8]
}

public enum Png {
    public struct Failure: Error, CustomStringConvertible { public let description: String }

    static func inflate(_ src: [UInt8], _ size: Int) throws -> [UInt8] {
        guard !src.isEmpty, size > 0 else { throw Failure(description: "png: the picture data ends early") }
        var out = [UInt8](repeating: 0, count: size)
        let n = out.withUnsafeMutableBufferPointer { o in
            src.withUnsafeBufferPointer { s in compression_decode_buffer(o.baseAddress!, size, s.baseAddress!, s.count, nil, COMPRESSION_ZLIB) }
        }
        guard n == size else { throw Failure(description: "png: the picture data ends early") }
        return out
    }

    public static func decode(_ b: [UInt8]) throws -> PngImage {
        let sig: [UInt8] = [137, 80, 78, 71, 13, 10, 26, 10]
        guard b.count > 8, Array(b[0..<8]) == sig else { throw Failure(description: "png: not a PNG file") }
        func u32(_ i: Int) -> Int { Int(b[i]) << 24 | Int(b[i + 1]) << 16 | Int(b[i + 2]) << 8 | Int(b[i + 3]) }
        var p = 8, w = 0, h = 0, depth = 0, type = -1, interlace = 0
        var pal: [UInt8]? = nil, trns: [UInt8]? = nil
        var z: [UInt8] = []
        chunks: while p + 8 <= b.count {
            let len = u32(p)
            let name = String(decoding: b[(p + 4)..<(p + 8)], as: UTF8.self)
            let d = Array(b[min(b.count, p + 8)..<min(b.count, p + 8 + len)])
            switch name {
            case "IHDR":
                guard d.count >= 13 else { throw Failure(description: "png: bad header") }
                w = u32(p + 8); h = u32(p + 12); depth = Int(d[8]); type = Int(d[9]); interlace = Int(d[12])
            case "PLTE": pal = d
            case "tRNS": trns = d
            case "IDAT": z += d
            case "IEND": break chunks
            default: break
            }
            p += 12 + len
        }
        let channels: [Int: Int] = [0: 1, 2: 3, 3: 1, 4: 2, 6: 4]
        guard let ch = channels[type], w > 0, h > 0 else { throw Failure(description: "png: unknown colour type") }
        guard interlace == 0 else { throw Failure(description: "png: interlaced pictures are not supported") }
        guard depth == 8 || ((type == 0 || type == 3) && (depth == 1 || depth == 2 || depth == 4)) else {
            throw Failure(description: "png: \(depth)-bit pictures are not supported")
        }
        if type == 3 && pal == nil { throw Failure(description: "png: palette missing") }
        let bitsPP = ch * depth
        let stride = (w * bitsPP + 7) / 8
        let bpp = max(1, bitsPP >> 3)
        guard z.count > 2 else { throw Failure(description: "png: the picture data ends early") }
        let raw = try inflate(Array(z[2...]), h * (stride + 1))
        // Undo each row's filter.
        var px = [UInt8](repeating: 0, count: h * stride)
        for y in 0..<h {
            let f = raw[y * (stride + 1)]
            let src = y * (stride + 1) + 1
            let row = y * stride
            for x in 0..<stride {
                let a = x >= bpp ? Int(px[row + x - bpp]) : 0
                let u = y > 0 ? Int(px[row - stride + x]) : 0
                let c = y > 0 && x >= bpp ? Int(px[row - stride + x - bpp]) : 0
                var v = Int(raw[src + x])
                switch f {
                case 0: break
                case 1: v += a
                case 2: v += u
                case 3: v += (a + u) >> 1
                case 4:
                    let q = a + u - c
                    let pa = abs(q - a), pb = abs(q - u), pc = abs(q - c)
                    v += pa <= pb && pa <= pc ? a : pb <= pc ? u : c
                default: throw Failure(description: "png: bad filter")
                }
                px[row + x] = UInt8(v & 255)
            }
        }
        // Into RGBA.
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let maxv = (1 << depth) - 1
        func sample(_ row: Int, _ x: Int) -> Int {
            depth == 8 ? Int(px[row + x]) : (Int(px[row + ((x * depth) >> 3)]) >> (8 - depth - ((x * depth) & 7))) & maxv
        }
        func t16(_ k: Int) -> Int { guard let t = trns, t.count >= 2 * k + 2 else { return -1 }; return Int(t[2 * k]) << 8 | Int(t[2 * k + 1]) }
        for y in 0..<h {
            let row = y * stride
            for x in 0..<w {
                let o = (y * w + x) * 4
                switch type {
                case 6:
                    let i = row + x * 4
                    data[o] = px[i]; data[o + 1] = px[i + 1]; data[o + 2] = px[i + 2]; data[o + 3] = px[i + 3]
                case 2:
                    let i = row + x * 3
                    data[o] = px[i]; data[o + 1] = px[i + 1]; data[o + 2] = px[i + 2]
                    let key = (trns?.count ?? 0) >= 6 && Int(px[i]) == t16(0) && Int(px[i + 1]) == t16(1) && Int(px[i + 2]) == t16(2)
                    data[o + 3] = key ? 0 : 255
                case 3:
                    let k = sample(row, x)
                    guard let pal, k * 3 + 2 < pal.count else { throw Failure(description: "png: colour outside the palette") }
                    data[o] = pal[k * 3]; data[o + 1] = pal[k * 3 + 1]; data[o + 2] = pal[k * 3 + 2]
                    if let t = trns, k < t.count { data[o + 3] = t[k] } else { data[o + 3] = 255 }
                case 4:
                    let i = row + x * 2
                    data[o] = px[i]; data[o + 1] = px[i]; data[o + 2] = px[i]
                    data[o + 3] = px[i + 1]
                default:
                    let v = sample(row, x)
                    let g = UInt8(depth == 8 ? v : (v * 255) / maxv)
                    data[o] = g; data[o + 1] = g; data[o + 2] = g
                    data[o + 3] = (trns?.count ?? 0) >= 2 && v == t16(0) ? 0 : 255
                }
            }
        }
        return PngImage(w: w, h: h, data: data)
    }
}
