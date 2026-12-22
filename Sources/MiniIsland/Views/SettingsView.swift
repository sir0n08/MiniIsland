import AppKit
import SwiftUI

/// 섬 우클릭 메뉴의 "설정…"으로 여는 창.
/// 시스템 설정처럼 왼쪽에 분류를, 오른쪽에 고른 분류의 항목을 둔다. 분류가 늘면 Pane에 더한다.
struct SettingsView: View {
    @Bindable var settings: AppSettings
    @State private var pane: Pane

    init(settings: AppSettings, pane: Pane = .general) {
        self.settings = settings
        _pane = State(initialValue: pane)
    }

    enum Pane: String, CaseIterable, Identifiable {
        case general, music, notifications, search, phone, claudeCode
        var id: String { rawValue }
        var title: String {
            switch self {
            case .general: "일반"
            case .music: "음악"
            case .notifications: "알림"
            case .search: "검색"
            case .phone: "전화"
            case .claudeCode: "Claude Code"
            }
        }
    }

    var body: some View {
        NavigationSplitView {
            List(Pane.allCases, selection: Binding(get: { pane }, set: { if let p = $0 { pane = p } })) { pane in
                Text(pane.title).tag(pane)
            }
            .navigationSplitViewColumnWidth(170)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Form { detail }
                .formStyle(.grouped)
                .navigationTitle("MiniIsland 설정")  // 분류를 바꿔도 창 제목은 고정
        }
        // 항목이 늘어도 화면을 넘지 않게 크기를 정하고, 넘치면 오른쪽 안에서 스크롤한다.
        .frame(width: 640, height: 440)
    }

    @ViewBuilder private var detail: some View {
        switch pane {
        case .general:
            Section {
                Toggle("로그인 시 자동 실행", isOn: $settings.launchAtLogin)
                if settings.launchAtLoginNeedsApproval {
                    note("시스템 설정 → 일반 → 로그인 항목에서 MiniIsland를 허용해야 합니다.")
                }
                Toggle("햅틱 피드백", isOn: $settings.haptics)
            }
            Section {
                ForEach(AppSettings.ExpandedRow.allCases) { row in
                    Toggle(row.title, isOn: Binding(
                        get: { settings.isShown(row) },
                        set: { settings.setShown(row, $0) }
                    ))
                }
            } header: {
                Text("펼친 섬에 보일 항목")
            } footer: {
                note("마우스를 올려 섬을 펼쳤을 때 쌓이는 줄입니다. 꺼도 노치 옆 표시와 알림은 그대로 뜹니다. 파일 선반을 끄면 섬에 파일을 놓아도 받지 않습니다.")
            }
            Section {
                Toggle("주 화면(메뉴 막대가 있는 화면)에 섬 표시", isOn: $settings.showOnMainDisplay)
                note("외부 모니터를 주 화면으로 쓸 때 켜면 섬이 외부 모니터 위쪽에 뜹니다. 끄면 노치가 있는 내장 화면에 뜹니다.")
            }

        case .music:
            Section {
                Picker("재생 정보를 가져올 앱", selection: $settings.mediaSource) {
                    ForEach(AppSettings.MediaSource.allCases) { Text($0.title).tag($0) }
                }
            }
            Section {
                Toggle("메뉴와 겹치면 노치 옆 음악 표시 숨기기", isOn: $settings.hidesWhenMenuBarCrowded)
                note("메뉴가 많은 앱에서 노치 옆 섬이 메뉴를 가리지 않게 합니다. 알림은 그대로 뜨고, 마우스를 올리면 펼쳐집니다.")
            }

        case .notifications:
            Section("섬에 띄울 알림") {
                ForEach(AppSettings.ToastKind.allCases) { kind in
                    Toggle(kind.title, isOn: Binding(
                        get: { settings.isEnabled(kind) },
                        set: { settings.setEnabled(kind, $0) }
                    ))
                }
            }
            Section {
                Toggle("볼륨·밝기 키 가로채기", isOn: $settings.interceptMediaKeys)
                note("켜면 macOS 기본 알림 대신 섬만 뜹니다. 끄거나 볼륨·밝기 알림을 끄면 macOS 기본 알림이 뜹니다.")
            }

        case .search:
            Section {
                Picker("검색 단축키", selection: $settings.searchShortcut) {
                    ForEach(AppSettings.SearchShortcut.allCases) { Text($0.title).tag($0) }
                }
                note("⌘Space를 쓰려면 시스템 설정 → 키보드 → 키보드 단축키 → Spotlight에서 macOS 단축키를 꺼야 합니다.")
            }
            Section {
                Toggle("웹 검색어 추천", isOn: $settings.webSuggestions)
                note("입력한 검색어를 Google에 보내 추천 검색어를 받습니다. 끄면 검색어가 Mac 밖으로 나가지 않습니다.")
            }
            Section {
                Picker("AI에게 묻기", selection: $settings.aiAssistant) {
                    ForEach(AppSettings.AIAssistant.allCases) { Text($0.title).tag($0) }
                }
                note(Self.assistantNote(settings.aiAssistant))
            }

        case .phone:
            PhoneSection(settings: settings, phone: .shared)

        case .claudeCode:
            ClaudeCodeSection()
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary)
    }

    private static func assistantNote(_ assistant: AppSettings.AIAssistant) -> String {
        switch assistant {
        case .claude: "검색 결과 맨 아래에 \"Claude에게 묻기\"를 둡니다. 고르면 Claude 앱(없으면 claude.ai)의 새 대화 입력창에 질문이 채워집니다."
        case .chatGPT: "검색 결과 맨 아래에 \"ChatGPT에게 묻기\"를 둡니다. 고르면 브라우저에서 chatgpt.com을 열고 질문을 보냅니다."
        case .off: "검색 결과에 AI에게 묻는 줄을 두지 않습니다."
        }
    }
}

