import AppKit
import CoreMedia
import Foundation
import ScreenCaptureKit

// 只錄一個視窗（整個視窗的框，不管裡面畫到哪）：rec <視窗編號> <秒> <out.mov> [fps] [倍率]
// 每一格原樣丟給 ffmpeg；視窗透明的地方是黑的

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
guard args.count >= 4, let id = UInt32(args[1]), let secs = Double(args[2]) else {
    FileHandle.standardError.write(Data("rec <window id> <seconds> <out.mov> [fps] [scale]\n".utf8)); exit(2)
}
let out = args[3]
let fps = args.count > 4 ? Int(args[4]) ?? 25 : 25
let scale = args.count > 5 ? Int(args[5]) ?? 2 : 2

Task {
    do {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let win = content.windows.first(where: { $0.windowID == id }) else {
            FileHandle.standardError.write(Data("no such window\n".utf8)); exit(3)
        }
        let w = Int(win.frame.width) * scale, h = Int(win.frame.height) * scale
        let cfg = SCStreamConfiguration()
        cfg.width = w
        cfg.height = h
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps * 2))
        cfg.pixelFormat = kCVPixelFormatType_32BGRA
        cfg.showsCursor = false
        cfg.backgroundColor = .clear
        cfg.ignoreShadowsSingleWindow = true
        let rec = Rec(w: w, h: h)
        let stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: win), configuration: cfg, delegate: nil)
        try stream.addStreamOutput(rec, type: .screen, sampleHandlerQueue: DispatchQueue(label: "rec"))

        let ff = Process()
        ff.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
        ff.arguments = ["-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "\(w)x\(h)", "-r", "\(fps)", "-i", "-",
                        "-c:v", "utvideo", "-pix_fmt", "gbrap", out]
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
