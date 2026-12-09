import AppKit
import SwiftUI

/// 섬 우클릭 메뉴의 "설정…"으로 여는 창. 설정이 늘어나면 섹션을 더한다.
struct SettingsView: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Section("일반") {
                Toggle("로그인 시 자동 실행", isOn: $settings.launchAtLogin)
                if settings.launchAtLoginNeedsApproval {
                    note("시스템 설정 → 일반 → 로그인 항목에서 MiniIsland를 허용해야 합니다.")
                }
                Toggle("햅틱 피드백", isOn: $settings.haptics)
                Toggle("주 화면(메뉴 막대가 있는 화면)에 섬 표시", isOn: $settings.showOnMainDisplay)
                note("외부 모니터를 주 화면으로 쓸 때 켜면 섬이 외부 모니터 위쪽에 뜹니다. 끄면 노치가 있는 내장 화면에 뜹니다.")
            }

            Section("음악") {
                Picker("재생 정보를 가져올 앱", selection: $settings.mediaSource) {
                    ForEach(AppSettings.MediaSource.allCases) { Text($0.title).tag($0) }
                }
                Toggle("메뉴와 겹치면 노치 옆 음악 표시 숨기기", isOn: $settings.hidesWhenMenuBarCrowded)
                note("메뉴가 많은 앱에서 노치 옆 섬이 메뉴를 가리지 않게 합니다. 알림은 그대로 뜨고, 마우스를 올리면 펼쳐집니다.")
            }

            Section("알림") {
                ForEach(AppSettings.ToastKind.allCases) { kind in
                    Toggle(kind.title, isOn: Binding(
                        get: { settings.isEnabled(kind) },
                        set: { settings.setEnabled(kind, $0) }
                    ))
                }
                Toggle("볼륨·밝기 키 가로채기", isOn: $settings.interceptMediaKeys)
                note("켜면 macOS 기본 알림 대신 섬만 뜹니다. 끄거나 볼륨·밝기 알림을 끄면 macOS 기본 알림이 뜹니다.")
            }

            Section("검색") {
                Picker("검색 단축키", selection: $settings.searchShortcut) {
                    ForEach(AppSettings.SearchShortcut.allCases) { Text($0.title).tag($0) }
                }
                note("⌘Space를 쓰려면 시스템 설정 → 키보드 → 키보드 단축키 → Spotlight에서 macOS 단축키를 꺼야 합니다.")
                Toggle("웹 검색어 추천", isOn: $settings.webSuggestions)
                note("입력한 검색어를 Google에 보내 추천 검색어를 받습니다. 끄면 검색어가 Mac 밖으로 나가지 않습니다.")
                Picker("AI에게 묻기", selection: $settings.aiAssistant) {
                    ForEach(AppSettings.AIAssistant.allCases) { Text($0.title).tag($0) }
                }
                note(Self.assistantNote(settings.aiAssistant))
            }
        }
        .formStyle(.grouped)
        // 항목이 늘어도 화면을 넘지 않게 높이를 정하고, 넘치면 안에서 스크롤한다.
        .frame(width: 460, height: 620)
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
