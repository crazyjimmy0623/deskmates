import AppKit
import CryptoKit
import AVFoundation
import CoreImage
import CoreML
import ImageIO
import UniformTypeIdentifiers

// 桌布分頁的「＋」和拖影片進來：影片複製進 ~/.deskmates/wallpaper，換上去，再在背景做深度圖（滑鼠視差用）。
// 深度圖：抽 9 張平均分佈的畫面取中位數（粒子、雪會動，中位數去掉）→ Depth Anything V2 Small（Core ML，第一次用時下載約 50MB）
// → 近白遠黑、近的往外撐一點再模糊，跟 tools/wallpaper/make_depth.py 同一套。

final class WallpaperImport: ObservableObject {
    static let shared = WallpaperImport()
    @Published private(set) var status: String?     // 正在做什麼；nil＝閒著
    @Published private(set) var error: String?
    @Published private(set) var steamQR: [[Bool]]?  // Wallpaper Engine 登入用的 QR 碼（WallpaperEngine.swift）；有就蓋掉小圖那排

    private let work = DispatchQueue(label: "com.crazyjimmy0623.deskmates.import", qos: .userInitiated)
    private var pending = 0   // 還沒做完的影片數（只在主執行緒動）
    private var dir: URL { Art.dir.appendingPathComponent("wallpaper") }
    private static let videoExts: Set<String> = ["mp4", "mov", "m4v"]

    static func isVideo(_ url: URL) -> Bool { videoExts.contains(url.pathExtension.lowercased()) }

