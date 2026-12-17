import AppKit
import ApplicationServices
import IOKit.ps
import SwiftUI
import UniformTypeIdentifiers
import Combine

// 只裝命令列工具時不靠 SwiftUI 的動畫，每格自己算
struct Spring {
    var value: CGFloat
    var target: CGFloat
    var velocity: CGFloat = 0
    var response: CGFloat
    var damping: CGFloat
    let eps: CGFloat

    init(_ v: CGFloat, response: CGFloat, damping: CGFloat, eps: CGFloat = 0.002) {
        value = v
        target = v
        self.response = response
        self.damping = damping
        self.eps = eps
    }

    var settled: Bool { value == target && velocity == 0 }

    mutating func snap(_ v: CGFloat) {
        value = v
        target = v
        velocity = 0
    }

    mutating func step(_ dt: CGFloat) {
        guard !settled else { return }
        let k = pow(2 * .pi / response, 2), c = 4 * .pi * damping / response
        var t = dt
        while t > 0 {
            let h = min(t, 1.0 / 240)
            velocity += (k * (target - value) - c * velocity) * h
            value += velocity * h
            t -= h
        }
        if abs(target - value) < eps && abs(velocity) < eps * 20 {
            value = target
            velocity = 0
        }
    }
}
