import AppKit
import SwiftUI

/// 잠깐 나타났다 사라지는 시스템 이벤트.
enum Toast: Equatable {
    case charging(percent: Int)
    case lowBattery(percent: Int)
    /// 입력 소스 전환. badge는 "한"·"A" 같은 한 글자, name은 입력기 이름.
    case inputSource(badge: String, name: String)
    case unlocked
    case volume(level: Float, muted: Bool, symbol: String?)
    case brightness(level: Float)
    case device(name: String, symbol: String, connected: Bool)
    /// Claude Code가 응답을 마쳤거나 입력을 기다림. project는 작업 폴더 이름.
    case claude(event: ClaudeCodeBridge.Event, project: String)
    /// 타이머·뽀모도로 단계가 끝남.
    case timer(title: String, symbol: String)
    /// Claude 사용 한도가 기준을 넘음. window는 "5시간"·"주간".
    case claudeLimit(window: String, percent: Int)
}

/// compact 상태에서 노치 좌우에 보여줄 것.
enum Activity: Equatable {
    /// Android 폰에 걸려 온 전화(울리는 중·통화 중).
    case call
    case toast(Toast)
    case timer
    case media

    /// 같은 종류끼리 값만 바뀌면(볼륨 조절 등) 뷰를 갈아끼우지 않고 내용만 움직인다.
    var kind: String {
        switch self {
        case .call: "call"
        case .media: "media"
        case .timer: "timer"
        case .toast(.claude(let event, let project)): "claude-\(event.rawValue)-\(project)"
        case .toast(.timer(let title, _)): "timerDone-\(title)"
        case .toast(.claudeLimit(let window, _)): "claudeLimit-\(window)"
        case .toast(.charging): "charging"
        case .toast(.lowBattery): "lowBattery"
        case .toast(.inputSource): "inputSource"
        case .toast(.unlocked): "unlocked"
        case .toast(.volume): "volume"
        case .toast(.brightness): "brightness"
        case .toast(.device(let name, _, let connected)): "device-\(name)-\(connected)"
        }
    }
}

@Observable
final class IslandModel {
    private(set) var isExpanded = false
    private(set) var isSearching = false
    private(set) var toast: Toast?

    let power = PowerMonitor()
    let media = NowPlaying()
    let volume = VolumeMonitor()
    let search = SpotlightSearch()
    let timer = FocusTimer()
    let shelf = FileShelf()
    let phone = PhoneBridge.shared
    let usage = ClaudeUsage()
    @ObservationIgnored private let bluetooth = BluetoothMonitor()
    @ObservationIgnored private let brightness = BrightnessMonitor()
    @ObservationIgnored private let inputSource = InputSourceMonitor()
    @ObservationIgnored private let menuBar = MenuBarMonitor()

    /// 파일을 끌어 섬 위에 올려놓은 동안 true. 선반 자리를 열어 둔다.
    private(set) var isDropTargeted = false

    /// 앞 앱의 메뉴가 노치 옆 섬 자리까지 차 있는지.
    private(set) var menuBarCrowded = false

    let settings = AppSettings.shared
    /// 섬을 띄운 화면.
    @ObservationIgnored private(set) var screen: NSScreen?

    private(set) var hasNotch = false
    private(set) var notchSize = CGSize(width: 180, height: 32)

    @ObservationIgnored private var toastWork: DispatchWorkItem?
    @ObservationIgnored private var toastDuration: TimeInterval = 0
    /// 다른 알림이 떠 있는 동안 들어온 알림. 앞 알림이 끝나면 차례로 띄운다.
    @ObservationIgnored private var toastQueue: [(toast: Toast, duration: TimeInterval)] = []
    /// 앞 알림이 끝나고 잠깐 쉬는 동안 띄울 차례인 알림. 그 사이 다른 알림이 끼어들면 대기열로 되돌린다.
    @ObservationIgnored private var pendingToast: (toast: Toast, duration: TimeInterval)?

    /// 전화 > 일시 알림 > 타이머 > 재생 중인 음악 순으로 노치 옆에 보인다.
    var activity: Activity? {
        if phone.call != nil { return .call }
        if let toast { return .toast(toast) }
        if timer.isActive { return .timer }
        if media.track != nil && media.isPlaying && !(menuBarCrowded && settings.hidesWhenMenuBarCrowded) { return .media }
        return nil
    }

