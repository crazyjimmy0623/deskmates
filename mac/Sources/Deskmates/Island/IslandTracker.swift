import AppKit
import ApplicationServices
import IOKit.ps
import SwiftUI
import UniformTypeIdentifiers
import Combine

enum IslandRead {
    case untrusted              // 沒給輔助使用權限
    case failed                 // 這次讀不到（MenuBarAgent 慢、元件剛換掉），保留上一次
    case items([CGRect])        // 島裡每一塊的框；空的＝島裡沒東西
}

// MenuBarAgent 把動態島裡的東西（現在播放之類）做成輔助使用元件，讀得到即時的框。
// 要「輔助使用」權限。島裡沒東西時只剩相機那顆孔，用螢幕留給瀏海的空隙推算。
// 只在 IslandController 的背景佇列上用（輔助使用的呼叫會等對方回應，不放主執行緒）
final class IslandTracker {
    private var hud: AXUIElement?          // MenuBarAgent 蓋住整個內建螢幕的透明視窗，島是它的子元件
    private var nextScan = Date.distantPast

    func reset() {
        hud = nil
        nextScan = .distantPast
    }

    /// screen＝螢幕框、primaryH＝主螢幕高（都是 NSScreen 的左下原點座標）
    func read(screen f: CGRect, primaryH: CGFloat) -> IslandRead {
        guard AXIsProcessTrusted() else { hud = nil; return .untrusted }
        if hud == nil {
            guard Date() >= nextScan else { return .failed }    // 還沒到下次找的時間，維持原樣
            switch findHud(f, primaryH) {
            case .found(let h):
                hud = h
            case .none:                                          // 確定沒有（MenuBarAgent 沒開、沒有這個螢幕的視窗）
                nextScan = Date().addingTimeInterval(2)
                return .items([])
            case .error:
                nextScan = Date().addingTimeInterval(0.5)
                return .failed
            }
        }
        guard let h = hud, let kids = Self.children(h) else { reset(); return .failed }
        var out: [CGRect] = []
        for k in kids {
            guard let role = Self.role(k) else { return .failed }
            guard role == "AXMenuBarItem" else { continue }
            guard let r = Self.frame(k, primaryH) else { return .failed }
            if r.width > 1, r.width < 800, r.height < 300, r.maxY > f.maxY - 160, r.midX > f.minX, r.midX < f.maxX {
                out.append(r)
            }
        }
        return .items(out)
    }

    /// 這個螢幕要不要自己畫島：沒有瀏海（或 DESKMATES_NONOTCH=1 假裝沒有）就畫，回傳樣子；有瀏海回 nil
    static func drawn(_ scr: NSScreen) -> DrawnIsland? {
        let fake = ProcessInfo.processInfo.environment["DESKMATES_NONOTCH"] == "1"
        guard fake || scr.safeAreaInsets.top <= 20 else { return nil }
        return Config.shared.islandStyle == "notch" ? .notch : .island
    }

    /// 相機那顆孔（島裡沒東西時的樣子）：寬＝瀏海空隙，底＝safeArea 上緣。實測 68×37.5（文字放大時等比縮）
    /// 沒有瀏海的螢幕：自己畫的那塊（瀏海＝貼著頂端，島＝離頂端 6 點的膠囊）
    static func hole(_ scr: NSScreen) -> CGRect {
        let f = scr.frame, top = scr.safeAreaInsets.top
        if let d = drawn(scr) {
            let w: CGFloat = 186, h: CGFloat = 32
            return CGRect(x: f.midX - w / 2, y: f.maxY - h - (d == .island ? 6 : 0), width: w, height: h)
        }
        guard top > 20, let l = scr.auxiliaryTopLeftArea, let r = scr.auxiliaryTopRightArea else {
            let bar = NSStatusBar.system.thickness
            return CGRect(x: f.midX - 90, y: f.maxY - bar, width: 180, height: bar)
        }
        let w = r.minX - l.maxX - 2, h = min(38, top - 8)
        return CGRect(x: (l.maxX + r.minX - w) / 2, y: f.maxY - top + 0.5, width: w, height: h)
    }

    private enum Hud { case found(AXUIElement), none, error }

    private func findHud(_ f: CGRect, _ primaryH: CGFloat) -> Hud {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first
        else { return .none }
        guard let wins = Self.children(AXUIElementCreateApplication(app.processIdentifier)) else { return .error }
        for w in wins {
            guard let role = Self.role(w) else { return .error }
            guard role == kAXWindowRole as String else { continue }
            guard let r = Self.frame(w, primaryH) else { return .error }
            if abs(r.minX - f.minX) < 1 && abs(r.minY - f.minY) < 1 && abs(r.width - f.width) < 1 && abs(r.height - f.height) < 1 {
                return .found(w)
            }
        }
        return .none
    }

    private static func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        AXUIElementSetMessagingTimeout(e, 0.2)
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    private static func children(_ e: AXUIElement) -> [AXUIElement]? {
        guard let v = attr(e, kAXChildrenAttribute) else { return nil }
        return v as? [AXUIElement]
    }

    private static func role(_ e: AXUIElement) -> String? { attr(e, kAXRoleAttribute) as? String }

    // 輔助使用的座標是左上原點，換成 NSScreen 的左下原點
    private static func frame(_ e: AXUIElement, _ primaryH: CGFloat) -> CGRect? {
        guard let pv = attr(e, kAXPositionAttribute), let sv = attr(e, kAXSizeAttribute),
              CFGetTypeID(pv) == AXValueGetTypeID(), CFGetTypeID(sv) == AXValueGetTypeID()
        else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        guard AXValueGetValue(pv as! AXValue, .cgPoint, &p), AXValueGetValue(sv as! AXValue, .cgSize, &s)
        else { return nil }
        return CGRect(x: p.x, y: primaryH - p.y - s.height, width: s.width, height: s.height)
    }
}
