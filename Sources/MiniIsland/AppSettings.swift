import AppKit
import Carbon
import ServiceManagement

/// 사용자 설정. UserDefaults에 저장하고, 설정 창과 각 기능이 같은 값을 본다.
@Observable
final class AppSettings {
    static let shared = AppSettings()

    /// 섬 위치나 단축키처럼 AppKit 쪽이 다시 맞춰야 하는 설정이 바뀌면 보낸다.
    static let layoutDidChange = Notification.Name("MiniIsland.layoutDidChange")
    static let shortcutDidChange = Notification.Name("MiniIsland.shortcutDidChange")
    static let mediaSourceDidChange = Notification.Name("MiniIsland.mediaSourceDidChange")

    private let defaults = UserDefaults.standard

    // MARK: 일반

    /// 로그인할 때 자동 실행. 시스템 로그인 항목이 실제 값을 갖고 있으므로 따로 저장하지 않는다.
    var launchAtLogin: Bool {
        get {
            access(keyPath: \.launchAtLogin)
            return SMAppService.mainApp.status == .enabled
        }
        set {
            withMutation(keyPath: \.launchAtLogin) {
                do {
                    if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                } catch {
                    NSLog("로그인 항목 변경 실패: \(error.localizedDescription)")
                }
            }
        }
    }

    /// 시스템 설정에서 사용자가 승인해야 하는 상태인지.
    var launchAtLoginNeedsApproval: Bool {
        access(keyPath: \.launchAtLogin)
        return SMAppService.mainApp.status == .requiresApproval
    }

    /// 섬이 펼쳐지거나 곡을 넘길 때 트랙패드 햅틱.
    var haptics: Bool {
        didSet { defaults.set(haptics, forKey: "haptics") }
    }

    /// 외부 모니터를 주 화면(메뉴 막대가 있는 화면)으로 쓸 때 섬을 그 화면에 띄운다.
    /// 끄면 노치가 있는 내장 화면을 우선한다.
    var showOnMainDisplay: Bool {
        didSet {
            defaults.set(showOnMainDisplay, forKey: "showOnMainDisplay")
            NotificationCenter.default.post(name: Self.layoutDidChange, object: nil)
        }
    }

    // MARK: 음악

    enum MediaSource: String, CaseIterable, Identifiable {
        case automatic, music, spotify
        var id: String { rawValue }
        var title: String {
            switch self {
            case .automatic: "자동"
            case .music: "Music"
            case .spotify: "Spotify"
            }
        }
    }

    /// 재생 정보를 가져올 앱. 자동이면 재생 중인 앱을 따른다.
    var mediaSource: MediaSource {
        didSet {
            defaults.set(mediaSource.rawValue, forKey: "mediaSource")
            NotificationCenter.default.post(name: Self.mediaSourceDidChange, object: nil)
        }
    }

    func allows(_ app: MediaApp) -> Bool {
        switch mediaSource {
        case .automatic: true
        case .music: app == .music
        case .spotify: app == .spotify
        }
    }

    /// 메뉴와 겹치면 노치 옆 음악 표시를 숨긴다.
    var hidesWhenMenuBarCrowded: Bool {
        didSet { defaults.set(hidesWhenMenuBarCrowded, forKey: "hidesWhenMenuBarCrowded") }
    }

    // MARK: 알림

    enum ToastKind: String, CaseIterable, Identifiable {
        case volume, brightness, inputSource, charging, lowBattery, unlocked, device, claudeCode, claudeLimit, timer
        var id: String { rawValue }
        var title: String {
            switch self {
            case .volume: "볼륨"
            case .brightness: "화면 밝기"
            case .inputSource: "입력 소스 전환(한/영)"
            case .charging: "충전 시작"
            case .lowBattery: "배터리 부족"
            case .unlocked: "잠금 해제"
            case .device: "기기 연결·해제"
            case .claudeCode: "Claude Code 응답 완료·입력 대기"
            case .claudeLimit: "Claude 사용 한도 80%·95%"
            case .timer: "타이머·뽀모도로 종료"
            }
        }

        init(_ toast: Toast) {
            switch toast {
            case .volume: self = .volume
            case .brightness: self = .brightness
            case .inputSource: self = .inputSource
            case .charging: self = .charging
            case .lowBattery: self = .lowBattery
            case .unlocked: self = .unlocked
            case .device: self = .device
            case .claude: self = .claudeCode
            case .claudeLimit: self = .claudeLimit
            case .timer: self = .timer
            }
        }
    }

    // MARK: 펼친 섬

    /// 마우스를 올려 펼쳤을 때 쌓이는 줄.
    enum ExpandedRow: String, CaseIterable, Identifiable {
        case call, media, timer, usage, shelf
        var id: String { rawValue }
        var title: String {
            switch self {
            case .call: "전화"
            case .media: "음악 플레이어"
            case .timer: "타이머·뽀모도로"
            case .usage: "Claude 사용 한도"
            case .shelf: "파일 선반"
            }
        }
    }

