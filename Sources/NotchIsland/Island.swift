import AppKit
import SwiftUI

/// 섬의 모양과 크기, 마우스에 따른 상태 전환을 맡는다.
final class Island: ObservableObject {
    enum Mode { case hidden, compact, peek, expanded }

    struct Notch: Equatable {
        var width: CGFloat = 180
        var height: CGFloat = 32
        var isReal = true
    }

    static let drawerRow: CGFloat = 32
    static let maxDrawerRows = 5

    @Published private(set) var mode: Mode = .hidden
    @Published private(set) var hovering = false
    @Published private(set) var drawerOpen = false
    @Published var notch = Notch()

    /// 슬라이더를 끄는 동안에는 마우스가 벗어나도 접지 않는다.
    var dragging = false { didSet { if !dragging { pointerMoved() } } }

    let player: Player
    let audio: AudioOutput
    let settings: Settings
    /// 화면 좌표계에서 섬의 위쪽 가운데 점
    var anchor = CGPoint.zero
    var onHitChange: ((Bool) -> Void)?

    private var openWork: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?
    private var peekWork: DispatchWorkItem?
    private var retireWork: DispatchWorkItem?
    private var retired = false
    private var exitTimer: Timer?
    private let pinned = ProcessInfo.processInfo.environment["NOTCH_ISLAND_PIN"]

    init(player: Player, audio: AudioOutput, settings: Settings) {
        self.player = player
        self.audio = audio
        self.settings = settings
        player.onChange = { [weak self] in self?.playbackChanged() }
        player.onTrackChange = { [weak self] in self?.peek() }
        applyPin()
    }

    // MARK: 크기

    var wing: CGFloat { notch.height + 8 }

    /// 위쪽 모서리의 바깥으로 휘는 부분(flare)을 뺀 몸통 크기
    var size: CGSize { size(for: mode) }

    func size(for mode: Mode) -> CGSize {
        let (w, h) = (notch.width, notch.height)
        switch mode {
        case .hidden: return CGSize(width: w - 4, height: h - 2)
        case .compact:
            let grow: CGFloat = hovering ? 6 : 0
            return CGSize(width: w + wing * 2 + grow * 2, height: h + grow / 2)
        case .peek: return CGSize(width: w + wing * 2 + 24, height: h + 30)
        case .expanded:
            guard player.hasMedia else { return CGSize(width: max(w + 150, 330), height: h + 92) }
            var height = h + 158
            if drawerOpen {
                height += 12 + 34 + CGFloat(min(audio.devices.count, Self.maxDrawerRows)) * Self.drawerRow
            }
            return CGSize(width: max(w + 200, 380), height: height)
        }
    }

    var topRadius: CGFloat { mode == .expanded ? 14 : 6 }
    var bottomRadius: CGFloat {
        switch mode {
        case .hidden: 9
        case .compact: 11
        case .peek: 18
        case .expanded: 34
        }
    }

    // MARK: 상태 전환

    private var resting: Mode { player.hasMedia && !retired ? .compact : .hidden }

    static let openSpring = Animation.spring(response: 0.42, dampingFraction: 0.76)
    static let closeSpring = Animation.spring(response: 0.38, dampingFraction: 0.9)

    private func go(_ new: Mode) {
        guard pinned == nil, new != mode else { return }
        withAnimation(new == .expanded || new == .peek ? Self.openSpring : Self.closeSpring) {
            mode = new
            if new != .expanded { drawerOpen = false }
        }
        pointerMoved()
    }

    func expand() {
        openWork?.cancel()
        peekWork?.cancel()
        go(.expanded)
    }

    func collapse() { go(resting) }

    func toggleDrawer() { withAnimation(Self.openSpring) { drawerOpen.toggle() } }

    private func playbackChanged() {
        retireWork?.cancel()
        retired = false
        if player.hasMedia, !player.playing {
            // 멈춘 채로 1분이 지나면 노치 안으로 들어간다.
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.retired = true
                if self.mode == .compact { self.collapse() }
            }
            retireWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 60, execute: work)
        }
        if mode != .expanded, mode != .peek { collapse() }
    }

    private func peek() {
        guard settings.peekOnTrackChange, player.playing, mode != .expanded else { return }
        peekWork?.cancel()
        go(.peek)
        let work = DispatchWorkItem { [weak self] in
            if self?.mode == .peek { self?.collapse() }
        }
        peekWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8, execute: work)
    }

    // MARK: 마우스

    private var hitRect: CGRect {
        let s = mode == .hidden ? CGSize(width: notch.width, height: notch.height) : size
        // 화면 맨 위 픽셀까지 포함하도록 위로 조금 넓힌다.
        return CGRect(x: anchor.x - s.width / 2, y: anchor.y - s.height, width: s.width, height: s.height + 4)
    }

    func pointerMoved() {
        guard pinned == nil else { return }
        let inside = hitRect.contains(NSEvent.mouseLocation)
        if inside {
            closeWork?.cancel()
            closeWork = nil
        }
        if inside != hovering {
            // 창을 끌고 지나가는 중이면 반응하지 않는다.
            if inside, NSEvent.pressedMouseButtons != 0 { return }
            withAnimation(Self.closeSpring) { hovering = inside }
            onHitChange?(inside)
            inside ? entered() : openWork?.cancel()
        }
        if !inside, mode == .expanded, !dragging, closeWork == nil {
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.closeWork = nil
                if !self.dragging, !self.hovering { self.collapse() }
            }
            closeWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: work)
        }
    }

    private func entered() {
        // 우리 창 위에서는 전역 마우스 이벤트가 오지 않을 수 있어 나갈 때까지만 짧게 확인한다.
        exitTimer?.invalidate()
        exitTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] t in
            guard let self else { return t.invalidate() }
            self.pointerMoved()
            if !self.hovering { t.invalidate() }
        }
        guard mode != .expanded, settings.expandOnHover else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.hovering, self.mode != .expanded else { return }
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            self.expand()
        }
        openWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: work)
    }

    // MARK: 화면 점검용 고정 (NOTCH_ISLAND_PIN=compact|peek|expanded|drawer)

    private func applyPin() {
        guard let pinned else { return }
        switch pinned {
        case "compact": mode = .compact
        case "peek": mode = .peek
        case "expanded": mode = .expanded
        case "drawer": mode = .expanded; drawerOpen = true
        default: break
        }
    }
}

final class Settings: ObservableObject {
    @Published var expandOnHover: Bool { didSet { UserDefaults.standard.set(expandOnHover, forKey: "expandOnHover") } }
    @Published var peekOnTrackChange: Bool { didSet { UserDefaults.standard.set(peekOnTrackChange, forKey: "peek") } }

    init() {
        UserDefaults.standard.register(defaults: ["expandOnHover": true, "peek": true])
        expandOnHover = UserDefaults.standard.bool(forKey: "expandOnHover")
        peekOnTrackChange = UserDefaults.standard.bool(forKey: "peek")
    }
}