/// Android 폰 전화 연동. 켜면 Mac이 BLE로 광고하고, 폰의 MiniIsland 앱이 붙는다.
private struct PhoneSection: View {
    @Bindable var settings: AppSettings
    let phone: PhoneBridge

    var body: some View {
        Section {
            Toggle("Android 폰 전화 표시", isOn: $settings.phoneBridge)
            LabeledContent("상태") {
                Text(statusText).foregroundStyle(statusColor)
            }
            if case .unavailable(let reason) = phone.status {
                Text(reason).font(.callout).foregroundStyle(.red)
            }
        }
        Section {
            Text("폰에 android 폴더의 MiniIsland 앱을 설치하고 권한을 허용합니다. 폰의 블루투스 설정을 열어 둔 채 Mac의 시스템 설정 → Bluetooth에서 폰의 \"연결\"을 누르고, 양쪽에 뜬 숫자가 같으면 둘 다 수락합니다. 그 뒤로는 블루투스 거리(약 10m) 안에 들어오면 저절로 연결됩니다.")
                .font(.callout).foregroundStyle(.secondary)
            Text("전화가 오면 노치 옆에 이름(또는 번호)이 뜨고, 마우스를 올리면 무음·거절 버튼이 보입니다. 오가는 내용은 블루투스 페어링으로 암호화되고 인터넷을 거치지 않습니다.")
                .font(.callout).foregroundStyle(.secondary)
            Text("폰에서 Mac을 눌러 페어링하면 macOS가 거절하므로, 페어링은 꼭 Mac 쪽에서 겁니다.")
                .font(.callout).foregroundStyle(.secondary)
            Text("폰 연결을 끊으려면 Mac의 시스템 설정 → Bluetooth에서 폰을 지우고, 폰에서도 Mac 페어링을 지우세요.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private var statusText: String {
        switch phone.status {
        case .off: "꺼짐"
        case .starting: "준비 중"
        case .unavailable: "사용할 수 없음"
        case .advertising: phone.connectedCount > 0 ? "폰 연결됨" : "폰 기다리는 중"
        }
    }

    private var statusColor: Color {
        switch phone.status {
        case .advertising where phone.connectedCount > 0: .green
        case .unavailable: .red
        default: .secondary
        }
    }
}

/// Claude Code 훅 연결. 버튼을 눌러야만 ~/.claude/settings.json을 고친다.
private struct ClaudeCodeSection: View {
    @State private var installed = ClaudeCodeBridge.isInstalled
    @State private var statusLine = ClaudeCodeBridge.hasStatusLine
    @State private var error: String?

    var body: some View {
        Section {
            LabeledContent("상태") {
                Text(installed ? "연결됨" : "연결 안 됨")
                    .foregroundStyle(installed ? .green : .secondary)
            }
            if installed {
                LabeledContent("사용 한도") {
                    if statusLine {
                        Text("받는 중").foregroundStyle(.green)
                    } else if ClaudeCodeBridge.hasOtherStatusLine {
                        Text("다른 상태줄을 쓰는 중").foregroundStyle(.secondary)
                    } else {
                        Text("다시 연결하면 받아요").foregroundStyle(.orange)
                    }
                }
            }
            HStack {
                Spacer()
                Button(installed ? "연결 해제" : "Claude Code에 연결") { toggle() }
            }
            if let error {
                Text(error).font(.callout).foregroundStyle(.red)
            }
        }
        Section {
            Text("연결하면 Claude Code가 응답을 마치거나, 권한 승인이나 입력을 기다릴 때 섬에 알림이 뜹니다. 다른 창에서 일하다가도 놓치지 않습니다.")
            Text("섬을 펼치면 Claude 요금제의 5시간·주간 사용 한도가 보이고, 80%와 95%를 넘을 때 섬에 알림이 뜹니다. Pro·Max 구독에서, Claude Code가 응답을 한 번 받은 뒤부터 보입니다.")
            Text("~/.claude/settings.json의 hooks에 Stop·Notification 훅을 더하고, 상태줄(statusLine)이 비어 있으면 한도를 받는 상태줄을 겁니다. 이미 쓰는 상태줄은 바꾸지 않습니다. 다른 설정과 훅은 그대로 두고, 처음 고칠 때 원본을 settings.json.miniisland-backup으로 남깁니다. 파일의 들여쓰기와 키 순서는 다시 정리됩니다.")
            Text("훅은 지금 실행 중인 MiniIsland 앱을 가리킵니다. 앱을 다른 곳으로 옮겼다면 다시 연결해 주세요.")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }

    private func toggle() {
        do {
            installed ? try ClaudeCodeBridge.uninstall() : try ClaudeCodeBridge.install()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        installed = ClaudeCodeBridge.isInstalled
        statusLine = ClaudeCodeBridge.hasStatusLine
    }
}

/// 설정 창을 하나만 만들어 두고 다시 띄운다.
final class SettingsWindowController {
    private var window: NSWindow?
    init() {}

    func show() {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView(settings: .shared))
            host.sizingOptions = .preferredContentSize
            let window = NSWindow(contentViewController: host)
            window.title = "MiniIsland 설정"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        // Dock 아이콘이 없는 앱이라 직접 앞으로 가져와야 창이 다른 앱 뒤에 숨지 않는다.
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
