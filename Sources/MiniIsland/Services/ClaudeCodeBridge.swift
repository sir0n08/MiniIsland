import AppKit

/// Claude Code 훅과 섬을 잇는다.
///
/// Claude Code가 응답을 마치거나(Stop) 알림을 보낼 때(Notification: 권한 요청, 입력 대기)
/// `MiniIsland --claude-hook`을 실행하게 훅을 걸어 둔다. 그 프로세스는 표준 입력의 훅 JSON을 읽어
/// 실행 중인 MiniIsland에 분산 알림으로 넘기고 바로 끝난다. 앱 창은 띄우지 않는다.
enum ClaudeCodeBridge {
    enum Event: String {
        /// 응답을 마침.
        case done
        /// 도구 사용 권한을 기다림.
        case permission
        /// 질문 창(AskUserQuestion)에서 고르기를 기다림.
        case choice
        /// 한동안 입력을 기다림.
        case waiting
    }

    static let hookArgument = "--claude-hook"
    private static let notification = Notification.Name("local.miniisland.claudeCode")

    // MARK: 훅 프로세스

    /// 훅으로 실행됐을 때. 표준 입력: {"hook_event_name": "Stop" | "Notification", "cwd": "...", "message": "..."}
    static func runHook() -> Never {
        let data = FileHandle.standardInput.readDataToEndOfFile()
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let name = json["hook_event_name"] as? String ?? ""
        let message = json["message"] as? String ?? ""
        let event: Event
        switch name {
        case "Stop": event = .done
        case "Notification":
            // 질문 창도 "…permission to use AskUserQuestion" 문구로 오므로 먼저 가려낸다.
            if message.contains("AskUserQuestion") { event = .choice }
            else if message.localizedCaseInsensitiveContains("permission") { event = .permission }
            else { event = .waiting }
        default: exit(0)
        }
        let project = (json["cwd"] as? String).map { URL(fileURLWithPath: $0).lastPathComponent } ?? ""
        DistributedNotificationCenter.default().postNotificationName(
            notification, object: nil,
            userInfo: ["event": event.rawValue, "project": project],
            deliverImmediately: true)
        exit(0)
    }

    // MARK: 앱 쪽

    /// 실행 중인 앱에서 훅 알림을 받는다.
    static func observe(_ handler: @escaping (Event, String) -> Void) {
        DistributedNotificationCenter.default().addObserver(forName: notification, object: nil, queue: .main) { note in
            guard let raw = note.userInfo?["event"] as? String, let event = Event(rawValue: raw) else { return }
            handler(event, note.userInfo?["project"] as? String ?? "")
        }
    }

    /// 섬에 쓸 Claude 아이콘. Claude 데스크톱 앱이 없으면 nil.
    /// Claude 앱에 든 메뉴 막대용 로고(테두리 없는 템플릿 이미지).
    static let logo: NSImage? = NSWorkspace.shared
        .urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop")
        .flatMap { Bundle(url: $0)?.image(forResource: "TrayIconTemplate") }

    // MARK: 훅 설치

    enum InstallError: LocalizedError {
        case unreadable
        var errorDescription: String? { "~/.claude/settings.json을 읽을 수 없습니다. JSON 형식이 올바른지 확인해 주세요." }
    }

    private static var settingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }

    /// 지금 실행 중인 앱을 가리키는 훅 명령.
    private static var hookCommand: String {
        "\"\(Bundle.main.executablePath ?? "/Applications/MiniIsland.app/Contents/MacOS/MiniIsland")\" \(hookArgument)"
    }

    private static let hookEvents = ["Stop", "Notification"]

    /// 한도를 받는 상태줄 명령(ClaudeUsage).
    private static var statusCommand: String {
        "\"\(Bundle.main.executablePath ?? "/Applications/MiniIsland.app/Contents/MacOS/MiniIsland")\" \(ClaudeUsage.statusArgument)"
    }

    private static func isOurStatusLine(_ value: Any?) -> Bool {
        ((value as? [String: Any])?["command"] as? String)?.contains(ClaudeUsage.statusArgument) == true
    }

    /// 한도를 받는 MiniIsland 상태줄이 걸려 있는지.
    static var hasStatusLine: Bool { isOurStatusLine((try? readSettings())?["statusLine"]) }

    /// 다른 상태줄을 이미 쓰고 있어 한도를 받을 수 없는지.
    static var hasOtherStatusLine: Bool {
        guard let line = (try? readSettings())?["statusLine"] else { return false }
        return !isOurStatusLine(line)
    }

    /// MiniIsland 훅이 Claude Code 사용자 설정에 걸려 있는지.
    static var isInstalled: Bool {
        guard let settings = try? readSettings(), let hooks = settings["hooks"] as? [String: Any] else { return false }
        return hookEvents.allSatisfy { event in
            (hooks[event] as? [[String: Any]] ?? []).contains(where: isOurs)
        }
    }

    /// ~/.claude/settings.json의 hooks에 Stop·Notification 훅을 더한다. 다른 설정과 훅은 그대로 둔다.
    /// 상태줄이 비어 있으면 한도를 받는 상태줄도 건다(이미 쓰는 상태줄은 건드리지 않는다).
    /// 처음 고칠 때 원본을 settings.json.miniisland-backup으로 남긴다.
    static func install() throws {
        var settings = try readSettings()
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        for event in hookEvents {
            var groups = (hooks[event] as? [[String: Any]] ?? []).filter { !isOurs($0) }
            groups.append(["hooks": [["type": "command", "command": hookCommand]]])
            hooks[event] = groups
        }
        settings["hooks"] = hooks
        if settings["statusLine"] == nil || isOurStatusLine(settings["statusLine"]) {
            settings["statusLine"] = ["type": "command", "command": statusCommand]
        }
        try writeSettings(settings)
    }

    /// MiniIsland가 더한 훅과 상태줄만 지운다.
    static func uninstall() throws {
        var settings = try readSettings()
        if isOurStatusLine(settings["statusLine"]) { settings["statusLine"] = nil }
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        for event in hookEvents {
            let groups = (hooks[event] as? [[String: Any]] ?? []).filter { !isOurs($0) }
            hooks[event] = groups.isEmpty ? nil : groups
        }
        settings["hooks"] = hooks.isEmpty ? nil : hooks
        try writeSettings(settings)
    }

    private static func isOurs(_ group: [String: Any]) -> Bool {
        (group["hooks"] as? [[String: Any]] ?? []).contains {
            ($0["command"] as? String)?.contains(hookArgument) == true
        }
    }

    private static func readSettings() throws -> [String: Any] {
        guard let data = try? Data(contentsOf: settingsURL) else { return [:] }   // 파일이 없으면 새로 만든다
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw InstallError.unreadable }
        return object
    }

    private static func writeSettings(_ settings: [String: Any]) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let backup = settingsURL.appendingPathExtension("miniisland-backup")
        if fm.fileExists(atPath: settingsURL.path), !fm.fileExists(atPath: backup.path) {
            try fm.copyItem(at: settingsURL, to: backup)
        }
        let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: settingsURL, options: .atomic)
    }
}