    func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie]
        panel.allowsMultipleSelection = true
        panel.message = L("選影片當桌布（會複製一份，自動做滑鼠視差）", "Pick videos for wallpapers (copied in, mouse parallax made automatically)")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        add(panel.urls)
    }

    func add(_ urls: [URL]) {
        let videos = urls.filter(Self.isVideo)
        guard !videos.isEmpty else { return }
        error = nil
        pending += videos.count
        var selected = false   // 換上第一支成功複製進來的（只在主執行緒動）
        for src in videos {
            work.async { [self] in
                defer { DispatchQueue.main.async { self.pending -= 1; if self.pending == 0 { self.status = nil } } }
                set(L("複製中…", "Copying…"))
                guard let dst = copyIn(src) else { fail(L("複製不了 \(src.lastPathComponent)", "Couldn't copy \(src.lastPathComponent)")); return }
                DispatchQueue.main.async {
                    let lib = WallpaperLibrary.shared
                    lib.refresh()
                    if !selected, let item = lib.items.first(where: { $0.id == dst.path }) { selected = true; lib.select(item) }
                }
                set(L("做深度圖…", "Making depth map…"))
                do {
                    try makeDepth(dst)
                    DispatchQueue.main.async {
                        let lib = WallpaperLibrary.shared   // 正在用這張：重換一次，視差就出來
                        if lib.current == dst.path, let item = lib.items.first(where: { $0.id == dst.path }) { lib.select(item) }
                    }
                } catch {
                    fail(L("影片放好了，但深度圖沒做成：", "Video added, but the depth map failed: ") + error.localizedDescription)
                }
            }
        }
    }

    func set(_ s: String?) { DispatchQueue.main.async { self.status = s } }
    func fail(_ e: String) { DispatchQueue.main.async { self.error = e } }
    func setQR(_ q: [[Bool]]?) { DispatchQueue.main.async { self.steamQR = q } }
    func clearError() { DispatchQueue.main.async { self.error = nil } }

    /// 桌布資料夾裡還沒被用掉的名字（深度圖照檔名配對：同名的 mp4／mov 也要分開）
    func freeName(_ base: String) -> String {
        let fm = FileManager.default
        let taken = { (b: String) in ["mp4", "mov", "m4v", "depth.png"].contains { fm.fileExists(atPath: self.dir.appendingPathComponent("\(b).\($0)").path) } }
        var name = base, n = 2
        while taken(name) { name = "\(base) \(n)"; n += 1 }
        return name
    }

    private func copyIn(_ src: URL) -> URL? {
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        if src.deletingLastPathComponent().standardizedFileURL == dir.standardizedFileURL { return src }   // 本來就在裡面
        let ext = src.pathExtension.lowercased()
        let dst = dir.appendingPathComponent("\(freeName(src.deletingPathExtension().lastPathComponent)).\(ext)")
        return (try? fm.copyItem(at: src, to: dst)) != nil ? dst : nil
    }

    // MARK: - 深度圖

    private static let mw = 518, mh = 392            // 模型吃的大小
    private static let ow = 1920, oh = 1080          // 存出去的大小（跟 make_depth.py 一樣）
    private let ci = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
    private var model: MLModel?

    struct Fail: LocalizedError { let errorDescription: String? }

    func makeDepth(_ video: URL) throws {
        let still = try medianStill(video)
        let m = try loadModel()
        guard let input = Self.pixelBuffer(still) else { throw Fail(errorDescription: "pixel buffer") }
        let out = try m.prediction(from: MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: input)]))
        guard let depthBuf = out.featureValue(for: "depth")?.imageBufferValue else { throw Fail(errorDescription: L("模型沒有輸出", "no model output")) }

        // 讀成浮點灰階 → 1%～99.5% 拉到 0～1
        var d = [Float](repeating: 0, count: Self.mw * Self.mh)
        let img = CIImage(cvPixelBuffer: depthBuf)
        let sx = CGFloat(Self.mw) / img.extent.width, sy = CGFloat(Self.mh) / img.extent.height
        let fitted = img.transformed(by: CGAffineTransform(scaleX: sx, y: sy))
        d.withUnsafeMutableBytes {
            ci.render(fitted, toBitmap: $0.baseAddress!, rowBytes: Self.mw * 4, bounds: CGRect(x: 0, y: 0, width: Self.mw, height: Self.mh), format: .Rf, colorSpace: nil)
        }
        let sorted = d.sorted()
        let lo = sorted[Int(Float(sorted.count - 1) * 0.01)], hi = sorted[Int(Float(sorted.count - 1) * 0.995)]
        let span = max(hi - lo, 1e-6)
        for i in d.indices { d[i] = min(max((d[i] - lo) / span, 0), 1) }

        // 放大到 1920×1080 → 近的往外撐 → 模糊 → 8 位元灰階 PNG
        let data = d.withUnsafeBytes { Data($0) }
        var big = CIImage(bitmapData: data, bytesPerRow: Self.mw * 4, size: CGSize(width: Self.mw, height: Self.mh), format: .Rf, colorSpace: nil)
            .transformed(by: CGAffineTransform(scaleX: CGFloat(Self.ow) / CGFloat(Self.mw), y: CGFloat(Self.oh) / CGFloat(Self.mh)))
        big = big.clampedToExtent()
            .applyingFilter("CIMorphologyMaximum", parameters: ["inputRadius": 9])
            .applyingFilter("CIGaussianBlur", parameters: ["inputRadius": 5])
        let rect = CGRect(x: 0, y: 0, width: Self.ow, height: Self.oh)
        var px = [UInt8](repeating: 0, count: Self.ow * Self.oh)
        px.withUnsafeMutableBytes {
            ci.render(big.cropped(to: rect), toBitmap: $0.baseAddress!, rowBytes: Self.ow, bounds: rect, format: .R8, colorSpace: nil)
        }
        guard let provider = CGDataProvider(data: Data(px) as CFData),
              let cg = CGImage(width: Self.ow, height: Self.oh, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: Self.ow,
                               space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { throw Fail(errorDescription: "png") }
        let dst = video.deletingPathExtension().appendingPathExtension("depth.png")
        let tmp = dst.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).depth.png")
        guard let dest = CGImageDestinationCreateWithURL(tmp as CFURL, UTType.png.identifier as CFString, 1, nil) else { throw Fail(errorDescription: "png") }
        CGImageDestinationAddImage(dest, cg, nil)
        guard CGImageDestinationFinalize(dest) else { throw Fail(errorDescription: "png") }
        let fm = FileManager.default
        if fm.fileExists(atPath: dst.path) { _ = try fm.replaceItemAt(dst, withItemAt: tmp) } else { try fm.moveItem(at: tmp, to: dst) }
    }

    /// 9 張平均分佈的畫面縮成模型大小，每個像素取中位數（RGBA）
    private func medianStill(_ video: URL) throws -> [UInt8] {
        let asset = AVURLAsset(url: video)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        let sem = DispatchSemaphore(value: 0)
        var dur = 0.0
        Task { dur = (try? await asset.load(.duration).seconds) ?? 0; sem.signal() }
        sem.wait()
        guard dur.isFinite, dur > 0 else { throw Fail(errorDescription: L("讀不到影片", "can't read the video")) }
        let n = 9, count = Self.mw * Self.mh * 4
        let tol = CMTime(seconds: dur / Double(n * 4), preferredTimescale: 600)   // 不要整段貼到同一張關鍵影格
        gen.requestedTimeToleranceBefore = tol
        gen.requestedTimeToleranceAfter = tol
        var frames: [[UInt8]] = []
        for i in 0..<n {
            let t = CMTime(seconds: dur * (Double(i) + 0.5) / Double(n), preferredTimescale: 600)
            guard let cg = try? gen.copyCGImage(at: t, actualTime: nil) else { continue }
            var buf = [UInt8](repeating: 0, count: count)
            buf.withUnsafeMutableBytes {
                let ctx = CGContext(data: $0.baseAddress, width: Self.mw, height: Self.mh, bitsPerComponent: 8, bytesPerRow: Self.mw * 4,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
                ctx?.interpolationQuality = .high
                ctx?.draw(cg, in: CGRect(x: 0, y: 0, width: Self.mw, height: Self.mh))
            }
            frames.append(buf)
        }
        guard !frames.isEmpty else { throw Fail(errorDescription: L("抓不到畫面", "couldn't grab frames")) }
        var out = [UInt8](repeating: 255, count: count)
        var v = [UInt8](repeating: 0, count: frames.count)
        for p in 0..<count where p % 4 != 3 {
            for f in frames.indices { v[f] = frames[f][p] }
            v.sort()
            out[p] = v[v.count / 2]
        }
        return out
    }

    private static func pixelBuffer(_ rgba: [UInt8]) -> CVPixelBuffer? {
        var pb: CVPixelBuffer?
        guard CVPixelBufferCreate(nil, mw, mh, kCVPixelFormatType_32BGRA, nil, &pb) == kCVReturnSuccess, let pb else { return nil }
        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        guard let base = CVPixelBufferGetBaseAddress(pb)?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let row = CVPixelBufferGetBytesPerRow(pb)
        for y in 0..<mh {
            for x in 0..<mw {
                let s = (y * mw + x) * 4, d = y * row + x * 4
                base[d] = rgba[s + 2]; base[d + 1] = rgba[s + 1]; base[d + 2] = rgba[s]; base[d + 3] = 255
            }
        }
        return pb
    }

    // MARK: - 模型：~/.deskmates/models，第一次從 Hugging Face（apple/coreml-depth-anything-v2-small）下載再編譯

    private static let modelName = "DepthAnythingV2SmallF16"
    // 釘在同一個版本，每個檔對檢查碼（換版本要一起改）
    private static let remote = "https://huggingface.co/apple/coreml-depth-anything-v2-small/resolve/cfef6f6f2a70783dedc0bfae40cecbc2052285d3/\(modelName).mlpackage/"
    private static let sha256 = [
        "Manifest.json": "2883ae290c48fe916dc5ececac03a7d847fa277165a49ef5652fa1d2b9cb55f7",
        "Data/com.apple.CoreML/model.mlmodel": "44ac97a3efcfd52113183fb2862ff59cd0368e9ec2e30a90a54980dd11407042",
        "Data/com.apple.CoreML/weights/weight.bin": "fa60d9b6a155734f59029ebb882fd54e549bfaee3539c1a9cbd2cbbab64a0fed",
    ]
    private static let files = ["Manifest.json", "Data/com.apple.CoreML/model.mlmodel", "Data/com.apple.CoreML/weights/weight.bin"]

    private func loadModel() throws -> MLModel {
        if let model { return model }
        let fm = FileManager.default
        let models = Art.dir.appendingPathComponent("models")
        try fm.createDirectory(at: models, withIntermediateDirectories: true)
        // app 和 `Deskmates depth` 可能同時第一次下載：用檔案鎖排隊
        let lockFD = open(models.appendingPathComponent(".lock").path, O_CREAT | O_RDWR, 0o644)
        if lockFD >= 0 { flock(lockFD, LOCK_EX) }
        defer { if lockFD >= 0 { flock(lockFD, LOCK_UN); close(lockFD) } }
        let compiled = models.appendingPathComponent("\(Self.modelName).mlmodelc")
        let cfg = MLModelConfiguration()
        cfg.computeUnits = .all
        if fm.fileExists(atPath: compiled.path) {
            if let m = try? MLModel(contentsOf: compiled, configuration: cfg) { model = m; return m }
            try? fm.removeItem(at: compiled)   // 壞掉的：重編
        }
        do {
            let pkg = models.appendingPathComponent("\(Self.modelName).mlpackage")
            // 已經有的也對一次檢查碼（舊版從 main 抓的、被換掉的都重抓）
            if !Self.files.allSatisfy({ (try? Self.fileSHA256(pkg.appendingPathComponent($0))) == Self.sha256[$0] }) {
                set(L("第一次用：下載深度模型（約 50MB）…", "First time: downloading the depth model (~50 MB)…"))
                try download(to: pkg)
            }
            set(L("做深度圖…", "Making depth map…"))
            let tmp = try MLModel.compileModel(at: pkg)
            try? fm.removeItem(at: compiled)
            try fm.moveItem(at: tmp, to: compiled)
        }
        let m = try MLModel(contentsOf: compiled, configuration: cfg)
        model = m
        return m
    }

    private func download(to pkg: URL) throws {
        let fm = FileManager.default
        let part = pkg.appendingPathExtension("part")
        try? fm.removeItem(at: part)
        // 卡住不會一直抓著鎖：60 秒沒收到東西、或 10 分鐘還沒抓完就算失敗
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 60
        cfg.timeoutIntervalForResource = 600
        let session = URLSession(configuration: cfg)
        defer { session.finishTasksAndInvalidate() }
        for f in Self.files {
            guard let url = URL(string: Self.remote + f) else { throw Fail(errorDescription: "url") }
            let dst = part.appendingPathComponent(f)
            try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
            let sem = DispatchSemaphore(value: 0)
            var failure: Error?
            session.downloadTask(with: url) { tmp, resp, err in
                defer { sem.signal() }
                guard let tmp, (resp as? HTTPURLResponse)?.statusCode == 200 else {
                    failure = err ?? Fail(errorDescription: L("下載模型失敗", "model download failed")); return
                }
                guard let h = try? Self.fileSHA256(tmp), h == Self.sha256[f] else {
                    failure = Fail(errorDescription: L("深度模型的檢查碼對不上，沒有裝", "The depth model failed its checksum; not installed")); return
                }
                do { try fm.moveItem(at: tmp, to: dst) } catch { failure = error }
            }.resume()
            sem.wait()
            if let failure { try? fm.removeItem(at: part); throw failure }
        }
        try? fm.removeItem(at: pkg)
        try fm.moveItem(at: part, to: pkg)
    }

    /// 一段一段讀（權重檔約 50MB，不整個讀進記憶體）
    private static func fileSHA256(_ url: URL) throws -> String {
        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        var sha = SHA256()
        while let chunk = try h.read(upToCount: 1 << 20), !chunk.isEmpty { sha.update(data: chunk) }
        return sha.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
