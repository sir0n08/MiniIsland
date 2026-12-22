import AppKit
import Carbon
import SwiftUI

/// 화면 위에 떠 있는 투명 패널. 포커스를 빼앗지 않는다.
final class IslandPanel: NSPanel {
    init(frame: NSRect) {
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false               // 그림자는 SwiftUI가 섬 모양을 따라 그린다
        level = .statusBar + 1          // 메뉴 막대 위
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        ignoresMouseEvents = true       // 섬 바깥은 클릭이 아래 앱으로 통과
    }

    /// 검색 중에만 키보드 입력을 받는다. 평소에는 다른 앱의 입력을 빼앗지 않는다.
    var acceptsKeyboard = false
    override var canBecomeKey: Bool { acceptsKeyboard }
    override var canBecomeMain: Bool { false }
}

/// 비활성 패널에서도 첫 클릭이 바로 버튼에 전달되게 한다. 우클릭하면 앱 메뉴를 띄운다.
final class ClickThroughHostingView<Content: View>: NSHostingView<Content> {
    var makeMenu: (() -> NSMenu)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func rightMouseDown(with event: NSEvent) {
        guard let menu = makeMenu?() else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
}

/// 메뉴 항목이 눌리면 클로저를 부르는 대상.
/// 제네릭 클래스의 @objc 메서드는 메뉴가 찾지 못해 항목이 비활성화되므로, 따로 만든 대상에 맡긴다.
final class MenuAction: NSObject {
    private let handler: () -> Void
    init(_ handler: @escaping () -> Void) { self.handler = handler }
    @objc func run() { handler() }
}

extension NSMenu {
    /// 클로저를 부르는 항목을 더한다.
    @discardableResult
    func addItem(_ title: String, _ handler: @escaping () -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(MenuAction.run), keyEquivalent: "")
        let action = MenuAction(handler)
        item.target = action
        item.representedObject = action   // 메뉴가 떠 있는 동안 대상을 붙잡아 둔다
        addItem(item)
        return item
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panel: IslandPanel!
    private let model = IslandModel()
    private lazy var settings = SettingsWindowController()
    private var monitors: [Any] = []
    private var hoverTimer: Timer?

    private var isInside = false
    private var hoverWork: DispatchWorkItem?

    private var searchHotKeys: [HotKey] = []
    private let mediaKeys = MediaKeyTap()

    private var swipeDistance: CGFloat = 0
    private var swipeFired = false

    /// 패널은 펼친 섬과 그 그림자를 담을 만큼 크게 고정하고, 섬은 그 안에서 모양만 바뀐다.
    private let panelSize = NSSize(width: 640, height: 480)

    func applicationDidFinishLaunching(_ notification: Notification) {
        let screen = Self.targetScreen()
        model.configure(for: screen)

        panel = IslandPanel(frame: panelFrame(on: screen))
        let host = ClickThroughHostingView(rootView: IslandView(model: model))
        host.makeMenu = { [weak self] in self?.contextMenu() ?? NSMenu() }
        panel.contentView = host
        panel.orderFrontRegardless()

        // 마우스 이동은 손쉬운 사용 권한 없이 전역으로 감시할 수 있다.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { [weak self] _ in
            self?.updateHover()
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { [weak self] e in
            self?.updateHover(); return e
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] e in
            self?.handleSwipe(e); return e
        }) { monitors.append(m) }

