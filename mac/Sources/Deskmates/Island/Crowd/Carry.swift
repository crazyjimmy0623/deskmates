import CoreGraphics
import DeskArt
import Foundation

// 抓起島邊的小人：像單擺掛在手下面晃，放手帶著手的速度飛出去、掉回島邊；甩得用力落地會倒下、沿著島邊滑、
// 撞到螢幕邊反彈、撞到別人像一樣重的球彈開。數字和 Windows 同一份（docs/mac-sync.md 第 2、3 節；
// src/renderer/common.js 的 swing、topple，src/renderer/isle/isle.js 的 carryStep、collide、letGo）。
// 單擺（Swing）和倒下（Topple）的公式在 DeskArt/Physics.swift，房間也用。
// 這裡只有計算：誰被抓著、說什麼話、怎麼畫，在 IslandController+Crowd.swift 和 CrowdScreen.swift

/// 殘影的數字（秒）
enum Trail {
    static let life = TrailRule.ms / 1000, every = TrailRule.every / 1000, keep = TrailRule.keep
}

/// 小人自己喊的話
enum CarrySay: Equatable {
    case whee, whoa, oof, again, bonk, ow

    var text: String {
        switch self {
        case .whee: return L("咻～！", "Wheee!")
        case .whoa: return L("哇啊啊！", "Whoa!")
        case .oof: return L("唉唷！", "Oof!")
        case .again: return L("再一次！", "Again!")
        case .bonk: return L("咚！", "Bonk!")
        case .ow: return L("哎呀！", "Ow!")
        }
    }

    var seconds: Double {
        switch self {
        case .whee, .bonk: return 0.9
        case .whoa: return 1.1
        case .oof: return 1.4
        case .again: return 1.6
        case .ow: return 1.2
        }
    }
}

/// 這一隻能到哪：抓著時 x 在 left…right（離島中線），dy 在 high…low（離站的位置，往下為正）；自己走最遠到 ±outer
struct CarryBox {
    var left: CGFloat, right: CGFloat
    var low: CGFloat, high: CGFloat
    var outer: CGFloat
}

extension Walker {
    static let gravity: CGFloat = 2600      // 點/秒²
    static let springBack: CGFloat = 75     // 在島邊下面放手：像橡皮筋彈回去（約 0.4 秒）
    static let springDamp: CGFloat = 12
    static let hold: CGFloat = 7            // 滑鼠抓在頭頂下面多少

    /// 腳離地（抓著或在飛）
    var up: Bool { held || air }
    /// 有沒有在動（都沒有就不用算）
    var carried: Bool { held || air || dy != 0 || ang != 0 || angV != 0 || knockUntil != 0 || slide != 0 }

    /// 怎麼歪著畫：倒下時繞那一側的腳，抓著晃時繞頭；nil＝站直。
    /// 角度 6 度一級；支點是身體那一格（28 寬、MINI.H×2 高）裡的美術像素
    var tilt: (step: Int, px: Int, py: Int)? {
        let deg = fall != 0 ? fall : abs(ang) >= 3 ? ang : 0
        let step = tiltStep(deg)
        guard step != 0 else { return nil }
        return fall != 0 ? (step, 14 + (fall > 0 ? 7 : -7), 46) : (step, 14, 12)
    }

