import Foundation

// JavaScript's Math.sin, Math.cos and Math.atan2 as V8 computes them (fdlibm), bit for bit.
// The system libm differs in the last bit now and then, and iso.js feeds sines through hashes
// (sin(x) * 43758.5453), so a one-ulp difference can move a pixel. Node's V8 is built by clang with
// -ffp-contract=on, which fuses `a * b + c` inside one expression into a fused multiply-add on arm64;
// fma() below marks each place it does that, so the rounding matches too.

@inline(__always) private func hi(_ x: Double) -> Int32 { Int32(bitPattern: UInt32(truncatingIfNeeded: x.bitPattern >> 32)) }
@inline(__always) private func lo(_ x: Double) -> UInt32 { UInt32(truncatingIfNeeded: x.bitPattern) }
@inline(__always) private func fma(_ a: Double, _ b: Double, _ c: Double) -> Double { c.addingProduct(a, b) }
@inline(__always) private func words(_ h: Int32, _ l: UInt32) -> Double { Double(bitPattern: UInt64(UInt32(bitPattern: h)) << 32 | UInt64(l)) }

public enum JSMath {
    private static let twoOverPi: [Int32] = [
        0xA2F983, 0x6E4E44, 0x1529FC, 0x2757D1, 0xF534DD, 0xC0DB62, 0x95993C, 0x439041, 0xFE5163, 0xABDEBB, 0xC561B7,
        0x246E3A, 0x424DD2, 0xE00649, 0x2EEA09, 0xD1921C, 0xFE1DEB, 0x1CB129, 0xA73EE8, 0x8235F5, 0x2EBB44, 0x84E99C,
        0x7026B4, 0x5F7E41, 0x3991D6, 0x398353, 0x39F49C, 0x845F8B, 0xBDF928, 0x3B1FF8, 0x97FFDE, 0x05980F, 0xEF2F11,
        0x8B5A0A, 0x6D1F6D, 0x367ECF, 0x27CB09, 0xB74F46, 0x3F669E, 0x5FEA2D, 0x7527BA, 0xC7EBE5, 0xF17B3D, 0x0739F7,
        0x8A5292, 0xEA6BFB, 0x5FB11F, 0x8D5D08, 0x560330, 0x46FC7B, 0x6BABF0, 0xCFBC20, 0x9AF436, 0x1DA9E3, 0x91615E,
        0xE61B08, 0x659985, 0x5F14A0, 0x68408D, 0xFFD880, 0x4D7327, 0x310606, 0x1556CA, 0x73A8C9, 0x60E27B, 0xC08C6B,
    ]
    private static let npio2hw: [Int32] = [
        0x3FF921FB, 0x400921FB, 0x4012D97C, 0x401921FB, 0x401F6A7A, 0x4022D97C, 0x4025FDBB, 0x402921FB, 0x402C463A, 0x402F6A7A,
        0x4031475C, 0x4032D97C, 0x40346B9C, 0x4035FDBB, 0x40378FDB, 0x403921FB, 0x403AB41B, 0x403C463A, 0x403DD85A, 0x403F6A7A,
        0x40407E4C, 0x4041475C, 0x4042106C, 0x4042D97C, 0x4043A28C, 0x40446B9C, 0x404534AC, 0x4045FDBB, 0x4046C6CB, 0x40478FDB,
        0x404858EB, 0x404921FB,
    ]
    private static let PIo2: [Double] = [
        1.57079625129699707031e+00, 7.54978941586159635335e-08, 5.39030252995776476554e-15, 3.28200341580791294123e-22,
        1.27065575308067607349e-29, 1.22933308981111328932e-36, 2.73370053816464559624e-44, 2.16741683877804819444e-51,
    ]
    private static let two24 = 1.67772160000000000000e+07, twon24 = 5.96046447753906250000e-08