        registerSearchHotKeys()
        NotificationCenter.default.addObserver(forName: AppSettings.shortcutDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.registerSearchHotKeys()
        }
        // 외부 모니터 연결·해제, 해상도 변경, "주 화면에 표시" 설정 변경 때 섬을 옮긴다.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.relocate()
        }
        NotificationCenter.default.addObserver(forName: AppSettings.layoutDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.relocate()
        }
        // 볼륨·밝기 키를 직접 처리해 시스템 알림 대신 섬만 뜨게 한다(손쉬운 사용 권한 필요).
        mediaKeys.handler = { [weak self] key, fine in
            self?.model.handleMediaKey(key, fine: fine) ?? false
        }
        mediaKeys.start()

        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            self?.handleSearchKey(e) ?? e
        }) { monitors.append(m) }
        // 다른 곳을 클릭해 패널이 키 창이 아니게 되면 검색을 닫는다.
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            self?.endSearch()
        }

        // 마우스가 멈춰 있어도 섬 크기가 바뀌면 다시 판정한다.
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.updateHover() }
    }

    /// 섬 우클릭 메뉴: 타이머 · 뽀모도로 · 선반 · 설정 · 종료.
    private func contextMenu() -> NSMenu {
        let menu = NSMenu()
        let timer = model.timer

        let timerMenu = NSMenu()
        for minutes in [1, 5, 10, 15, 30, 60] {
            timerMenu.addItem("\(minutes)분") { timer.start(minutes: minutes) }
        }
        let timerItem = NSMenuItem(title: "타이머", action: nil, keyEquivalent: "")
        timerItem.submenu = timerMenu
        menu.addItem(timerItem)
        menu.addItem("뽀모도로 시작 (집중 25분 · 휴식 5분)") { timer.startPomodoro() }
        if timer.isActive {
            menu.addItem(timer.isPaused ? "계속" : "일시정지") { timer.togglePause() }
            menu.addItem("타이머 중지") { timer.stop() }
        }
        if !model.shelf.isEmpty {
            menu.addItem(.separator())
            menu.addItem("선반 비우기") { [weak self] in self?.model.shelf.clear() }
        }
        menu.addItem(.separator())
        menu.addItem("설정…") { [weak self] in self?.openSettings() }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "MiniIsland 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: ""))
        return menu
    }

    /// 우클릭 메뉴에서 설정을 고르면 검색을 닫고 설정 창을 띄운다.
    private func openSettings() {
        if model.isSearching { endSearch() }
        settings.show()
    }

    // MARK: 검색

    private func toggleSearch() {
        model.isSearching ? endSearch() : beginSearch()
    }

    private func beginSearch() {
        hoverWork?.cancel()
        model.setSearching(true)
        panel.acceptsKeyboard = true
        panel.ignoresMouseEvents = false
        panel.makeKey()
    }

    /// 결과를 클릭해 열 때는 모델이 먼저 검색을 끄므로, 패널 정리는 항상 한다.
    private func endSearch() {
        model.setSearching(false)
        panel.acceptsKeyboard = false
        if panel.isKeyWindow { panel.resignKey() }
        isInside = false
        updateHover()
    }

    /// 검색 중 ↑↓ 선택, Tab 자동완성, ↩ 열기, ⌘↩ Finder에서 보기, esc 닫기.
    private func handleSearchKey(_ event: NSEvent) -> NSEvent? {
        guard model.isSearching else { return event }
        switch Int(event.keyCode) {
        case kVK_Escape:
            endSearch()
        case kVK_DownArrow:
            model.search.moveSelection(1)
        case kVK_UpArrow:
            model.search.moveSelection(-1)
        case kVK_Tab:
            model.search.acceptCompletion()
        case kVK_Return, kVK_ANSI_KeypadEnter:
            event.modifierFlags.contains(.command) ? model.search.revealSelected() : model.search.openSelected()
            endSearch()
        default:
            return event
        }
        return nil
    }

    // MARK: 마우스

    private func islandRect() -> NSRect {
        let size = model.islandSize
        return NSRect(
            x: panel.frame.midX - size.width / 2,
            y: panel.frame.maxY - size.height,
            width: size.width,
            height: size.height
        ).insetBy(dx: -4, dy: -4)
    }

    /// 마우스가 섬 위에 있을 때만 패널이 클릭을 받는다.
    /// 잠깐 스쳐 지나갈 때 펼쳐지지 않도록 짧게 머문 뒤에 펼친다.
    private func updateHover() {
        if model.isSearching {          // 검색 중에는 섬과 결과 판이 클릭을 받는다
            setIgnoresMouse(false)
            return
        }
        let inside = islandRect().contains(NSEvent.mouseLocation)
        // 섬을 누른 채 밖으로 끌고 나가도 버튼을 놓을 때까지는 클릭을 받는다.
        // 그러지 않으면 놓는 이벤트를 놓쳐 섬이 눌린(줄어든) 채로 남는다.
        let holding = NSEvent.pressedMouseButtons & 1 != 0 && !panel.ignoresMouseEvents
        setIgnoresMouse(!inside && !holding)
        guard inside != isInside else { return }
        isInside = inside
        hoverWork?.cancel()

        if inside {
            let work = DispatchWorkItem { [weak self] in
                self?.model.setExpanded(true)
                if AppSettings.shared.haptics {
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                }
            }
            hoverWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
        } else {
            model.setExpanded(false)
        }
    }

    /// 값이 바뀔 때만 설정한다. 이 속성은 설정할 때마다 창 서버와 통신하므로,
    /// 마우스가 움직일 때마다 같은 값을 다시 넣으면 CPU를 꽤 쓴다.
    private func setIgnoresMouse(_ ignore: Bool) {
        if panel.ignoresMouseEvents != ignore { panel.ignoresMouseEvents = ignore }
    }

    /// 섬 위에서 두 손가락으로 좌우 스와이프하면 다음/이전 곡.
    private func handleSwipe(_ event: NSEvent) {
        guard isInside, model.media.track != nil, event.hasPreciseScrollingDeltas else { return }
        if event.phase == .began {
            swipeDistance = 0
            swipeFired = false
        }
        // 자연스러운 스크롤 설정과 관계없이 손가락이 움직인 방향으로 맞춘다.
        let fingerDX = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
        swipeDistance += fingerDX
        guard !swipeFired, abs(swipeDistance) > 50 else { return }
        swipeFired = true
        swipeDistance < 0 ? model.media.next() : model.media.previous()
        if AppSettings.shared.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
    }

    // MARK: 화면·단축키

    /// 검색 단축키. 시스템 Spotlight 단축키(⌘Space)가 켜져 있으면 시스템이 먼저 가져가므로,
    /// ⌘Space를 쓰려면 시스템 설정에서 그 단축키를 꺼야 한다.
    private func registerSearchHotKeys() {
        searchHotKeys = []   // 이전 등록 해제
        searchHotKeys = AppSettings.shared.searchShortcut.modifierSets.enumerated().map { index, modifiers in
            HotKey(keyCode: UInt32(kVK_Space), modifiers: modifiers, id: UInt32(index + 1)) { [weak self] in self?.toggleSearch() }
        }
    }

    private func panelFrame(on screen: NSScreen) -> NSRect {
        NSRect(
            x: screen.frame.midX - panelSize.width / 2,
            y: screen.frame.maxY - panelSize.height,
            width: panelSize.width,
            height: panelSize.height
        )
    }

    /// 섬을 띄울 화면을 다시 골라 옮긴다.
    private func relocate() {
        let screen = Self.targetScreen()
        model.updateGeometry(for: screen)
        panel.setFrame(panelFrame(on: screen), display: true)
        isInside = false
        updateHover()
    }

    /// 기본은 노치가 있는 내장 화면. "주 화면에 표시"를 켜면 메뉴 막대가 있는 주 화면.
    private static func targetScreen() -> NSScreen {
        if AppSettings.shared.showOnMainDisplay, let main = NSScreen.screens.first { return main }
        return NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
    }
}

// Claude Code 훅으로 실행됐으면 알림만 넘기고 끝낸다(앱을 띄우지 않음).
if CommandLine.arguments.contains(ClaudeCodeBridge.hookArgument) {
    ClaudeCodeBridge.runHook()
}
// Claude Code 상태줄로 실행됐으면 한도만 넘기고 한 줄을 찍고 끝낸다.
if CommandLine.arguments.contains(ClaudeUsage.statusArgument) {
    ClaudeUsage.runStatusLine()
}

let app = NSApplication.shared
#if DEBUG
if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
    app.setActivationPolicy(.accessory)
    Snapshot.run(into: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
}
if let i = CommandLine.arguments.firstIndex(of: "--thumbnail"), i + 1 < CommandLine.arguments.count {
    app.setActivationPolicy(.accessory)
    MainActor.assumeIsolated { Thumbnail.run(to: URL(fileURLWithPath: CommandLine.arguments[i + 1])) }
}
#endif
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)   // Dock 아이콘 없음
app.run()
