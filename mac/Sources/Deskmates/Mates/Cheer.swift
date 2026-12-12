import SwiftUI

// 夥伴分頁的慶祝：做好一個角色、打中密技、招募到好東西。蓋住整張夥伴卡：
// 那個顏色的光暈、（大的）會轉的放射光、角色放大兩倍彈出來、像素彩紙、兩行字。點一下或過兩三秒收掉。
// 跟 Windows 的一樣（src/renderer/isle/mates.js 的 celebrate、mates.css 的 .mt-fx）。
// 沒有 @State：每一格畫面都從「開始到現在幾秒」算出來

struct Cheer: Equatable {
    var icon: String?               // 引擎的圖（skin:…、mix:…、draw:…）
    var title: String
    var sub = ""
    var color = Palette.accent
    var big = false                 // 史詩以上、密技：多一圈放射光，字大一點，彈出來後晃兩下
    var start = Date()
    var seed = UInt64.random(in: 1...UInt64.max)

    var lasts: TimeInterval { big ? 2.8 : 2.0 }
}

enum Ease {
    /// CSS 的 cubic-bezier(x1, y1, x2, y2)：x 走到 u 的時候 y 是多少
    static func bezier(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ u: Double) -> Double {
        if u <= 0 { return 0 }
        if u >= 1 { return 1 }
        func at(_ a: Double, _ b: Double, _ t: Double) -> Double { 3 * a * t * (1 - t) * (1 - t) + 3 * b * t * t * (1 - t) + t * t * t }
        var lo = 0.0, hi = 1.0, t = u
        for _ in 0..<24 {
            let x = at(x1, x2, t)
            if abs(x - u) < 0.0005 { break }
            if x < u { lo = t } else { hi = t }
            t = (lo + hi) / 2
        }
        return at(y1, y2, t)
    }

    /// 0…1 之間來回（CSS 的 ease-in-out infinite alternate），一趟 period 秒
    static func swing(_ t: Double, period: Double) -> Double {
        let p = (t / period).truncatingRemainder(dividingBy: 2)
        let u = p <= 1 ? p : 2 - p
        return u * u * (3 - 2 * u)
    }

    /// 晃兩下：左、右、左、右，回到正的（u 從 0 到 1）
    static func shake(_ u: Double, degrees: Double = 4) -> Double {
        u <= 0 || u >= 1 ? 0 : -degrees * sin(4 * .pi * u)
    }

    static func out(_ u: Double) -> Double { let v = min(1, max(0, u)); return 1 - (1 - v) * (1 - v) }
}

/// 每次慶祝一把自己的亂數：同一次每一格畫面算出來的彩紙都一樣
struct SeededRandom {
    var state: UInt64
    mutating func next() -> Double {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z ^= z >> 31
        return Double(z >> 11) / Double(1 << 53)
    }
}