    /// 走一格。hand＝抓著時手在哪（x 離島中線；y＝要把頭頂拉到離站的位置多遠），沒抓是 nil。now＝秒。回傳這一格喊的話
    mutating func carryStep(_ step: Double, hand: CGPoint?, box: CarryBox, now: Double) -> [CarrySay] {
        let grabbed = held && hand != nil
        guard grabbed || air || dy != 0 || ang != 0 || angV != 0 || knockUntil != 0 || slide != 0 else { return [] }
        var says: [CarrySay] = []
        let dt = CGFloat(step), px = x, pdy = dy
        if grabbed, let hand {
            let k = 1 - exp(-dt * 24)       // 緊跟在手後面
            x += (min(max(hand.x, box.left), box.right) - x) * k
            dy = pdy + (min(max(hand.y, box.high), box.low) - pdy) * k
            // 手的速度（平滑過）：丟出去時帶走的
            let s = 1 - exp(-dt * 18)
            vx += ((x - px) / dt - vx) * s
            vy += ((dy - pdy) / dt - vy) * s
        } else if air {
            // 在島邊下面放手：彈回島邊，衝過頭一點再回來；在上面放手（那是螢幕頂，很少）：掉回來
            let ay = dy > 0 ? -Self.springBack * dy - Self.springDamp * vy : Self.gravity - Self.springDamp * vy * 0.3
            vy += ay * dt
            vx *= exp(-0.8 * dt)            // 一點空氣阻力
            x += vx * dt
            dy += vy * dt
            if x > box.outer { x = box.outer; vx = -abs(vx) * 0.5; bump(now, &says) }
            else if x < -box.outer { x = -box.outer; vx = abs(vx) * 0.5; bump(now, &says) }
            if dy < box.high { dy = box.high; vy = max(vy, 0) }      // 不飛出螢幕頂
            if abs(dy) < 1.5 && abs(vy) < 70 {
                dy = 0
                air = false
                slide = abs(vx) > 60 ? vx : 0       // 還在橫著跑：帶著這個速度沿島邊滑
                vx = 0
                vy = 0
                startle = 0.45                      // 落地抖一下再走
                mode = .idle
                timer = .random(in: 1...2)
                dir = x < 0 ? 1 : -1
                // 被丟出去、或剛被甩得很兇：落地往飛的方向倒下，過一下再爬起來
                if dizzy {
                    startle = 0
                    knockUntil = now + 1.5
                    fallSide = flingDir
                    fall = 0
                    fallV = fallSide * 120
                    says.append(.oof)
                } else if thrown {
                    says.append(.again)
                }
                thrown = false
                dizzy = false
            }
        }
        // 抓著甩得很兇：喊一聲（一陣子內不再喊）
        if grabbed && abs(vx) > 1100 && now - whoaAt > 2.5 {
            whoaAt = now
            says.append(.whoa)
        }
        // 抓著：掛在手下面的單擺，手停了還會晃幾下。放手：在空中往飛的方向傾，落地站直
        if grabbed {
            if swing == nil { swing = Swing() }
            ang = swing!.step(Double(x), step)
            angV = swing!.w * 180 / .pi
        } else {
            swing = nil
            let goal = air ? min(25, max(-25, Double(vx) * 0.02)) : 0
            angV += ((goal - ang) * 150 - angV * (air ? 7 : 14)) * step
            ang += angV * step
        }
        if !grabbed && !air && abs(ang) < 0.3 && abs(angV) < 2 { ang = 0; angV = 0 }
        // 倒下：繞著那一側的腳越倒越快，在地上彈一下、躺著，時間到了爬起來
        if knockUntil != 0 && !grabbed && !air {
            let down = now < knockUntil
            (fall, fallV) = Topple.step(a: fall, w: fallV, side: fallSide, dt: step, down: down)
            if !down && fall == 0 {
                knockUntil = 0
                fallV = 0
                startle = 0.3
                mode = .idle
                timer = .random(in: 1...2)
            }
        } else if knockUntil != 0 {         // 倒著時又被抓起來、又飛起來：不倒了
            knockUntil = 0
            fall = 0
            fallV = 0
        }
        // 落地後沿著島邊滑：摩擦讓它慢下來（躺著的更多），螢幕邊把它彈回來
        if slide != 0 && !grabbed && !air {
            let fr = (knockUntil != 0 ? 1500 : 1000) * dt
            slide = abs(slide) <= fr ? 0 : slide - (slide > 0 ? fr : -fr)
            x += slide * dt
            if x > box.outer { x = box.outer; slide = -abs(slide) * 0.45; bump(now, &says) }
            else if x < -box.outer { x = -box.outer; slide = abs(slide) * 0.45; bump(now, &says) }
        }
        if !grabbed && !air { dy = 0 }
        return says
    }

