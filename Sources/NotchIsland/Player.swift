import AppKit
import SwiftUI

/// 현재 재생 상태. 화면은 이것만 본다.
final class Player: ObservableObject {
    @Published private(set) var title = ""
    @Published private(set) var artist = ""
    @Published private(set) var playing = false
    @Published private(set) var duration: Double = 0
    @Published private(set) var artwork: NSImage?
    @Published private(set) var artworkID = ""
    @Published private(set) var tint: Color = Color(white: 0.92)
    @Published private(set) var source: Source = .appleMusic

    /// 곡이 바뀌었을 때 / 재생 여부나 곡 유무가 바뀌었을 때
    var onTrackChange: (() -> Void)?
    var onChange: (() -> Void)?

    var hasMedia: Bool { !title.isEmpty }

    private let bridge = MediaBridge()
    private var bundle = ""
    private var elapsed: Double = 0
    private var elapsedAt = Date()
    private var rate: Double = 1
    private var seekGuard: (target: Double, until: Date)?
    private var toggleGuard: (value: Bool, until: Date)?
    private var pendingArt: (hash: String, image: NSImage, tint: Color)?
    private var wantedArt: String?

    func start() {
        bridge.onState = { [weak self] in self?.apply($0) }
        bridge.onArtwork = { [weak self] in self?.receiveArtwork($0, $1) }
        bridge.start()
    }

    func stop() { bridge.stop() }

    func position(at date: Date) -> Double {
        let p = playing ? elapsed + date.timeIntervalSince(elapsedAt) * rate : elapsed
        return duration > 0 ? min(max(p, 0), duration) : max(p, 0)
    }

    // MARK: 조작

    func toggle() {
        elapsed = position(at: Date())
        elapsedAt = Date()
        playing.toggle()
        toggleGuard = (playing, Date().addingTimeInterval(0.8))
        bridge.send(.toggle)
        onChange?()
    }

    func next() { bridge.send(.next) }
    func previous() { bridge.send(.previous) }

    func seek(to seconds: Double) {
        let t = duration > 0 ? min(max(seconds, 0), duration) : max(seconds, 0)
        elapsed = t
        elapsedAt = Date()
        seekGuard = (t, Date().addingTimeInterval(1.2))
        objectWillChange.send()
        bridge.seek(to: t)
    }

    func skip(by seconds: Double) { seek(to: position(at: Date()) + seconds) }

    /// 재생 중인 앱(브라우저면 그 탭)을 앞으로 가져온다.
    func openSource() {
        if BrowserTabs.supports(bundle) {
            let b = bundle
            BrowserTabs.find(title: title, in: b, focus: true) { url in
                if url == nil { Launcher.activate(bundle: b) }
            }
        } else {
            Launcher.activate(bundle: bundle)
        }
    }

    // MARK: 수신

    private func apply(_ s: MediaBridge.State) {
        let now = Date()
        let newTitle = s.title ?? ""
        let newArtist = s.artist ?? ""
        let changed = newTitle != title || newArtist != artist

        var isPlaying = s.playing
        if let g = toggleGuard {
            if now < g.until, isPlaying != g.value { isPlaying = g.value } else { toggleGuard = nil }
        }

        let reported = s.elapsed ?? 0
        let reportedAt = s.timestamp.map { Date(timeIntervalSince1970: $0) } ?? now
        // 재생 중인데 속도가 0이면 버퍼링이므로 막대도 멈춰 둔다.
        let r = s.playing ? (s.rate ?? 1) : 1
        var acceptTime = true
        if let g = seekGuard, !changed, now < g.until {
            // 탐색 직후에 도착하는 옛 위치는 무시한다.
            let p = isPlaying ? reported + now.timeIntervalSince(reportedAt) * r : reported
            acceptTime = abs(p - g.target) < 2
        }
        if changed { seekGuard = nil }
        if acceptTime {
            elapsed = reported
            elapsedAt = reportedAt
            rate = r
        }

        if title != newTitle { title = newTitle }
        if artist != newArtist { artist = newArtist }
        let d = s.duration ?? 0
        if duration != d { duration = d }
        let playingChanged = playing != isPlaying
        if playingChanged { playing = isPlaying }

        let newBundle = s.parent ?? s.bundle ?? ""
        if changed || newBundle != bundle {
            bundle = newBundle
            resolveSource(app: s.app)
        }

        wantedArt = s.art
        showArtworkIfReady()
        if s.art == nil, changed {
            artwork = nil
            artworkID = ""
            tint = Color(white: 0.92)
        }

        objectWillChange.send()
        if changed || playingChanged { onChange?() }
        if changed, !newTitle.isEmpty { onTrackChange?() }
    }

    private func receiveArtwork(_ hash: String, _ data: Data) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let image = NSImage(data: data) else { return }
            let tint = Artwork.tint(of: image)
            DispatchQueue.main.async {
                self?.pendingArt = (hash, image, tint)
                self?.showArtworkIfReady()
            }
        }
    }

    private func showArtworkIfReady() {
        guard let p = pendingArt, p.hash == wantedArt, p.hash != artworkID else { return }
        withAnimation(.easeInOut(duration: 0.35)) {
            artwork = p.image
            artworkID = p.hash
            tint = p.tint
        }
    }

    private func resolveSource(app: String?) {
        switch bundle {
        case "com.apple.Music": source = .appleMusic
        case "com.spotify.client": source = .spotify
        default:
            let name = app ?? Launcher.name(of: bundle) ?? "재생 중"
            // YouTube 를 앱으로 설치한 경우(PWA)
            if name == "YouTube" { source = .youtube; return }
            if name == "YouTube Music" { source = .youtubeMusic; return }
            if name == "Spotify" { source = .spotify; return }

            let fallback = Source.app(bundle: bundle, name: name)
            guard BrowserTabs.supports(bundle), !title.isEmpty else { source = fallback; return }
            if !source.isWeb { source = fallback }
            let (b, t) = (bundle, title)
            BrowserTabs.find(title: t, in: b, focus: false) { [weak self] url in
                guard let self, self.bundle == b, self.title == t else { return }
                self.source = url.flatMap(Source.from(url:)) ?? fallback
            }
        }
    }
}

private extension Source {
    /// 브라우저 탭에서 온 것으로 이미 판별된 상태면, 다음 영상에서 아이콘이 깜빡이지 않게 유지한다.
    var isWeb: Bool { self == .youtube || self == .youtubeMusic }
}

enum Launcher {
    static func activate(bundle: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    static func name(of bundle: String) -> String? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)
            .map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") }
    }

    static func open(_ source: Source) {
        switch source {
        case .appleMusic: activate(bundle: "com.apple.Music")
        case .spotify:
            if NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client") != nil {
                activate(bundle: "com.spotify.client")
            } else {
                NSWorkspace.shared.open(URL(string: "https://open.spotify.com")!)
            }
        case .youtube: NSWorkspace.shared.open(URL(string: "https://www.youtube.com")!)
        case .youtubeMusic: NSWorkspace.shared.open(URL(string: "https://music.youtube.com")!)
        case .app(let bundle, _): activate(bundle: bundle)
        }
    }
}
