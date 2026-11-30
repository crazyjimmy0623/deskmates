import Foundation

// 跑一個外部程式拿它印的字（背景佇列上叫，會等它跑完）
enum Proc {
    struct Result {
        let ok: Bool        // 正常結束、回 0
        let data: Data
        var failure: String? = nil     // 開不起來的原因
        var text: String { String(decoding: data, as: UTF8.self) }
    }

    /// timeout 秒還沒好就砍掉、回 nil；開不起來回 ok＝false 和原因（卡住的話，跟它排同一條佇列的事也會一起卡死）；timeout 給 nil＝一直等（下載之類的長工作）。
    /// mergeErr：錯誤訊息也收進來，不然丟掉
    static func run(_ path: String, _ args: [String], env: [String: String]? = nil, mergeErr: Bool = false,
                    timeout: Double? = 5) -> Result? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        if let env { p.environment = env }
        p.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = mergeErr ? pipe : FileHandle.nullDevice
        // 字讀完、程式結束，兩件都等到才算好（只等其中一件的話，另一件卡住還是會卡死）
        final class Box: @unchecked Sendable { var data = Data() }
        let box = Box(), done = DispatchGroup(), exited = DispatchGroup()
        done.enter(); done.enter(); exited.enter()
        p.terminationHandler = { _ in done.leave(); exited.leave() }
        do { try p.run() } catch {     // 沒開起來：計數歸零（沒歸零就丟掉 group 會當掉）
            done.leave(); done.leave(); exited.leave()
            return Result(ok: false, data: Data(), failure: error.localizedDescription)
        }
        DispatchQueue.global(qos: .utility).async {
            box.data = pipe.fileHandleForReading.readDataToEndOfFile()
            done.leave()
        }
        if let timeout, done.wait(timeout: .now() + timeout) == .timedOut {
            p.terminate()
            if exited.wait(timeout: .now() + 1) == .timedOut, p.isRunning { kill(p.processIdentifier, SIGKILL) }   // 叫不停就硬砍
            return nil
        }
        if timeout == nil { done.wait() }
        return Result(ok: p.terminationReason == .exit && p.terminationStatus == 0, data: box.data)
    }
}