    private static func kernelRemPio2(_ x: [Double], _ y: inout [Double], _ e0: Int, _ nx: Int) -> Int {
        let jk = 4, jp = jk
        var iq = [Int32](repeating: 0, count: 20)
        var f = [Double](repeating: 0, count: 20), fq = [Double](repeating: 0, count: 20), q = [Double](repeating: 0, count: 20)
        let jx = nx - 1
        var jv = (e0 - 3) / 24; if jv < 0 { jv = 0 }
        var q0 = e0 - 24 * (jv + 1)
        var j = jv - jx
        let m = jx + jk
        for i in 0...m { f[i] = j < 0 ? 0 : Double(twoOverPi[j]); j += 1 }
        for i in 0...jk {
            var fw = 0.0
            for jj in 0...jx { fw = fma(x[jj], f[jx + i - jj], fw) }
            q[i] = fw
        }
        var jz = jk
        var z = 0.0, n = 0, ih: Int32 = 0
        while true {
            var i = 0
            j = jz
            z = q[jz]
            while j > 0 {
                let fw = Double(Int32(twon24 * z))
                iq[i] = Int32(fma(-two24, fw, z))
                z = q[j - 1] + fw
                i += 1; j -= 1
            }
            z = scalbn(z, q0)
            z = fma(-8.0, Foundation.floor(z * 0.125), z)
            n = Int(Int32(z))
            z -= Double(n)
            ih = 0
            if q0 > 0 {
                let ii = iq[jz - 1] >> (24 - q0)
                n += Int(ii)
                iq[jz - 1] -= ii << (24 - q0)
                ih = iq[jz - 1] >> (23 - q0)
            } else if q0 == 0 { ih = iq[jz - 1] >> 23 } else if z >= 0.5 { ih = 2 }
            if ih > 0 {
                n += 1
                var carry = 0
                for k in 0..<jz {
                    let jj = iq[k]
                    if carry == 0 { if jj != 0 { carry = 1; iq[k] = 0x1000000 - jj } } else { iq[k] = 0xffffff - jj }
                }
                if q0 > 0 {
                    if q0 == 1 { iq[jz - 1] &= 0x7fffff } else if q0 == 2 { iq[jz - 1] &= 0x3fffff }
                }
                if ih == 2 {
                    z = 1 - z
                    if carry != 0 { z -= scalbn(1.0, q0) }
                }
            }
            if z == 0 {
                var jj: Int32 = 0
                var k = jz - 1
                while k >= jk { jj |= iq[k]; k -= 1 }
                if jj == 0 {
                    var kk = 1
                    while iq[jk - kk] == 0 { kk += 1 }
                    for i2 in (jz + 1)...(jz + kk) {
                        f[jx + i2] = Double(twoOverPi[jv + i2])
                        var fw = 0.0
                        for j2 in 0...jx { fw = fma(x[j2], f[jx + i2 - j2], fw) }
                        q[i2] = fw
                    }
                    jz += kk
                    continue
                }
            }
            break
        }
        if z == 0 {
            jz -= 1; q0 -= 24
            while iq[jz] == 0 { jz -= 1; q0 -= 24 }
        } else {
            z = scalbn(z, -q0)
            if z >= two24 {
                let fw = Double(Int32(twon24 * z))
                iq[jz] = Int32(fma(-two24, fw, z))
                jz += 1; q0 += 24
                iq[jz] = Int32(fw)
            } else { iq[jz] = Int32(z) }
        }
        var fw = scalbn(1.0, q0)
        var i = jz
        while i >= 0 { q[i] = fw * Double(iq[i]); fw *= twon24; i -= 1 }
        i = jz
        while i >= 0 {
            var s = 0.0
            var k = 0
            while k <= jp && k <= jz - i { s = fma(PIo2[k], q[i + k], s); k += 1 }
            fq[jz - i] = s
            i -= 1
        }
        var s = 0.0
        i = jz
        while i >= 0 { s += fq[i]; i -= 1 }
        y[0] = ih == 0 ? s : -s
        s = fq[0] - s
        i = 1
        while i <= jz { s += fq[i]; i += 1 }
        y[1] = ih == 0 ? s : -s
        return n & 7
    }

    private static let invpio2 = 6.36619772367581382433e-01, pio2_1 = 1.57079632673412561417e+00
    private static let pio2_1t = 6.07710050650619224932e-11, pio2_2 = 6.07710050630396597660e-11
    private static let pio2_2t = 2.02226624879595063154e-21, pio2_3 = 2.02226624871116645580e-21
    private static let pio2_3t = 8.47842766036889956997e-32

