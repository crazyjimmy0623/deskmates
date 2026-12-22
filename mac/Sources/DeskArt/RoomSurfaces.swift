import CoreGraphics
import Foundation
import IOSurface

// The room's picture the way the screen takes it. A surface is memory the window server reads directly:
// the bytes are written once and shown, with no copy and no colour conversion in between (a CGImage
// handed to a view is converted for the display on the CPU, every picture). A few surfaces take turns;
// one the screen is still showing is never written to (whoever shows one marks it with incrementUseCount).

/// One finished picture: a surface when the caller gave somewhere to put them, an image otherwise.
/// A surface is lent, not given: it holds this picture until two more pictures have been made on the same
/// RoomSurfaces, or for as long as whoever shows it keeps it marked (incrementUseCount). Show each picture
/// as it comes (DeskRoom makes the next one only after the last was handed over); to keep one longer,
/// copy it (RoomSurfaces.image).
public struct RoomPicture {
    public let image: CGImage?
    public let surface: IOSurface?
}

public final class RoomSurfaces {
    private var all: [IOSurface] = []      // least recently handed out first
    private var w = 0, h = 0

    public init() {}

    /// A surface nobody is showing; nil when all are taken. Never one of the last two handed out: the newest is
    /// on its way to the screen, and the one before it may still be on the screen until the window server has
    /// taken the newest (the viewer's use count is already off it by then).
    func next(_ w: Int, _ h: Int) -> IOSurface? {
        if w != self.w || h != self.h { all = []; self.w = w; self.h = h }
        guard w > 0, h > 0 else { return nil }
        if let i = all.indices.dropLast(2).first(where: { !all[$0].isInUse }) {
            let s = all.remove(at: i)
            all.append(s)
            return s
        }
        guard all.count < 6, let s = IOSurface(properties: [.width: w, .height: h, .bytesPerElement: 4, .pixelFormat: 0x4247_5241 as UInt32]) else { return nil }
        // BGRA above; the colours are sRGB, like the images
        if let cs = CGColorSpace(name: CGColorSpace.sRGB)?.copyPropertyList() { s.setAttachment(cs, forKey: kIOSurfaceColorSpace as String) }
        all.append(s)
        return s
    }

    /// Lets go of them all (one still on the screen lives on with whoever shows it).
    public func drain() { all = []; w = 0; h = 0 }

    /// Writes a surface's bytes (BGRA, premultiplied; the second argument is the bytes to a row).
    func fill(_ s: IOSurface, _ body: (UnsafeMutablePointer<UInt8>, Int) -> Void) {
        s.lock(options: [], seed: nil)
        body(s.baseAddress.assumingMemoryBound(to: UInt8.self), s.bytesPerRow)
        s.unlock(options: [], seed: nil)
    }

    /// A copy of what a surface shows, as an image (to keep a picture after its surface is used again).
    public static func image(_ s: IOSurface) -> CGImage? {
        let w = s.width, h = s.height, n = w * h * 4
        guard w > 0, h > 0, let data = CFDataCreateMutable(nil, n) else { return nil }
        CFDataSetLength(data, n)
        let dst = CFDataGetMutableBytePtr(data)!
        s.lock(options: .readOnly, seed: nil)
        let src = s.baseAddress.assumingMemoryBound(to: UInt8.self), row = s.bytesPerRow
        for y in 0..<h { (dst + y * w * 4).update(from: src + y * row, count: w * 4) }
        s.unlock(options: .readOnly, seed: nil)
        return CanvasBitmap.imageBGRA(data, w, h)
    }
}