    // MARK: 기하
    // 2026 MacBook Pro(PROLED XDR) 실기기 사진을 기준으로 한 크기(메뉴 글자 13pt를 잣대로 환산):
    // 음악 섬 ≈ 210×110pt, 앨범 아트 ≈ 38pt, 모서리 반지름 ≈ 19pt, 안쪽 여백 ≈ 12pt.
    // 노치 Mac은 위쪽 노치 띠 때문에 섬이 더 길쭉해 보이므로, 폭은 실기기보다 넓은 290pt로 잡는다.
    // 실기기는 화면 위에서 살짝 떠 있지만, 노치 Mac은 노치가 화면 끝에 붙어 있으므로
    // 위쪽은 평평하게 화면 끝에 붙이고 아래 모서리만 둥글게 한다.

    static let expandedWidth: CGFloat = 290
    static let expandedRadius: CGFloat = 20
    /// 위쪽 좌우가 베젤로 오목하게 이어지는 곡선의 반지름(실제 노치처럼).
    static let topFlareRadius: CGFloat = 5
    static let expandedPadding: CGFloat = 12

    static let mediaHeight: CGFloat = 102
    static let timerRowHeight: CGFloat = 56
    static let shelfRowHeight: CGFloat = 76
    static let callRowHeight: CGFloat = 52
    static let usageRowHeight: CGFloat = 44

    /// 펼친 섬에 이 줄을 보일지. 보일 내용이 있고, 설정에서 끄지 않았을 때.
    func shows(_ row: AppSettings.ExpandedRow) -> Bool {
        guard settings.isShown(row) else { return false }
        switch row {
        case .call: return phone.call != nil
        case .media: return media.track != nil
        case .timer: return timer.isActive
        case .usage: return usage.hasData
        // 파일이 있거나, 파일을 끌어 올려놓은 동안.
        case .shelf: return !shelf.isEmpty || isDropTargeted
        }
    }

    /// 노치 아래로 늘어나는 높이. 전화 · 음악 · 타이머 · 한도 · 선반 줄을 차례로 쌓는다.
    /// 아무것도 없으면 살짝만 내려온다.
    var expandedContentHeight: CGFloat {
        var height: CGFloat = 0
        if shows(.call) { height += Self.callRowHeight }
        if shows(.media) { height += Self.mediaHeight }
        if shows(.timer) { height += Self.timerRowHeight }
        if shows(.usage) { height += Self.usageRowHeight }
        if shows(.shelf) { height += Self.shelfRowHeight }
        return height == 0 ? 8 : height
    }

    var hasExpandedContent: Bool { expandedContentHeight > 8 }

    // Spotlight: 실기기는 검색창이 섬 안에 들어가고, 결과는 섬 아래 별도의 유리 판에 뜬다.
    // 노치 Mac에서는 노치 아래 줄에 검색창을 둔다. 실기기 검색 섬 ≈ 380pt 폭.
    static let searchWidth: CGFloat = 450
    static let searchFieldHeight: CGFloat = 46
    static let resultRowHeight: CGFloat = 52
    static let resultsGap: CGFloat = 8
    static let resultsPadding: CGFloat = 8

    /// 섬 아래 결과 판의 높이. 결과가 없으면 0.
    var resultsHeight: CGFloat {
        guard isSearching, !search.results.isEmpty else { return 0 }
        return CGFloat(search.results.count) * Self.resultRowHeight + 2 * Self.resultsPadding
    }

    /// 섬 크기.
    var islandSize: CGSize {
        if isSearching {
            return CGSize(width: Self.searchWidth, height: notchSize.height + Self.searchFieldHeight)
        }
        if isExpanded {
            return CGSize(width: Self.expandedWidth, height: notchSize.height + expandedContentHeight)
        }
        if let activity {
            return CGSize(width: notchSize.width + 2 * sideWidth(for: activity), height: notchSize.height)
        }
        return notchSize
    }

    var bottomRadius: CGFloat {
        if isSearching { return Self.searchFieldHeight / 2 }
        if isExpanded { return hasExpandedContent ? Self.expandedRadius : notchSize.height / 2 }
        if activity != nil { return notchSize.height / 2 - 2 }
        return min(10, notchSize.height / 2)
    }

