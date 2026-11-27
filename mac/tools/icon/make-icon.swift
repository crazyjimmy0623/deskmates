// 小騎士的頭做成 app 圖示：swift tools/icon/make-icon.swift → tools/icon/AppIcon.icns（build.sh 會放進 app）
// 頭照數字地下城最原始的小騎士（白盔、偏右的黑 T 面罩），深色圓角底，跟系統圖示一樣的大小比例
import AppKit

let art = [             // 數字地下城小騎士的頭，照原圖一格一格（原圖每格 3 像素）
    "WWWWWWWW",
    "WWWWWWWW",
    "WWKKKKKW",
    "WWWWKWWW",
    "WWWWKWWW",
    "WWWWKWWW",
    "WWWWKWWW",
]
let colors: [Character: NSColor] = [
    "W": NSColor(srgbRed: 1, green: 0.996, blue: 1, alpha: 1),
    "K": NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1),
]

func render(_ size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(size) / 1024
    // 系統圖示格：1024 裡 824 的圓角方塊，置中
    let box = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let path = NSBezierPath(roundedRect: box, xRadius: 185 * s, yRadius: 185 * s)
    NSGradient(starting: NSColor(srgbRed: 0.20, green: 0.21, blue: 0.27, alpha: 1),
               ending: NSColor(srgbRed: 0.07, green: 0.07, blue: 0.10, alpha: 1))!.draw(in: path, angle: -90)
    NSGraphicsContext.current?.imageInterpolation = .none
    let cell = CGFloat(Int(520 * s / CGFloat(art[0].count)))
    let w = cell * CGFloat(art[0].count), h = cell * CGFloat(art.count)
    let ox = ((CGFloat(size) - w) / 2).rounded(), oy = ((CGFloat(size) - h) / 2 + 10 * s).rounded()
    // 腳下一點影子
    NSColor(white: 0, alpha: 0.35).setFill()
    NSBezierPath(ovalIn: NSRect(x: ox + w * 0.12, y: oy - cell * 1.1, width: w * 0.76, height: cell * 1.2)).fill()
    for (r, line) in art.enumerated() {
        for (c, ch) in line.enumerated() {
            guard let col = colors[ch] else { continue }
            col.setFill()
            NSRect(x: ox + CGFloat(c) * cell, y: oy + h - CGFloat(r + 1) * cell, width: cell, height: cell).fill()
        }
    }
    NSGraphicsContext.restoreGraphicsState()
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
