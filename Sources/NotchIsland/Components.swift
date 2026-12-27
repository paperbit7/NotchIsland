import AppKit
import SwiftUI

/// 화면 위쪽 끝에 붙은 섬. 위 모서리는 바깥으로, 아래 모서리는 안으로 둥글다.
struct NotchShape: Shape {
    var top: CGFloat
    var bottom: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(top, bottom) }
        set { (top, bottom) = (newValue.first, newValue.second) }
    }

    func path(in r: CGRect) -> Path {
        let b = min(bottom, r.height / 2, r.width / 2)
        let t = min(top, r.height / 2)
        // 원호보다 부드러운 연속 곡률에 가깝게
        let k: CGFloat = 0.62
        var p = Path()
        p.move(to: CGPoint(x: r.minX - t, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.minY + t), control: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - b))
        p.addCurve(to: CGPoint(x: r.minX + b, y: r.maxY),
                   control1: CGPoint(x: r.minX, y: r.maxY - b * (1 - k)),
                   control2: CGPoint(x: r.minX + b * (1 - k), y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - b, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.maxY - b),
                   control1: CGPoint(x: r.maxX - b * (1 - k), y: r.maxY),
                   control2: CGPoint(x: r.maxX, y: r.maxY - b * (1 - k)))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + t))
        p.addQuadCurve(to: CGPoint(x: r.maxX + t, y: r.minY), control: CGPoint(x: r.maxX, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// 재생 중 막대. Core Animation 이 그리므로 앱의 CPU 를 거의 쓰지 않는다.
struct Waveform: NSViewRepresentable {
    var playing: Bool
    var tint: Color
    var barWidth: CGFloat = 2.5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> BarsView { BarsView(barWidth: barWidth) }

    func updateNSView(_ v: BarsView, context: Context) {
        v.set(color: NSColor(tint).cgColor, animating: playing && !reduceMotion)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: BarsView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 20, height: 16))
    }

    final class BarsView: NSView {
        private let count = 5
        private let barWidth: CGFloat
        private var bars: [CALayer] = []
        private var animating = false

        init(barWidth: CGFloat) {
            self.barWidth = barWidth
            super.init(frame: .zero)
            wantsLayer = true
            for _ in 0..<count {
                let l = CALayer()
                l.cornerRadius = barWidth / 2
                layer?.addSublayer(l)
                bars.append(l)
            }
        }

        required init?(coder: NSCoder) { fatalError() }

        override func layout() {
            super.layout()
            let gap = (bounds.width - barWidth * CGFloat(count)) / CGFloat(count - 1)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (i, l) in bars.enumerated() {
                l.position = CGPoint(x: barWidth / 2 + CGFloat(i) * (barWidth + gap), y: bounds.midY)
                l.bounds.size = CGSize(width: barWidth, height: barWidth)
            }
            CATransaction.commit()
            if animating { startBars() }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil, animating { startBars() }
        }

        func set(color: CGColor, animating on: Bool) {
            bars.forEach { $0.backgroundColor = color }
            guard on != animating else { return }
            animating = on
            on ? startBars() : stopBars()
        }

        private func startBars() {
            guard bounds.height > 0 else { return }
            let reach: [CGFloat] = [0.55, 0.85, 1, 0.8, 0.5]
            for (i, l) in bars.enumerated() {
                let a = CAKeyframeAnimation(keyPath: "bounds.size.height")
                var values = (0..<9).map { _ in max(barWidth, bounds.height * reach[i] * .random(in: 0.25...1)) }
                values.append(values[0])
                a.values = values
                a.calculationMode = .cubic
                a.duration = 2.3 + Double(i) * 0.17
                a.repeatCount = .infinity
                a.isRemovedOnCompletion = false
                l.add(a, forKey: "bars")
            }
        }

        private func stopBars() {
            for l in bars {
                let from = l.presentation()?.bounds.height ?? barWidth
                l.removeAnimation(forKey: "bars")
                let a = CABasicAnimation(keyPath: "bounds.size.height")
                a.fromValue = from
                a.toValue = barWidth
                a.duration = 0.25
                l.add(a, forKey: "settle")
            }
        }
    }
}

/// 끌거나 올리면 도톰해지는 막대 슬라이더.
struct PillSlider: View {
    var value: Double
    var tint: Color = .white
    var label: String
    var onDrag: (Double) -> Void
    var onEnd: (Double) -> Void
    var onActive: (Bool) -> Void

    @State private var hovering = false
    @State private var drag: Double?

    var body: some View {
        GeometryReader { geo in
            let shown = min(max(drag ?? value, 0), 1)
            let thick: CGFloat = drag != nil ? 10 : (hovering ? 8 : 6)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.22))
                Rectangle().fill(tint.opacity(drag != nil || hovering ? 1 : 0.85))
                    .frame(width: geo.size.width * shown)
            }
            .frame(height: thick)
            .clipShape(Capsule())
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        if drag == nil { onActive(true) }
                        let v = min(max(g.location.x / geo.size.width, 0), 1)
                        drag = v
                        onDrag(v)
                    }
                    .onEnded { _ in
                        if let drag { onEnd(drag) }
                        drag = nil
                        onActive(false)
                    }
            )
            .animation(.spring(response: 0.28, dampingFraction: 0.8), value: thick)
        }
        .frame(height: 18)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(Int((drag ?? value) * 100))%")
        .accessibilityAdjustableAction { dir in onEnd(min(max(value + (dir == .increment ? 0.05 : -0.05), 0), 1)) }
    }
}