    private static func remPio2(_ x: Double, _ y: inout [Double]) -> Int {
        let hx = hi(x)
        let ix = hx & 0x7fffffff
        if ix <= 0x3fe921fb { y[0] = x; y[1] = 0; return 0 }
        if ix < 0x4002d97c {
            if hx > 0 {
                var z = x - pio2_1
                if ix != 0x3ff921fb { y[0] = z - pio2_1t; y[1] = (z - y[0]) - pio2_1t }
                else { z -= pio2_2; y[0] = z - pio2_2t; y[1] = (z - y[0]) - pio2_2t }
                return 1
            } else {
                var z = x + pio2_1
                if ix != 0x3ff921fb { y[0] = z + pio2_1t; y[1] = (z - y[0]) + pio2_1t }
                else { z += pio2_2; y[0] = z + pio2_2t; y[1] = (z - y[0]) + pio2_2t }
                return -1
            }
        }
        if ix <= 0x413921fb {
            let t = abs(x)
            let n = Int(Int32(fma(t, invpio2, 0.5)))
            let fn = Double(n)
            var r = fma(-fn, pio2_1, t)
            var w = fn * pio2_1t
            if n < 32 && ix != npio2hw[n - 1] {
                y[0] = r - w
            } else {
                let j = Int(ix >> 20)
                y[0] = r - w
                var i = j - Int((hi(y[0]) >> 20) & 0x7ff)
                if i > 16 {
                    var tt = r
                    w = fn * pio2_2
                    r = tt - w
                    w = fma(fn, pio2_2t, -((tt - r) - w))
                    y[0] = r - w
                    i = j - Int((hi(y[0]) >> 20) & 0x7ff)
                    if i > 49 {
                        tt = r
                        w = fn * pio2_3
                        r = tt - w
                        w = fma(fn, pio2_3t, -((tt - r) - w))
                        y[0] = r - w
                    }
                }
            }
            y[1] = (r - y[0]) - w
            if hx < 0 { y[0] = -y[0]; y[1] = -y[1]; return -n }
            return n
        }
        if ix >= 0x7ff00000 { y[0] = x - x; y[1] = y[0]; return 0 }
        let e0 = Int(ix >> 20) - 1046
        var z = words(ix - Int32(e0 << 20), lo(x))
        var tx = [0.0, 0.0, 0.0]
        for i in 0..<2 { tx[i] = Double(Int32(z)); z = (z - tx[i]) * two24 }
        tx[2] = z
        var nx = 3
        while tx[nx - 1] == 0 { nx -= 1 }
        let n = kernelRemPio2(tx, &y, e0, nx)
        if hx < 0 { y[0] = -y[0]; y[1] = -y[1]; return -n }
        return n
    }

    private static func kSin(_ x: Double, _ y: Double, _ iy: Int) -> Double {
        let S1 = -1.66666666666666324348e-01, S2 = 8.33333333332248946124e-03, S3 = -1.98412698298579493134e-04
        let S4 = 2.75573137070700676789e-06, S5 = -2.50507602534068634195e-08, S6 = 1.58969099521155010221e-10
        let ix = hi(x) & 0x7fffffff
        if ix < 0x3e400000 { if Int(x) == 0 { return x } }
        let z = x * x
        let v = z * x
        let r = fma(z, fma(z, fma(z, fma(z, S6, S5), S4), S3), S2)
        if iy == 0 { return fma(v, fma(z, r, S1), x) }
        return x - fma(-v, S1, fma(z, fma(0.5, y, -(v * r)), -y))
    }

    private static func kCos(_ x: Double, _ y: Double) -> Double {
        let C1 = 4.16666666666666019037e-02, C2 = -1.38888888888741095749e-03, C3 = 2.48015872894767294178e-05
        let C4 = -2.75573143513906633035e-07, C5 = 2.08757232129817482790e-09, C6 = -1.13596475577881948265e-11
        let ix = hi(x) & 0x7fffffff
        if ix < 0x3e400000 { if Int(x) == 0 { return 1 } }
        let z = x * x
        let r = z * fma(z, fma(z, fma(z, fma(z, fma(z, C6, C5), C4), C3), C2), C1)
        if ix < 0x3FD33333 { return 1 - fma(0.5, z, -fma(z, r, -(x * y))) }
        let qx = ix > 0x3fe90000 ? 0.28125 : words(ix - 0x00200000, 0)
        let hz = fma(0.5, z, -qx)
        let a = 1 - qx
        return a - (hz - fma(z, r, -(x * y)))
    }

    public static func sin(_ x: Double) -> Double {
        let ix = hi(x) & 0x7fffffff
        if ix <= 0x3fe921fb { return kSin(x, 0, 0) }
        if ix >= 0x7ff00000 { return x - x }
        var y = [0.0, 0.0]
        switch remPio2(x, &y) & 3 {
        case 0: return kSin(y[0], y[1], 1)
        case 1: return kCos(y[0], y[1])
        case 2: return -kSin(y[0], y[1], 1)
        default: return -kCos(y[0], y[1])
        }
    }

