import AppKit
import CoreMedia
import Foundation
import ScreenCaptureKit

// 連桌布一起錄（液態玻璃要有底下的桌布才看得到）：只合成 Deskmates 自己的視窗——島、桌布，別的 app、選單列、桌面圖示都不會進來
// rec <秒> <out.mp4> [fps] [倍率] [x,y,w,h]   框是島那個螢幕左上角算起的點；不給＝整個螢幕

final class Rec: NSObject, SCStreamOutput {
    let w: Int, h: Int
    private var latest: Data?
    private let lock = NSLock()
    init(w: Int, h: Int) { self.w = w; self.h = h }

    func stream(_ s: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let pb = sb.imageBuffer else { return }
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        let bw = CVPixelBufferGetWidth(pb), bh = CVPixelBufferGetHeight(pb), bpr = CVPixelBufferGetBytesPerRow(pb)
        guard bw == w, bh == h, let base = CVPixelBufferGetBaseAddress(pb) else { return }
        var d = Data(capacity: w * h * 4)
        for y in 0..<h { d.append(base.advanced(by: y * bpr).assumingMemoryBound(to: UInt8.self), count: w * 4) }
        lock.lock(); latest = d; lock.unlock()
    }

    func frame() -> Data? { lock.lock(); defer { lock.unlock() }; return latest }
}

_ = NSApplication.shared
let args = CommandLine.arguments
guard args.count >= 3, let secs = Double(args[1]) else {
    FileHandle.standardError.write(Data("rec <seconds> <out.mp4> [fps] [scale] [x,y,w,h]\n".utf8)); exit(2)
}
let out = args[2]
let fps = args.count > 3 ? Int(args[3]) ?? 25 : 25
let scale = args.count > 4 ? Double(args[4]) ?? 2 : 2
let box = args.count > 5 ? args[5].split(separator: ",").compactMap { Double($0) } : []

Task {
    do {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let app = content.applications.first(where: { $0.applicationName == "Deskmates" }),
              let panel = content.windows.first(where: { $0.owningApplication?.processID == app.processID && Int($0.frame.height) == 480 && $0.frame.width >= 1080 }),
              let display = content.displays.first(where: { $0.frame.contains(CGPoint(x: panel.frame.midX, y: panel.frame.midY)) }) else {
            FileHandle.standardError.write(Data("no island\n".utf8)); exit(3)
        }
        let r = box.count == 4 ? CGRect(x: box[0], y: box[1], width: box[2], height: box[3]) : CGRect(origin: .zero, size: display.frame.size)
        let w = Int(r.width * scale) / 2 * 2, h = Int(r.height * scale) / 2 * 2
        let cfg = SCStreamConfiguration()
        cfg.sourceRect = r
        cfg.width = w
        cfg.height = h
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps * 2))
        cfg.pixelFormat = kCVPixelFormatType_32BGRA
        cfg.colorSpaceName = CGColorSpace.sRGB
        cfg.showsCursor = false
        let rec = Rec(w: w, h: h)
        let stream = SCStream(filter: SCContentFilter(display: display, including: [app], exceptingWindows: []), configuration: cfg, delegate: nil)
        try stream.addStreamOutput(rec, type: .screen, sampleHandlerQueue: DispatchQueue(label: "rec"))

        let ff = Process()
        ff.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
        ff.arguments = ["-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "\(w)x\(h)", "-r", "\(fps)", "-i", "-",
                        "-c:v", "libx264", "-preset", "ultrafast", "-crf", "8", "-pix_fmt", "yuv444p", out]
        let pipe = Pipe()
        ff.standardInput = pipe
        try ff.run()

        try await stream.startCapture()
        let start = Date()
        var n = 0, missed = 0
        while true {
            let due = start.addingTimeInterval(Double(n) / Double(fps))
            let wait = due.timeIntervalSinceNow
            if wait > 0 { try await Task.sleep(nanoseconds: UInt64(wait * 1e9)) }
            if Date().timeIntervalSince(start) >= secs { break }
            if let f = rec.frame() { pipe.fileHandleForWriting.write(f) } else { missed += 1; pipe.fileHandleForWriting.write(Data(count: w * h * 4)) }
            n += 1
        }
        try await stream.stopCapture()
        try pipe.fileHandleForWriting.close()
        ff.waitUntilExit()
        print("frames \(n) empty \(missed) size \(w)x\(h) took \(String(format: "%.1f", Date().timeIntervalSince(start)))s")
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("error: \(error)\n".utf8)); exit(1)
    }
}
dispatchMain()
