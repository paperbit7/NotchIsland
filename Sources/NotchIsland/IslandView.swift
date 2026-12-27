import SwiftUI

struct IslandView: View {
    @ObservedObject var island: Island
    @ObservedObject var player: Player
    @ObservedObject var audio: AudioOutput

    private var expanded: Bool { island.mode == .expanded }
    private var showsMedia: Bool { player.hasMedia && island.mode != .hidden }
    private let inset: CGFloat = 22

    var body: some View {
        let size = island.size
        let shape = NotchShape(top: island.topRadius, bottom: island.bottomRadius)

        ZStack(alignment: .top) {
            shape.fill(.black)
                .shadow(color: .black.opacity(expanded ? 0.45 : 0), radius: 16, y: 6)

            ZStack(alignment: .topLeading) {
                if expanded {
                    Group {
                        if player.hasMedia { nowPlaying } else { launcher }
                    }
                    .frame(width: island.size(for: .expanded).width)
                    .transition(.modifier(active: Blur(on: true), identity: Blur(on: false)))
                }
                if island.mode == .peek { peek }
                if showsMedia {
                    artwork
                    waveform
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipShape(shape)
        }
        .frame(width: size.width, height: size.height)
        .opacity(island.mode == .hidden && !island.notch.isReal ? 0 : 1)
        .contentShape(shape)
        .onTapGesture { if !expanded { island.expand() } }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    // MARK: 접힌 상태와 펼친 상태를 오가는 요소

    private var artSize: CGSize {
        guard expanded else { return CGSize(width: island.notch.height - 10, height: island.notch.height - 10) }
        // 유튜브 썸네일은 가로로 길게 보여준다.
        let ratio = player.artwork.map { $0.size.width / max($0.size.height, 1) } ?? 1
        return CGSize(width: 56 * min(max(ratio, 1), 16 / 9), height: 56)
    }

    private var artwork: some View {
        let s = artSize
        let pad = (island.size.height - s.height) / 2
        return Button { expanded ? player.openSource() : island.expand() } label: {
            ZStack {
                if let image = player.artwork {
                    Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
                        .id(player.artworkID)
                        .transition(.opacity)
                } else {
                    Rectangle().fill(.white.opacity(0.14))
                    SourceIcon(source: player.source, size: s.height * 0.6)
                }
            }
            .frame(width: s.width, height: s.height)
            .clipShape(RoundedRectangle(cornerRadius: expanded ? 11 : 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .scaleEffect(player.playing || !expanded ? 1 : 0.92)
        .animation(.spring(response: 0.4, dampingFraction: 0.7), value: player.playing)
        .offset(x: expanded ? inset : (island.mode == .compact ? min(pad, 9) : 9),
                y: expanded ? island.notch.height + 6 : (island.mode == .compact ? pad : 5))
        .help("\(player.source.name) 열기")
        .accessibilityLabel("\(player.source.name) 열기")
        .transition(.scale(scale: 0.4).combined(with: .opacity))
    }

    private var waveform: some View {
        let h: CGFloat = expanded ? 20 : 17
        let w: CGFloat = expanded ? 22 : 19
        let row = island.mode == .compact ? island.size.height : island.notch.height
        return Waveform(playing: player.playing, tint: player.tint)
            .frame(width: w, height: h)
            .opacity(player.playing ? 1 : 0.55)
            .offset(x: island.size.width - w - (expanded ? inset : 12), y: (row - h) / 2 + (expanded ? 3 : 0))
            .transition(.scale(scale: 0.4).combined(with: .opacity))
            .accessibilityHidden(true)
    }

    private var peek: some View {
        HStack(spacing: 6) {
            Text(player.title).fontWeight(.semibold).foregroundStyle(.white)
            if !player.artist.isEmpty { Text(player.artist).foregroundStyle(.white.opacity(0.6)) }
        }
        .font(.system(size: 12))
        .lineLimit(1)
        .padding(.horizontal, 18)
        .frame(width: island.size.width, height: 26)
        .offset(y: island.notch.height)
        .transition(.modifier(active: Blur(on: true), identity: Blur(on: false)))
    }

    // MARK: 펼친 화면

    private var nowPlaying: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                SourceIcon(source: player.source, size: 14)
                Text(player.source.name).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                Spacer()
            }
            .lineLimit(1)
            .frame(height: island.notch.height)
            .offset(y: 3)

            VStack(alignment: .leading, spacing: 2) {
                Marquee(text: player.title, font: .system(size: 15, weight: .semibold), color: .white)
                if !player.artist.isEmpty {
                    Marquee(text: player.artist, font: .system(size: 13), color: .white.opacity(0.6))
                }
            }
            .padding(.leading, artSize.width + 12)
            .frame(height: 56)
            .padding(.top, 6)

            progress.padding(.top, 10)
            controls.padding(.top, 2)
            if island.drawerOpen { drawer.padding(.top, 8).transition(.modifier(active: Blur(on: true), identity: Blur(on: false))) }
        }
        .padding(.horizontal, inset)
    }

    private var progress: some View {
        ProgressRow(player: player, onActive: { island.dragging = $0 })
    }

    private var controls: some View {
        HStack(spacing: 0) {
            Button { player.skip(by: -10) } label: { Image(systemName: "gobackward.10").font(.system(size: 17, weight: .medium)) }
                .help("10초 뒤로").accessibilityLabel("10초 뒤로")
                .disabled(player.duration <= 0)
                .opacity(player.duration > 0 ? 1 : 0.35)
            Spacer()
            Button { player.previous() } label: { Image(systemName: "backward.fill").font(.system(size: 21)) }
                .help("이전").accessibilityLabel("이전")
            Spacer()
            Button { player.toggle() } label: {
                Image(systemName: player.playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 29))
                    .contentTransition(.symbolEffect(.replace.downUp))
            }
            .buttonStyle(ControlButtonStyle(diameter: 46))
            .help(player.playing ? "일시정지" : "재생").accessibilityLabel(player.playing ? "일시정지" : "재생")
            Spacer()
            Button { player.next() } label: { Image(systemName: "forward.fill").font(.system(size: 21)) }
                .help("다음").accessibilityLabel("다음")
            Spacer()
            Button { island.toggleDrawer() } label: {
                Image(systemName: "airplayaudio").font(.system(size: 17, weight: .medium))
                    .foregroundStyle(island.drawerOpen ? player.tint : .white)
            }
            .help("음량과 출력 장치").accessibilityLabel("음량과 출력 장치")
        }
        .buttonStyle(ControlButtonStyle())
        .foregroundStyle(.white)
        .frame(height: 46)
    }

    private var drawer: some View {
        VStack(spacing: 4) {
            HStack(spacing: 10) {
                Image(systemName: "speaker.fill").font(.system(size: 11))
                PillSlider(value: audio.volume, label: "음량",
                           onDrag: audio.setVolume, onEnd: audio.setVolume, onActive: { island.dragging = $0 })
                Image(systemName: "speaker.wave.3.fill").font(.system(size: 11))
            }
            .foregroundStyle(.white.opacity(0.6))
            .opacity(audio.canSetVolume ? 1 : 0.35)
            .disabled(!audio.canSetVolume)
            .frame(height: 30)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(audio.devices) { d in DeviceRow(device: d, selected: d.id == audio.current) { audio.select(d) } }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: CGFloat(min(audio.devices.count, Island.maxDrawerRows)) * Island.drawerRow)
        }
    }

    /// 재생 중인 것이 없을 때
    private var launcher: some View {
        HStack(spacing: 0) {
            ForEach([Source.appleMusic, .youtube, .spotify], id: \.name) { s in
                Button {
                    Launcher.open(s)
                    island.collapse()
                } label: {
                    VStack(spacing: 7) {
                        SourceIcon(source: s, size: 34).frame(height: 36)
                        Text(s.name).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("\(s.name) 열기")
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, island.notch.height + 12)
    }
}

private struct ProgressRow: View {
    @ObservedObject var player: Player
    var onActive: (Bool) -> Void
    @State private var scrub: Double?

    var body: some View {
        if player.duration > 0 {
            TimelineView(.periodic(from: .now, by: player.playing ? 0.5 : 60)) { ctx in
                let pos = scrub.map { $0 * player.duration } ?? player.position(at: max(ctx.date, Date()))
                HStack(spacing: 10) {
                    Text(format(pos)).frame(width: width, alignment: .leading)
                    PillSlider(value: pos / player.duration, tint: .white, label: "재생 위치",
                               onDrag: { scrub = $0 },
                               onEnd: { player.seek(to: $0 * player.duration); scrub = nil },
                               onActive: onActive)
                    Text("-" + format(player.duration - pos)).frame(width: width, alignment: .trailing)
                }
            }
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.6))
        } else {
            HStack(spacing: 10) {
                Capsule().fill(.white.opacity(0.22)).frame(height: 6)
                Text("실시간").font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                Capsule().fill(.white.opacity(0.22)).frame(height: 6)
            }
            .frame(height: 18)
        }
    }

    private var width: CGFloat { player.duration >= 3600 ? 52 : 36 }

    private func format(_ s: Double) -> String {
        let t = Int(max(s, 0).rounded(.down))
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
}

private struct DeviceRow: View {
    var device: AudioOutput.Device
    var selected: Bool
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: device.symbol).font(.system(size: 13)).frame(width: 22)
                Text(device.name).font(.system(size: 13)).lineLimit(1)
                Spacer()
                if selected { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }
            }
            .foregroundStyle(.white.opacity(selected ? 1 : 0.7))
            .padding(.horizontal, 8)
            .frame(height: Island.drawerRow)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white.opacity(hovering ? 0.1 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.65), value: configuration.isPressed)
    }
}

/// 다이나믹 아일랜드처럼 흐려지며 나타나고 사라지는 전환
private struct Blur: ViewModifier {
    var on: Bool
    func body(content: Content) -> some View {
        content.blur(radius: on ? 10 : 0).opacity(on ? 0 : 1).scaleEffect(on ? 0.9 : 1, anchor: .top)
    }
}
