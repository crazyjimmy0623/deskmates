// App 圖示：豆豆眼小人從筆電後面探頭、手放在鍵盤上，白底。swift tools/icon/make-icon.swift → tools/icon/AppIcon.icns（build.sh 會放進 app）
// 整張都是像素畫（連圓角都是一階一階的）：32x32 一張，16 像素用簡化的 16x16。每個尺寸都用整數倍放大、置中，不會糊。
// 圖和顏色跟 Windows 的 src/main/icon.js 一模一樣，改一邊另一邊要跟著改。
import AppKit

let art32 = [
    "................................",
    "................................",
    "......rrrrrrrrrrrrrrrrrrrr......",
    "....rraaaaaaaaaaaaaaaaaaaarr....",
    "...raaaaaaaaaaaaaaaaaaaaaaaar...",
    "...rbbbbbbbbbbbbbbbbbbbbbbbbr...",
    "..rbbbbbbbbbbbbbbbbbbbbbbbbbbr..",
    "..rbbbbbbbbbbbbbbbbbbbbbbbbbbr..",
    "..rbbbbbbbXXXXXXXXXXXXbbbbbbbr..",
    "..rbbbbbbXHHHHHHHHHHHHXbbbbbbr..",
    "..rbbbbbXHHhhHHHHHHHHHHXbbbbbr..",
    "..rbbbbXHHhHHHHHHHHHHHHHXbbbbr..",
    "..rbbbbXHHHHHHHSSSSHHHHHXbbbbr..",
    "..rbbbbXHHSSSSSSSSSSSSHHXbbbbr..",
    "..rbbbbXHSSSSSSSSSSSSSSHXbbbbr..",
    "..rbbbbYSSSSSSSSSSSSSSSSYbbbbr..",
    "..rbbbbYSSESSSSSSSSSSESSYbbbbr..",
    "..rbbbbYSBBSSSSSSSSSSBBSYbbbbr..",
    "..rbbbbbYSSSSSSSSSSSSSSYbbbbbr..",
    "..rbbbbbbYZZZZZZZZZZZZYbbbbbbr..",
    "..rbbbbbbbZGGGGGGGGGGZbbbbbbbr..",
    "..rbbbbbbbZGGGGggGGGGZbbbbbbbr..",
    "..rbbbbbYYZGGGGggGGGGZYYbbbbbr..",
    "..rbbbbYSSZGGGGGGGGGGZSSYbbbbr..",
    "..rbbbVYSSZGGGGGGGGGGZSSYVbbbr..",
    "..rbbVKKKKKKKKKKKKKKKKKKKKVbbr..",
    "...rccVVVVVVVVVVVVVVVVVVVVccr...",
    "...rccccccccccccccccccccccccr...",
    "....rrccccccccccccccccccccrr....",
    "......rrrrrrrrrrrrrrrrrrrr......",
    "................................",
    "................................",
]
let art16 = [
    "................",
    "..rrrrrrrrrrrr..",
    ".raaaaaaaaaaaar.",
    ".rbbbbbbbbbbbbr.",
    ".rbbXXXXXXXXbbr.",
    ".rbXHHHHHHHHXbr.",
    ".rbXHSSSSSSHXbr.",
    ".rbYSESSSSESYbr.",
    ".rbYBSSSSSSBYbr.",
    ".rbbZZZZZZZZbbr.",
    ".rbYSZGggGZSYbr.",
    ".rVKKKKKKKKKKVr.",
    ".rcVVVVVVVVVVcr.",
    ".rccccccccccccr.",
    "..rrrrrrrrrrrr..",
    "................",
]
let colors: [Character: (UInt8, UInt8, UInt8)] = [
    "a": (255, 255, 255),
    "b": (247, 245, 240),
    "c": (233, 228, 218),
    "r": (207, 200, 187),
    "E": (43, 34, 51),
    "X": (31, 20, 13),
    "Y": (196, 138, 100),
    "Z": (144, 150, 166),
    "V": (78, 82, 94),
    "H": (58, 42, 32),
    "h": (106, 80, 64),
    "S": (246, 207, 166),
    "B": (245, 163, 163),
    "G": (212, 215, 224),
    "g": (255, 255, 255),
    "K": (138, 143, 156),
]

func render(_ size: Int) -> Data {
    let art = size >= 32 ? art32 : art16
    let n = art.count, k = max(1, size / n), o = (size - n * k) / 2
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: size * 4, bitsPerPixel: 32)!
    let p = rep.bitmapData!
    memset(p, 0, size * size * 4)
    for (r, line) in art.enumerated() {
        for (c, ch) in line.enumerated() {
            guard let (cr, cg, cb) = colors[ch] else { continue }
            for y in (o + r * k)..<(o + (r + 1) * k) {
                for x in (o + c * k)..<(o + (c + 1) * k) {
                    let i = (y * size + x) * 4
                    p[i] = cr; p[i + 1] = cg; p[i + 2] = cb; p[i + 3] = 255
                }
            }
        }
    }
    return rep.representation(using: .png, properties: [:])!
}

let here = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let set = here.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try! FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for p in [16, 32, 128, 256, 512] {
    try! render(p).write(to: set.appendingPathComponent("icon_\(p)x\(p).png"))
    try! render(p * 2).write(to: set.appendingPathComponent("icon_\(p)x\(p)@2x.png"))
}
let t = Process()
t.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
t.arguments = ["-c", "icns", set.path, "-o", here.appendingPathComponent("AppIcon.icns").path]
try! t.run(); t.waitUntilExit()
try? FileManager.default.removeItem(at: set)
print("→ \(here.appendingPathComponent("AppIcon.icns").path)")
