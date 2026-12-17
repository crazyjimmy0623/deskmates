// App 圖示：豆豆眼小人從筆電後面探頭、手放在鍵盤上，白底。swift tools/icon/make-icon.swift → tools/icon/AppIcon.icns（build.sh 會放進 app）
// 整張都是像素畫（連圓角都是一階一階的）：src/art/icon 的 tile-32.png（白底）疊 person-32.png（小人），
// 16 像素用簡化的 16x16 那兩張。每個尺寸都用整數倍放大、置中，不會糊。Windows 的 src/main/icon.js 讀同樣的圖（只用小人）。
import AppKit

let here = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let artDir = here.appendingPathComponent("../../../src/art/icon").standardized

/// 一張圖的像素（RGBA，沒預乘）、邊長
func pixels(_ name: String) -> (px: [UInt8], n: Int) {
    let rep = NSBitmapImageRep(data: try! Data(contentsOf: artDir.appendingPathComponent(name)))!
    let n = rep.pixelsWide
    var px = [UInt8](repeating: 0, count: n * n * 4)
    for y in 0..<n { for x in 0..<n {
        var p = [Int](repeating: 0, count: 4)
        rep.getPixel(&p, atX: x, y: y)
        if p[3] == 0 { continue }
        for k in 0..<4 { px[(y * n + x) * 4 + k] = UInt8(p[k]) }
    } }
    return (px, n)
}
let art = [32: [pixels("tile-32.png"), pixels("person-32.png")], 16: [pixels("tile-16.png"), pixels("person-16.png")]]

func render(_ size: Int) -> Data {
    let layers = art[size >= 32 ? 32 : 16]!
    let n = layers[0].n, k = max(1, size / n), o = (size - n * k) / 2
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: size * 4, bitsPerPixel: 32)!
    let p = rep.bitmapData!
    memset(p, 0, size * size * 4)
    for layer in layers {
        for r in 0..<n {
            for c in 0..<n {
                let s = (r * n + c) * 4
                if layer.px[s + 3] == 0 { continue }
                for y in (o + r * k)..<(o + (r + 1) * k) {
                    for x in (o + c * k)..<(o + (c + 1) * k) {
                        let i = (y * size + x) * 4
                        p[i] = layer.px[s]; p[i + 1] = layer.px[s + 1]; p[i + 2] = layer.px[s + 2]; p[i + 3] = 255
                    }
                }
            }
        }
    }
    return rep.representation(using: .png, properties: [:])!
}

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
