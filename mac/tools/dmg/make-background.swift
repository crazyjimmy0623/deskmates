// DMG 視窗的背景：左邊放 app、右邊放「應用程式」，中間一支箭頭；下面正中間是動畫教學那個檔案
// （Install Guide.html，make-dmg.sh 放的），不印字。
// swift tools/dmg/make-background.swift → tools/dmg/background.tiff（1x＋2x 合在一張）和 guide-icon.png
// 圖示的位置寫在 make-dmg.sh（APP_POS、APPS_POS、GUIDE_POS），兩邊要對得上：視窗 660×440，
// 圖示中心在 (170,150)、(490,150) 和教學的 (330,330)。
// 顏色照官網：暖白底、黑色膠囊、字用深灰。
import AppKit

let W: CGFloat = 660, H: CGFloat = 440
let bg = NSColor(srgbRed: 0xf3 / 255, green: 0xee / 255, blue: 0xe5 / 255, alpha: 1)
let ink = NSColor(srgbRed: 0x1d / 255, green: 0x1b / 255, blue: 0x18 / 255, alpha: 1)

func render(scale: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * scale), pixelsHigh: Int(H * scale),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: W, height: H)   // 點的大小不變，2x 那張才會被當成 Retina 用
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    // 下面用「從上往下」的座標比較好對 Finder 的圖示位置
    ctx.cgContext.translateBy(x: 0, y: H)
    ctx.cgContext.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx.cgContext, flipped: true)

    bg.setFill()
    NSRect(x: 0, y: 0, width: W, height: H).fill()

    // 箭頭：兩個圖示中間，一條圓頭的線加箭頭
    ink.setStroke()
    let arrow = NSBezierPath()
    arrow.lineWidth = 3
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.move(to: CGPoint(x: 268, y: 150))
    arrow.line(to: CGPoint(x: 390, y: 150))
    arrow.move(to: CGPoint(x: 378, y: 140))
    arrow.line(to: CGPoint(x: 391, y: 150))
    arrow.line(to: CGPoint(x: 378, y: 160))
    arrow.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

// 教學檔案的圖示：黑色圓角方塊（島的顏色）中間一個播放鍵，make-dmg.sh 貼到那個 .html 上
func guideIcon() -> NSBitmapImageRep {
    let S: CGFloat = 512
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor.black.setFill()
    NSBezierPath(roundedRect: NSRect(x: 48, y: 48, width: S - 96, height: S - 96), xRadius: 92, yRadius: 92).fill()
    NSColor(srgbRed: 0xfb / 255, green: 0xb9 / 255, blue: 0x54 / 255, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: 146, y: 146, width: 220, height: 220)).fill()
    NSColor.black.setFill()
    let play = NSBezierPath()
    play.move(to: CGPoint(x: 226, y: 206)); play.line(to: CGPoint(x: 226, y: 306)); play.line(to: CGPoint(x: 312, y: 256)); play.close()
    play.fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let dir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
try! guideIcon().representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent("guide-icon.png"))
let reps = [render(scale: 1), render(scale: 2)]
let tiff = NSBitmapImageRep.tiffRepresentationOfImageReps(in: reps, using: .lzw, factor: 0)!
let out = dir.appendingPathComponent("background.tiff")
try! tiff.write(to: out)
// 預覽用：2x 那張存成 png，方便看（不用 commit）
try! reps[1].representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent("background-preview.png"))
print("完成：\(out.path)")