    /// 끈 펼친 섬 줄. 기본은 모두 켬.
    private var hiddenRows: Set<String> {
        didSet { defaults.set(Array(hiddenRows), forKey: "hiddenExpandedRows") }
    }

    func isShown(_ row: ExpandedRow) -> Bool { !hiddenRows.contains(row.rawValue) }

    func setShown(_ row: ExpandedRow, _ on: Bool) {
        if on { hiddenRows.remove(row.rawValue) } else { hiddenRows.insert(row.rawValue) }
    }

    /// 끈 알림 종류. 기본은 모두 켬.
    private var disabledToasts: Set<String> {
        didSet { defaults.set(Array(disabledToasts), forKey: "disabledToasts") }
    }

    func isEnabled(_ kind: ToastKind) -> Bool { !disabledToasts.contains(kind.rawValue) }

    func setEnabled(_ kind: ToastKind, _ on: Bool) {
        if on { disabledToasts.remove(kind.rawValue) } else { disabledToasts.insert(kind.rawValue) }
    }

    /// 볼륨·밝기 키를 가로채 macOS 기본 알림 대신 섬만 띄운다. 끄면 macOS가 처리한다.
    var interceptMediaKeys: Bool {
        didSet { defaults.set(interceptMediaKeys, forKey: "interceptMediaKeys") }
    }

    // MARK: 전화

    /// Android 폰(android/ 앱)과 BLE로 이어져 걸려 온 전화를 띄운다. 켜면 Mac이 BLE 광고를 시작한다.
    var phoneBridge: Bool {
        didSet {
            defaults.set(phoneBridge, forKey: "phoneBridge")
            PhoneBridge.shared.setEnabled(phoneBridge)
        }
    }

    // MARK: 검색

    enum SearchShortcut: String, CaseIterable, Identifiable {
        case commandAndOption, command, option, control, commandOption
        var id: String { rawValue }
        var title: String {
            switch self {
            case .commandAndOption: "⌘Space 또는 ⌥Space"
            case .command: "⌘Space"
            case .option: "⌥Space"
            case .control: "⌃Space"
            case .commandOption: "⌥⌘Space"
            }
        }
        /// 등록할 Carbon 수정 키 조합들.
        var modifierSets: [UInt32] {
            switch self {
            case .commandAndOption: [UInt32(cmdKey), UInt32(optionKey)]
            case .command: [UInt32(cmdKey)]
            case .option: [UInt32(optionKey)]
            case .control: [UInt32(controlKey)]
            case .commandOption: [UInt32(cmdKey | optionKey)]
            }
        }
    }

    var searchShortcut: SearchShortcut {
        didSet {
            defaults.set(searchShortcut.rawValue, forKey: "searchShortcut")
            NotificationCenter.default.post(name: Self.shortcutDidChange, object: nil)
        }
    }

    /// 입력한 검색어를 Google에 보내 추천 검색어를 받는다. 끄면 검색어가 밖으로 나가지 않는다.
    var webSuggestions: Bool {
        didSet { defaults.set(webSuggestions, forKey: "webSuggestions") }
    }

    /// 검색 결과 맨 아래 "…에게 묻기" 줄이 질문을 넘길 AI. 그 줄을 골랐을 때만 질문이 나간다.
    enum AIAssistant: String, CaseIterable, Identifiable {
        case claude, chatGPT, off
        var id: String { rawValue }
        var title: String {
            switch self {
            case .claude: "Claude"
            case .chatGPT: "ChatGPT"
            case .off: "끄기"
            }
        }
    }

    var aiAssistant: AIAssistant {
        didSet { defaults.set(aiAssistant.rawValue, forKey: "aiAssistant") }
    }

    private init() {
        let defaults = UserDefaults.standard
        func bool(_ key: String, _ fallback: Bool) -> Bool { defaults.object(forKey: key) as? Bool ?? fallback }
        haptics = bool("haptics", true)
        showOnMainDisplay = bool("showOnMainDisplay", false)
        mediaSource = MediaSource(rawValue: defaults.string(forKey: "mediaSource") ?? "") ?? .automatic
        hidesWhenMenuBarCrowded = bool("hidesWhenMenuBarCrowded", true)
        disabledToasts = Set(defaults.stringArray(forKey: "disabledToasts") ?? [])
        hiddenRows = Set(defaults.stringArray(forKey: "hiddenExpandedRows") ?? [])
        interceptMediaKeys = bool("interceptMediaKeys", true)
        searchShortcut = SearchShortcut(rawValue: defaults.string(forKey: "searchShortcut") ?? "") ?? .commandAndOption
        webSuggestions = bool("webSuggestions", true)
        phoneBridge = bool("phoneBridge", false)
        aiAssistant = AIAssistant(rawValue: defaults.string(forKey: "aiAssistant") ?? "") ?? .claude
    }
}