/// 넘치면 천천히 흐르는 한 줄 글자.
struct Marquee: View {
    var text: String
    var font: Font
    var color: Color
    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    @State private var offset: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let gap: CGFloat = 40
    private var overflows: Bool { textWidth > boxWidth + 1 && boxWidth > 0 }

    var body: some View {
        // 높이는 글자가, 너비는 바깥이 정한다.
        Text(text).font(font).lineLimit(1).hidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(GeometryReader { g in
                Color.clear.onAppear { boxWidth = g.size.width }.onChange(of: g.size.width) { _, w in boxWidth = w }
            })
            .overlay(alignment: .leading) {
                HStack(spacing: gap) {
                    label.background(GeometryReader { g in
                        Color.clear.onAppear { textWidth = g.size.width }.onChange(of: g.size.width) { _, w in textWidth = w }
                    })
                    if overflows, !reduceMotion { label }
                }
                .fixedSize()
                .offset(x: offset)
            }
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [overflows && offset != 0 ? .clear : .black, .black], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 10)
                    Color.black
                    LinearGradient(colors: [.black, overflows ? .clear : .black], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 14)
                }
            }
            .task(id: "\(text)|\(overflows)") { await run() }
            .accessibilityElement()
            .accessibilityLabel(text)
    }

    private var label: some View { Text(text).font(font).foregroundStyle(color).lineLimit(1).fixedSize() }

    private func run() async {
        offset = 0
        guard overflows, !reduceMotion else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
            if Task.isCancelled { return }
            let distance = textWidth + gap
            let seconds = distance / 32
            withAnimation(.linear(duration: seconds)) { offset = -distance }
            try? await Task.sleep(for: .seconds(seconds))
            if Task.isCancelled { return }
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { offset = 0 }
        }
    }
}

/// 서비스 아이콘. 설치된 앱이면 진짜 아이콘을, 아니면 직접 그린다.
struct SourceIcon: View {
    var source: Source
    var size: CGFloat

    var body: some View {
        Group {
            switch source {
            case .youtube: youtube(music: false)
            case .youtubeMusic: youtube(music: true)
            case .appleMusic: appIcon("com.apple.Music") ?? AnyView(fallback)
            case .spotify: appIcon("com.spotify.client") ?? AnyView(spotify)
            case .app(let bundle, _): appIcon(bundle) ?? AnyView(fallback)
            }
        }
        .frame(width: size, height: size)
    }

    private func appIcon(_ bundle: String) -> AnyView? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return nil }
        // 앱 아이콘은 둘레에 여백이 있어 조금 키운다.
        return AnyView(Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
            .resizable().interpolation(.high).scaleEffect(1.18))
    }

    private var fallback: some View {
        Image(systemName: "music.note").resizable().scaledToFit().foregroundStyle(.white).padding(size * 0.1)
    }

    @ViewBuilder private func youtube(music: Bool) -> some View {
        let red = Color(red: 1, green: 0, blue: 0.2)
        if music {
            ZStack {
                Circle().fill(red)
                Circle().stroke(.white, lineWidth: size * 0.05).frame(width: size * 0.56, height: size * 0.56)
                PlayTriangle().fill(.white).frame(width: size * 0.2, height: size * 0.24).offset(x: size * 0.02)
            }
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.2, style: .continuous).fill(red)
                    .frame(width: size, height: size * 0.72)
                PlayTriangle().fill(.white).frame(width: size * 0.27, height: size * 0.32).offset(x: size * 0.025)
            }
        }
    }

    private var spotify: some View {
        ZStack {
            Circle().fill(Color(red: 0.12, green: 0.84, blue: 0.38))
            ForEach(0..<3) { i in
                let w = size * (0.6 - CGFloat(i) * 0.09)
                SpotifyArc().stroke(.black, style: StrokeStyle(lineWidth: size * (0.095 - CGFloat(i) * 0.012), lineCap: .round))
                    .frame(width: w, height: w * 0.2)
                    .offset(x: -size * 0.01, y: size * (-0.15 + CGFloat(i) * 0.155))
            }
        }
    }
}

private struct PlayTriangle: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            p.closeSubpath()
        }
    }
}

private struct SpotifyArc: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.midY - r.height * 0.1))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY), control: CGPoint(x: r.midX + r.width * 0.12, y: r.minY - r.height * 0.55))
        }
    }
}

/// iOS 재생 버튼처럼 누르면 작아지고 뒤에 원이 비친다.
struct ControlButtonStyle: ButtonStyle {
    var diameter: CGFloat = 40

    func makeBody(configuration: Configuration) -> some View { Inner(configuration: configuration, diameter: diameter) }

    private struct Inner: View {
        let configuration: Configuration
        let diameter: CGFloat
        @State private var hovering = false

        var body: some View {
            configuration.label
                .frame(width: diameter, height: diameter)
                .background(Circle().fill(.white.opacity(configuration.isPressed ? 0.2 : (hovering ? 0.1 : 0))))
                .contentShape(Circle())
                .scaleEffect(configuration.isPressed ? 0.86 : 1)
                .animation(.spring(response: 0.25, dampingFraction: 0.65), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.12), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}
