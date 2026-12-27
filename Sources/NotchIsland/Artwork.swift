import AppKit
import SwiftUI

enum Artwork {
    /// 앨범아트에서 검은 배경 위에 잘 보이는 대표색을 고른다.
    static func tint(of image: NSImage) -> Color {
        let n = 24
        var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return .white }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))

        // 색상환을 12칸으로 나눠 채도·밝기 가중치가 가장 큰 칸을 쓴다.
        var weight = [Double](repeating: 0, count: 12)
        var sum = [(h: Double, s: Double)](repeating: (0, 0), count: 12)
        for i in stride(from: 0, to: px.count, by: 4) {
            let (h, s, b) = hsb(Double(px[i]) / 255, Double(px[i + 1]) / 255, Double(px[i + 2]) / 255)
            let w = s * s * b
            guard s > 0.18, b > 0.15 else { continue }
            let k = min(Int(h * 12), 11)
            weight[k] += w
            sum[k].h += h * w
            sum[k].s += s * w
        }
        guard let best = weight.indices.max(by: { weight[$0] < weight[$1] }), weight[best] > 1.5 else {
            return Color(white: 0.92)
        }
        return Color(hue: sum[best].h / weight[best],
                     saturation: min(sum[best].s / weight[best], 0.72),
                     brightness: 0.98)
    }

    private static func hsb(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        guard d > 0 else { return (0, 0, mx) }
        var h: Double
        if mx == r { h = (g - b) / d } else if mx == g { h = 2 + (b - r) / d } else { h = 4 + (r - g) / d }
        h /= 6
        if h < 0 { h += 1 }
        return (h, d / mx, mx)
    }
}
