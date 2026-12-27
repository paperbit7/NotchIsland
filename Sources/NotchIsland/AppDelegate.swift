import AppKit
import ServiceManagement
import SwiftUI

final class NotchPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // 메뉴 막대 위에 그대로 놓이도록 시스템의 위치 보정을 막는다.
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
}

final class IslandHostingView: NSHostingView<IslandView> {
    var menuProvider: (() -> NSMenu)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var safeAreaInsets: NSEdgeInsets { .init() }
    override func menu(for event: NSEvent) -> NSMenu? { menuProvider?() }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let player = Player()
    private let audio = AudioOutput()
    private let settings = Settings()
    private lazy var island = Island(player: player, audio: audio, settings: settings)
    private let panel = NotchPanel()
    private var statusItem: NSStatusItem!
    private var monitors: [Any] = []

    func applicationDidFinishLaunching(_ note: Notification) {
        let view = IslandHostingView(rootView: IslandView(island: island, player: player, audio: audio))
        view.menuProvider = { [weak self] in self?.makeMenu() ?? NSMenu() }
        panel.contentView = view
        island.onHitChange = { [weak self] inside in self?.panel.ignoresMouseEvents = !inside }

        place()
        panel.orderFrontRegardless()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.place() }

        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseUp]
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: moves) { [weak self] _ in self?.island.pointerMoved() } as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: moves) { [weak self] e in
            self?.island.pointerMoved()
            return e
        } as Any)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: "NotchIsland")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        player.start()
    }

    func applicationWillTerminate(_ note: Notification) { player.stop() }

    /// 노치가 있는 화면을 우선하고, 없으면 주 화면 위쪽에 가상의 노치를 둔다.
    private func place() {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.screens.first else { return }
        let f = screen.frame
        var notch = Island.Notch(width: 120, height: max(f.maxY - screen.visibleFrame.maxY, 24), isReal: false)
        var midX = f.midX
        if let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea, screen.safeAreaInsets.top > 0 {
            notch = .init(width: r.minX - l.maxX, height: screen.safeAreaInsets.top, isReal: true)
            midX = (l.maxX + r.minX) / 2
        }
        if island.notch != notch { island.notch = notch }
        island.anchor = CGPoint(x: midX, y: f.maxY)
        let size = CGSize(width: max(notch.width + 260, 460), height: 460)
        panel.setFrame(CGRect(x: midX - size.width / 2, y: f.maxY - size.height, width: size.width, height: size.height), display: true)
    }

    // MARK: 메뉴 (메뉴 막대 아이콘, 섬 우클릭)

    func menuNeedsUpdate(_ menu: NSMenu) { fill(menu) }

    private func makeMenu() -> NSMenu {
        let m = NSMenu()
        fill(m)
        return m
    }

    private func fill(_ menu: NSMenu) {
        menu.removeAllItems()
        for (title, source) in [("Apple Music 열기", Source.appleMusic), ("YouTube 열기", .youtube), ("Spotify 열기", .spotify)] {
            menu.addItem(Item(title) { Launcher.open(source) })
        }
        menu.addItem(.separator())
        menu.addItem(Item("마우스를 올리면 펼치기", on: settings.expandOnHover) { [settings] in settings.expandOnHover.toggle() })
        menu.addItem(Item("곡이 바뀌면 제목 보여주기", on: settings.peekOnTrackChange) { [settings] in settings.peekOnTrackChange.toggle() })
        menu.addItem(Item("로그인할 때 자동으로 열기", on: SMAppService.mainApp.status == .enabled) { Self.toggleLoginItem() })
        menu.addItem(.separator())
        menu.addItem(Item("NotchIsland 종료") { NSApp.terminate(nil) })
    }

    private static func toggleLoginItem() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            let alert = NSAlert()
            alert.messageText = "자동 실행 설정을 바꾸지 못했습니다"
            alert.informativeText = error.localizedDescription
            NSApp.activate()
            alert.runModal()
        }
    }
}

private final class Item: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, on: Bool = false, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
        state = on ? .on : .off
    }

    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { run() }
}