struct CheerView: View {
    let cheer: Cheer
    @ObservedObject var icons: DeskIcons
    let close: () -> Void

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60)) { ctx in
            let t = ctx.date.timeIntervalSince(cheer.start)
            GeometryReader { g in
                let mid = CGPoint(x: g.size.width / 2, y: g.size.height * 0.42)
                ZStack {
                    Color(red: 8 / 255, green: 8 / 255, blue: 12 / 255).opacity(0.72)
                    if cheer.big { rays(t).position(mid) }
                    glow(t).position(mid)
                    words(t)
                    confetti(t, mid)
                }
                .opacity(min(1, max(0, t / 0.22)))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: close)
    }

    // 光暈：直徑 340，一大一小地呼吸
    private func glow(_ t: Double) -> some View {
        let k = Ease.swing(t, period: 1.6)
        return Circle()
            .fill(RadialGradient(colors: [cheer.color.opacity(0.55), .clear], center: .center, startRadius: 0, endRadius: 170))
            .frame(width: 340, height: 340)
            .scaleEffect(0.85 + 0.23 * k)
            .opacity(0.75 + 0.25 * k)
            .allowsHitTesting(false)
    }

    // 放射光：每 20 度一道 8 度寬的，往外淡掉，9 秒轉一圈
    private func rays(_ t: Double) -> some View {
        Canvas { g, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2), r = size.width / 2
            let shade = GraphicsContext.Shading.radialGradient(Gradient(colors: [cheer.color.opacity(0.28), .clear]), center: c, startRadius: r * 0.1, endRadius: r * 0.7)
            for i in 0..<18 {
                let a = Angle.degrees(Double(i) * 20 + t / 9 * 360)
                var p = Path()
                p.move(to: c)
                p.addArc(center: c, radius: r, startAngle: a, endAngle: a + .degrees(8), clockwise: false)
                p.closeSubpath()
                g.fill(p, with: shade)
            }
        }
        .frame(width: 900, height: 900)
        .allowsHitTesting(false)
    }

    // 角色（兩倍大，彈出來，之後輕輕上下浮）、名字、下面一行
    private func words(_ t: Double) -> some View {
        let pop = Ease.bezier(0.2, 1.6, 0.4, 1, (t - 0.05) / (cheer.big ? 0.7 : 0.62))
        let bob = t > 0.7 ? -5 * (1 - cos(2 * .pi * (t - 0.7) / 1.4)) / 2 : 0
        let shake = cheer.big ? Ease.shake((t - 0.75) / 0.5) : 0
        let a = Ease.out((t - 0.2) / 0.4), b = Ease.out((t - 0.3) / 0.4)
        return VStack(spacing: 4) {
            Group {
                if let id = cheer.icon { PixelIcon(icons: icons, id: id, scale: 2) } else { Color.clear }
            }
            .shadow(color: cheer.color.opacity(0.8), radius: 10)
            .offset(y: bob)
            .frame(height: 112, alignment: .bottom)
            .scaleEffect(max(0, pop), anchor: .bottom)
            .rotationEffect(.degrees(-12 * (1 - min(1, pop)) + shake))
            .opacity(min(1, max(0, (t - 0.05) / 0.37)))
            Text(cheer.title)
                .font(.system(size: cheer.big ? 26 : 22, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: cheer.color.opacity(0.9), radius: 14)
                .lineLimit(1)
                .offset(y: 8 * (1 - a)).opacity(a)
            if !cheer.sub.isEmpty {
                Text(cheer.sub)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
                    .offset(y: 8 * (1 - b)).opacity(b)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }

    // 像素彩紙：從中間往上噴、掉下來，一邊「翻面」一邊閃；1.1 秒後開始淡，1.8 秒沒了
    private func confetti(_ t: Double, _ mid: CGPoint) -> some View {
        Canvas { g, _ in
            guard t < 1.8 else { return }
            var rng = SeededRandom(state: cheer.seed)
            let colors = [cheer.color, cheer.color, .white, Color(hex: "#ffe066"), Palette.accent]
            let drag = 0.907        // 橫的每秒慢下來多少（Windows 那邊每格乘 0.985）
            g.opacity = max(0, 1 - max(0, t - 1.1) / 0.7)
            for _ in 0..<(cheer.big ? 90 : 46) {
                let a = -Double.pi / 2 + (rng.next() - 0.5) * .pi * 1.5
                let v = 180 + rng.next() * 320
                let s = 2 + (rng.next() * 3).rounded(.down)
                let color = colors[min(colors.count - 1, Int(rng.next() * Double(colors.count)))]
                let turn = rng.next() * 6 + t * 10
                let x = mid.x + cos(a) * v * (1 - exp(-drag * t)) / drag
                let y = mid.y + sin(a) * v * t + 310 * t * t
                let w = max(1, (s * abs(cos(turn))).rounded()) + 1
                g.fill(Path(CGRect(x: x.rounded(), y: y.rounded(), width: w, height: s * 2)), with: .color(color))
            }
        }
        .allowsHitTesting(false)
    }
}

/// 史詩以上後面那圈光：呼吸幾秒，最後兩秒越來越小，停在中間
enum PullGlow {
    static let lasts: TimeInterval = 8
    static func level(_ t: Double) -> Double {
        let amount = min(1, max(0, (lasts - t) / 2))
        return 0.5 + (Ease.swing(t, period: 1.2) - 0.5) * amount
    }
}

/// 招募出來的一格：十連抽依稀有度依序翻開，稀有以上後面有光，史詩以上的光會呼吸、翻開後晃兩下，重複的暗一點
struct PullTile<Content: View>: View {
    let index: Int
    let delay: TimeInterval
    let rank: String            // 稀有度的 id，重複的是 "dup"
    let color: Color
    let since: Date             // 這一批什麼時候出來的
    let flipping: Bool          // 還在翻：每一格都畫
    let breathing: Bool         // 光還在呼吸：有光的那幾格慢一點畫；都停了就畫一次
    @ViewBuilder var content: () -> Content

    private var glows: Bool { ["rare", "epic", "legend", "secret"].contains(rank) }
    private var breathes: Bool { ["epic", "legend", "secret"].contains(rank) }

    var body: some View {
        if flipping || (breathing && breathes) {
            TimelineView(.animation(minimumInterval: flipping ? 1.0 / 60 : 1.0 / 30)) { ctx in tile(ctx.date.timeIntervalSince(since)) }
        } else {
            tile(delay + PullGlow.lasts)
        }
    }

    private func tile(_ t: Double) -> some View {
        let age = t - delay
        return ZStack {
            if age < 0.1 { back(t, age) }
            front(age - 0.09).opacity(age < 0.09 ? 0 : 1)
            if age >= 0 && age < 0.94 { burst(age) }
        }
        .frame(width: 80, height: 76)
        .accessibilityElement(children: age < 0 ? .ignore : .combine)
    }

    private func back(_ t: Double, _ age: Double) -> some View {
        let travel = (t - Double(index) * 0.032) / 0.26
        let deal = Ease.bezier(0.2, 1.5, 0.4, 1, travel)
        let charge = breathes ? Ease.out(1 + age / 0.38) : 0
        let turn = pow(min(1.0, max(0.0, age / 0.1)), 2)
        let glow = glows ? Ease.out((t - 0.3) / 0.5) * 0.6 : 0
        let focus = breathes ? Ease.out(1 + age / 0.44) : 0
        let gather = t > 0.28 && t < 0.96 ? 1.5 * sin((t - 0.28) * 2 * .pi / 0.34) : 0
        let ink = Color.white.opacity(0.4 + 0.55 * charge)
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return shape.fill(LinearGradient(colors: [Color(hex: "#676caa"), Color(hex: "#353766"), Color(hex: "#202140")],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(shape.stroke(ink, lineWidth: 1.5))
            .overlay(Image(systemName: "sparkle").font(.title).foregroundStyle(ink)
                .scaleEffect(1 + 0.65 * focus).rotationEffect(.degrees(90 * focus)))
            .background(shape.fill(color).blur(radius: 9).opacity(max(glow, charge)))
            .frame(width: 56, height: 66)
            .scaleEffect(0.5 + 0.5 * deal + 0.08 * charge)
            .rotation3DEffect(.degrees(-90 * turn), axis: (x: 0, y: 1, z: 0))
            .rotationEffect(.degrees(-15 * (1 - deal) + 5 * charge * sin(age * 85)))
            .offset(x: -55 * (1 - deal) + gather + 3 * charge * sin(age * 70), y: 26 * (1 - deal))
            .opacity(min(1, max(0, travel * 3)))
    }

    // Derive every frame from elapsed time, so the spread is stable at both 60 and 120 Hz.
    private func burst(_ age: Double) -> some View {
        let level = ["dup": 0, "common": 1, "rare": 2, "epic": 3, "legend": 4, "secret": 4][rank] ?? 1
        let count = [5, 7, 14, 24, 40][level]
        let speed = [140.0, 160, 230, 300, 380][level]
        return Canvas { ctx, size in
            ctx.translateBy(x: size.width / 2, y: size.height / 2 - 10)
            func disc(_ radius: Double) -> Path {
                Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
            }
            if level >= 2 {
                let k = Ease.out(age / (level >= 3 ? 0.52 : 0.40))
                let radius = [0.0, 0, 42, 64, 90][level] * k
                ctx.stroke(disc(radius), with: .color(color.opacity(0.9 * (1 - k))), lineWidth: 2)
            }
            if level >= 3 && age < 0.36 {
                let radius = level == 4 ? 110.0 : 70.0
                let flash = Gradient(colors: [.white.opacity(0.85), color.opacity(0.45), .clear])
                var glow = ctx
                glow.opacity = 1 - Ease.out(age / 0.36)
                glow.fill(disc(radius), with: .radialGradient(flash, center: .zero, startRadius: 0, endRadius: radius))
            }
            if level == 4 && age >= 0.09 {
                let p = Ease.out((age - 0.09) / 0.60)
                ctx.stroke(disc(140 * p), with: .color(.white.opacity(0.6 * (1 - p))), lineWidth: 2)
            }
            var rng = SeededRandom(state: UInt64(index + 1))
            let drag = (1 - pow(0.97, age * 60)) / (60 * 0.03)
            for _ in 0..<count {
                let angle = (rng.next() - 0.5) * 1.9 * Double.pi
                let v = speed * (0.45 + 0.7 * rng.next())
                let life = 0.52 + 0.42 * rng.next()
                let tone = rng.next()
                let big = level >= 3 && rng.next() < 0.4
                let r = big ? 4.0 : 2 + floor(2 * rng.next())
                let star = level >= 2 && rng.next() < 0.3
                guard age < life else { continue }
                let x = (sin(angle) * v * drag).rounded()
                let y = (260 * age * age - cos(angle) * v * age).rounded()
                var tint: Color = level < 2 || tone < 0.25 ? .white : color
                if level == 4 && tone > 0.75 { tint = Color(hex: "#fff2a8") }
                let shade = GraphicsContext.Shading.color(tint.opacity(min(1, (life - age) * 5)))
                ctx.fill(Path(CGRect(x: x, y: y, width: r, height: r)), with: shade)
                if star {
                    ctx.fill(Path(CGRect(x: x - r, y: y, width: r * 3, height: r)), with: shade)
                    ctx.fill(Path(CGRect(x: x, y: y - r, width: r, height: r * 3)), with: shade)
                }
            }
        }
        .frame(width: 340, height: 340)
        .frame(width: 80, height: 76)
        .allowsHitTesting(false)
    }

    private func front(_ t: Double) -> some View {
        let e = Ease.bezier(0.2, breathes ? 1.6 : 1.4, 0.4, 1, t / (breathes ? 0.42 : 0.36))
        let shake = rank == "epic" || rank == "legend" ? Ease.shake((t - 0.5) / 0.45) : 0
        let k = breathes ? PullGlow.level(t) : 1
        return content()
            .background(alignment: .top) {
                if glows {
                    Circle()
                        .fill(RadialGradient(colors: [color.opacity(0.45), .clear], center: .center, startRadius: 0, endRadius: 36))
                        .frame(width: 72, height: 72)
                        .scaleEffect(breathes ? 0.85 + 0.23 * k : 1)
                        .opacity(breathes ? 0.75 + 0.25 * k : 1)
                        .offset(y: -8)
                }
            }
            .opacity(rank == "dup" ? 0.55 : 1)
            .scaleEffect(0.6 + 0.4 * e)
            .rotation3DEffect(.degrees(90 * (1 - min(1, e))), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
            .rotationEffect(.degrees(shake))
            .opacity(min(1, max(0, e)))
    }
}