    /// 撞到螢幕左右，撞得用力：咚
    private mutating func bump(_ now: Double, _ says: inout [CarrySay]) {
        let sp = abs(vx != 0 ? vx : slide)
        if sp > 500 && now - bumpAt > 0.8 { bumpAt = now; says.append(.bonk) }
    }

    /// 被抓起來（在掉的半路上接住也算）
    mutating func grab() {
        held = true
        air = false
        startle = 0
    }

    /// 放手：帶著手的速度飛出去（不比手快），掉回島邊。回傳要不要喊
    mutating func letGo(now: Double) -> CarrySay? {
        held = false
        air = true
        vx = min(2200, max(-2200, vx))
        vy = min(2200, max(-2200, vy))
        // 丟出去（不只是放下）：喊一聲，落地再說一句
        thrown = hypot(vx, vy) > 700
        // 丟出去、或剛被甩得很兇：落地會倒下
        dizzy = thrown || now - whoaAt < 1.5
        flingDir = vx > 0 ? 1 : vx < 0 ? -1 : Double(dir)
        return thrown ? .whee : nil
    }

    /// 被撞倒：往 side 那邊倒，躺 seconds 秒
    mutating func knockOver(_ side: Double, now: Double, seconds: Double = 1.3) {
        guard knockUntil == 0 else { return }
        knockUntil = now + seconds
        fallSide = side
        fall = 0
        fallV = side * 150
        startle = 0
    }

    /// all[i]（抓著、在飛或在滑）撞到露在島外面、差不多高的別人：兩個一樣重的球，恢復係數 0.6；
    /// 手抓著的不變速，被撞的拿到手速的 1.1 倍；撞得用力，被撞的倒下。回傳誰喊了什麼
    static func collide(_ all: inout [Walker], at i: Int, dragID: String?, now: Double,
                        shown: (Walker) -> Bool, size: (Walker) -> CGSize) -> [(id: String, say: CarrySay)] {
        let grabbed = all[i].id == dragID
        guard grabbed || all[i].air || all[i].slide != 0, shown(all[i]) else { return [] }
        let me = size(all[i]), reach = me.width * 0.7
        var says: [(id: String, say: CarrySay)] = []
        for j in all.indices where j != i {
            if all[j].leaving || all[j].id == dragID || !shown(all[j]) { continue }
            let u1 = grabbed || all[i].air ? all[i].vx : all[i].slide
            let dx = all[j].x - all[i].x
            if abs(dx) >= reach || abs(all[j].dy - all[i].dy) > me.height * 0.6 { continue }
            let side: CGFloat = dx < 0 ? -1 : 1
            let u2 = all[j].air ? all[j].vx : all[j].slide
            if (u1 - u2) * side <= 0 { continue }       // 已經在分開了
            let e: CGFloat = 0.6, m = (u1 + u2) / 2, d = (u1 - u2) / 2
            let v1 = grabbed ? u1 : m - e * d, v2 = grabbed ? u1 * 1.1 : m + e * d
            if !grabbed { if all[i].air { all[i].vx = v1 } else { all[i].slide = v1 } }
            if all[j].air { all[j].vx = v2 } else { all[j].slide = v2 }
            all[j].goal = nil
            all[j].x = all[i].x + side * reach          // 推開，才不會連撞
            let hard = abs(u1 - u2), way: CGFloat = v2 > 0 ? 1 : v2 < 0 ? -1 : side
            if hard > 450 {
                if all[j].air { all[j].dizzy = true; all[j].flingDir = Double(way) }     // 在空中：落地才倒
                else { all[j].knockOver(Double(way), now: now) }
                says.append((all[j].id, .ow))
            } else if hard > 200 {
                all[j].startle = 0.3
            }
        }
        return says
    }
}