    public static func cos(_ x: Double) -> Double {
        let ix = hi(x) & 0x7fffffff
        if ix <= 0x3fe921fb { return kCos(x, 0) }
        if ix >= 0x7ff00000 { return x - x }
        var y = [0.0, 0.0]
        switch remPio2(x, &y) & 3 {
        case 0: return kCos(y[0], y[1])
        case 1: return -kSin(y[0], y[1], 1)
        case 2: return -kCos(y[0], y[1])
        default: return kSin(y[0], y[1], 1)
        }
    }

    private static let atanhi = [4.63647609000806093515e-01, 7.85398163397448278999e-01, 9.82793723247329054082e-01, 1.57079632679489655800e+00]
    private static let atanlo = [2.26987774529616870924e-17, 3.06161699786838301793e-17, 1.39033110312309984516e-17, 6.12323399573676603587e-17]
    private static let aT = [3.33333333333329318027e-01, -1.99999999998764832476e-01, 1.42857142725034663711e-01, -1.11111104054623557880e-01,
                             9.09088713343650656196e-02, -7.69187620504482999495e-02, 6.66107313738753120669e-02, -5.83357013379057348645e-02,
                             4.97687799461593236017e-02, -3.65315727442169155270e-02, 1.62858201153657823623e-02]

    public static func atan(_ x0: Double) -> Double {
        var x = x0
        let hx = hi(x)
        let ix = hx & 0x7fffffff
        var id = -1
        if ix >= 0x44100000 {
            if x.isNaN { return x + x }
            return hx > 0 ? atanhi[3] + atanlo[3] : -atanhi[3] - atanlo[3]
        }
        if ix < 0x3fdc0000 {
            if ix < 0x3e400000 { return x }
            id = -1
        } else {
            x = abs(x)
            if ix < 0x3ff30000 {
                if ix < 0x3fe60000 { id = 0; x = fma(2.0, x, -1) / (2.0 + x) } else { id = 1; x = (x - 1) / (x + 1) }
            } else {
                if ix < 0x40038000 { id = 2; x = (x - 1.5) / fma(1.5, x, 1) } else { id = 3; x = -1.0 / x }
            }
        }
        let z = x * x
        let w = z * z
        let s1 = z * fma(w, fma(w, fma(w, fma(w, fma(w, aT[10], aT[8]), aT[6]), aT[4]), aT[2]), aT[0])
        let s2 = w * fma(w, fma(w, fma(w, fma(w, aT[9], aT[7]), aT[5]), aT[3]), aT[1])
        if id < 0 { return fma(-x, s1 + s2, x) }
        let r = atanhi[id] - (fma(x, s1 + s2, -atanlo[id]) - x)
        return hx < 0 ? -r : r
    }

    public static func atan2(_ y: Double, _ x: Double) -> Double {
        let tiny = 1.0e-300, pi_o_4 = 7.8539816339744827900E-01, pi_o_2 = 1.5707963267948965580E+00
        let pi = 3.1415926535897931160E+00, pi_lo = 1.2246467991473531772E-16
        if x.isNaN || y.isNaN { return x + y }
        let hx = hi(x), ix = hx & 0x7fffffff, lx = lo(x)
        let hy = hi(y), iy = hy & 0x7fffffff, ly = lo(y)
        if x == 1.0 { return atan(y) }
        var m = Int((hy >> 31) & 1) | Int((hx >> 30) & 2)
        if iy == 0 && ly == 0 {
            switch m {
            case 0, 1: return y
            case 2: return pi + tiny
            default: return -pi - tiny
            }
        }
        if ix == 0 && lx == 0 { return hy < 0 ? -pi_o_2 - tiny : pi_o_2 + tiny }
        if ix == 0x7ff00000 {
            if iy == 0x7ff00000 {
                switch m {
                case 0: return pi_o_4 + tiny
                case 1: return -pi_o_4 - tiny
                case 2: return 3.0 * pi_o_4 + tiny
                default: return -3.0 * pi_o_4 - tiny
                }
            } else {
                switch m {
                case 0: return 0.0
                case 1: return -0.0
                case 2: return pi + tiny
                default: return -pi - tiny
                }
            }
        }
        if iy == 0x7ff00000 { return hy < 0 ? -pi_o_2 - tiny : pi_o_2 + tiny }
        let k = Int((iy - ix) >> 20)
        var z: Double
        if k > 60 { z = pi_o_2 + 0.5 * pi_lo; m &= 1 } else if hx < 0 && k < -60 { z = 0.0 } else { z = atan(abs(y / x)) }
        switch m {
        case 0: return z
        case 1: z = -z; return z
        case 2: return pi - (z - pi_lo)
        default: return (z - pi_lo) - pi
        }
    }
}