    /// 노치 좌우로 늘어나는 폭. 내용에 꼭 맞게 최소로 잡는다.
    func sideWidth(for activity: Activity) -> CGFloat {
        switch activity {
        case .call: phone.call.map { $0.showsTitleCompact ? Self.fittedSide(for: $0.title) : 66 } ?? 66
        case .media: 38
        case .timer: 66
        case .toast(.claude): 80
        case .toast(.claudeLimit(let window, let percent)): Self.fittedSide(for: "\(window) \(percent)%")
        case .toast(.timer): 120
        case .toast(.charging), .toast(.lowBattery): 64
        case .toast(.inputSource): 96
        case .toast(.unlocked): 36
        case .toast(.volume), .toast(.brightness): 84
        case .toast(.device(let name, _, let connected)): Self.fittedSide(for: connected ? name : "연결 해제")
        }
    }

    /// 노치 오른쪽 글자 폭에 꼭 맞는 옆 폭. 오른쪽 여백(11)과 노치 쪽 틈(10)을 더하고, 긴 이름은 잘리게 상한을 둔다.
    private static func fittedSide(for text: String) -> CGFloat {
        min(150, max(44, textWidth(text) + 21))
    }

    /// 12pt medium 글자의 폭.
    private static func textWidth(_ text: String) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 12, weight: .medium)
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    // MARK: 생명주기

    func configure(for screen: NSScreen) {
        updateGeometry(for: screen)
        wireMonitors()
    }

    /// 섬을 띄울 화면이 바뀌면(외부 모니터 연결·설정 변경) 노치 크기를 다시 잰다.
    func updateGeometry(for screen: NSScreen) {
        self.screen = screen
        menuBar.screen = screen
        let top = screen.safeAreaInsets.top
        hasNotch = top > 0
        if hasNotch,
           let left = screen.auxiliaryTopLeftArea?.width,
           let right = screen.auxiliaryTopRightArea?.width {
            notchSize = CGSize(width: screen.frame.width - left - right, height: top)
        } else {
            notchSize = CGSize(width: 150, height: 28)
        }
    }

    private func wireMonitors() {

        power.onPlugIn = { [weak self] p in self?.show(.charging(percent: p), for: 3) }
        power.onLowBattery = { [weak self] p in self?.show(.lowBattery(percent: p), for: 4) }
        inputSource.onChange = { [weak self] badge, name in self?.show(.inputSource(badge: badge, name: name), for: 1.2) }
        DistributedNotificationCenter.default().addObserver(
            forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main
        ) { [weak self] _ in self?.show(.unlocked, for: 1.6) }
        volume.onChange = { [weak self] in
            guard let self else { return }
            show(.volume(level: volume.volume, muted: volume.isMuted, symbol: volume.deviceSymbol), for: 1.6)
        }
        bluetooth.onEvent = { [weak self] name, symbol, connected in
            self?.show(.device(name: name, symbol: symbol, connected: connected), for: 3)
        }
        // 블루투스 권한을 묻는 동안 이 호출이 멈춰 있으므로, 섬과 다른 감시를 먼저 띄운 뒤에 시작한다.
        DispatchQueue.main.async { [weak self] in self?.bluetooth.start() }
        volume.onDeviceEvent = { [weak self] name, symbol, connected in
            self?.show(.device(name: name, symbol: symbol, connected: connected), for: 3)
        }
        brightness.isShowing = { [weak self] in
            if case .brightness = self?.toast { return true }
            return false
        }
        brightness.onChange = { [weak self] level in self?.show(.brightness(level: level), for: 1.6) }
        brightness.start()

        ClaudeCodeBridge.observe { [weak self] event, project in
            self?.show(.claude(event: event, project: project), for: event == .done ? 4 : 6)
        }
        phone.setEnabled(settings.phoneBridge)
        usage.onThreshold = { [weak self] window, percent in
            self?.show(.claudeLimit(window: window, percent: percent), for: 5)
        }
        usage.start()
        timer.onFinish = { [weak self] _, next in
            let toast: Toast
            switch next {
            case nil: toast = .timer(title: "타이머 끝", symbol: "timer")
            case .focus?: toast = .timer(title: "집중 시작 · \(FocusTimer.Phase.focus.minutes)분", symbol: "flame.fill")
            case let phase?: toast = .timer(title: "휴식 시작 · \(phase.minutes)분", symbol: "cup.and.saucer.fill")
            }
            NSSound(named: "Glass")?.play()
            self?.show(toast, for: 4)
        }

        menuBar.guardedRange = { [weak self] in
            guard let self, let screen = self.screen else { return nil }
            let half = notchSize.width / 2 + sideWidth(for: .media)
            return (screen.frame.midX - half)...(screen.frame.midX + half)
        }
        menuBar.onChange = { [weak self] crowded in self?.menuBarCrowded = crowded }
        menuBar.start()
    }

    /// 가로챈 볼륨·밝기 키. 시스템처럼 한 칸은 1/16, ⌥⇧를 누르면 1/64.
    /// 가로채기를 껐거나 그 알림을 껐으면 false를 돌려 macOS가 기본대로 처리하게 한다.
    func handleMediaKey(_ key: MediaKeyTap.Key, fine: Bool) -> Bool {
        guard settings.interceptMediaKeys else { return false }
        switch key {
        case .volumeUp, .volumeDown, .mute: guard settings.isEnabled(.volume) else { return false }
        case .brightnessUp, .brightnessDown: guard settings.isEnabled(.brightness) else { return false }
        }
        let step: Float = fine ? 1 / 64 : 1 / 16
        switch key {
        case .volumeUp: return volume.adjust(by: step)
        case .volumeDown: return volume.adjust(by: -step)
        case .mute: return volume.toggleMute()
        case .brightnessUp: return brightness.adjust(by: step)
        case .brightnessDown: return brightness.adjust(by: -step)
        }
    }

    /// 파일을 끌어 섬에 올리면 바로 펼쳐 선반 자리를 보여 준다.
    func setDropTargeted(_ targeted: Bool) {
        // 선반을 끄면 파일을 받지 않는다.
        guard targeted != isDropTargeted, !targeted || settings.isShown(.shelf) else { return }
        isDropTargeted = targeted
        if targeted { setExpanded(true) }
    }

    func setSearching(_ searching: Bool) {
        guard searching != isSearching else { return }
        isSearching = searching
        if searching { isExpanded = false; search.begin() } else { search.reset() }
    }

    func setExpanded(_ expanded: Bool) {
        guard expanded != isExpanded, !isSearching else { return }
        isExpanded = expanded
        if expanded { media.refreshCurrent() }   // 펼칠 때 재생 위치를 다시 맞춘다
    }

    /// 알림 띄우기 규칙
    /// - 같은 종류가 떠 있으면(볼륨을 연달아 조절 등) 바로 값만 바꾸고 시간을 다시 잰다.
    /// - 볼륨·밝기·입력 전환처럼 사용자가 지금 조작한 것은 바로 띄운다. 밀려난 알림은 대기열 맨 앞으로.
    /// - 충전·기기 연결처럼 저절로 생긴 알림은 다른 알림이 떠 있으면 기다렸다가 차례로 띄운다.
    private func show(_ toast: Toast, for seconds: TimeInterval) {
        guard settings.isEnabled(AppSettings.ToastKind(toast)) else { return }
        if let current = self.toast, Activity.toast(current).kind != Activity.toast(toast).kind {
            if Self.isInteractive(toast) {
                if !Self.isInteractive(current) { toastQueue.insert((current, toastDuration), at: 0) }
            } else {
                toastQueue.removeAll { Activity.toast($0.toast).kind == Activity.toast(toast).kind }
                toastQueue.append((toast, seconds))
                return
            }
        }
        present(toast, for: seconds)
    }

    private func present(_ toast: Toast, for seconds: TimeInterval) {
        if let pending = pendingToast {
            toastQueue.insert(pending, at: 0)
            pendingToast = nil
        }
        toastWork?.cancel()
        self.toast = toast
        toastDuration = seconds
        let work = DispatchWorkItem { [weak self] in self?.finishToast() }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// 다음 알림이 있으면 섬이 잠깐 접혔다가 띄워, 서로 다른 알림으로 읽히게 한다.
    private func finishToast() {
        toast = nil
        guard !toastQueue.isEmpty else { return }
        let next = toastQueue.removeFirst()
        pendingToast = next
        let work = DispatchWorkItem { [weak self] in
            self?.pendingToast = nil
            self?.present(next.toast, for: next.duration)
        }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private static func isInteractive(_ toast: Toast) -> Bool {
        switch toast {
        case .volume, .brightness, .inputSource: true
        default: false
        }
    }
}

#if DEBUG
extension IslandModel {
    /// 스냅샷용.
    func preview(toast: Toast?) { self.toast = toast }
}
#endif
