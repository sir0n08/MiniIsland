#if DEBUG
import AppKit
import SwiftUI

/// `MiniIsland --snapshot <폴더>`: 상태별 화면을 PNG로 저장하고 끝낸다. QA용.
enum Snapshot {
    static func run(into dir: URL) {
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main!
        let model = IslandModel()
        model.configure(for: screen)

        let art = NSImage(size: NSSize(width: 300, height: 300), flipped: false) { r in
            NSGradient(colors: [.systemOrange, .systemPurple])!.draw(in: r, angle: 45)
            return true
        }
        let track = Track(id: "1", title: "Going to Babble On", artist: "The Strokes", album: "", duration: 246)

        func shot(_ name: String, _ setup: () -> Void) {
            setup()
            let size = NSSize(width: 640, height: 420)
            let root = ZStack(alignment: .top) {
                // 메뉴 막대 자리(실기기 사진처럼 밝은 배경)와 노치
                LinearGradient(colors: [Color(white: 0.75), Color(white: 0.45)], startPoint: .top, endPoint: .bottom)
                Rectangle().fill(Color(white: 0.85).opacity(0.9)).frame(height: model.notchSize.height)
                IslandView(model: model)
            }
            .frame(width: size.width, height: size.height)
            let host = NSHostingView(rootView: root)
            host.frame = NSRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = host
            window.orderFrontRegardless()
            RunLoop.main.run(until: Date().addingTimeInterval(1.6))
            let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(name + ".png"))
            window.orderOut(nil)
        }

        shot("1-idle") {}
        shot("2-compact-media") { model.media.preview(track, artwork: art, elapsed: 155) }
        shot("3-expanded-media") { model.setExpanded(true) }
        shot("4-expanded-empty") {
            model.setExpanded(false)
            model.media.preview(nil, artwork: nil, elapsed: 0); model.setExpanded(true)
        }
        shot("5-toast-volume") { model.setExpanded(false); model.preview(toast: .volume(level: 0.6, muted: false, symbol: "airpodspro")) }
        shot("5b-toast-brightness") { model.preview(toast: .brightness(level: 0.7)) }
        shot("5c-low-battery") { model.preview(toast: .lowBattery(percent: 20)) }
        shot("5d-input") { model.preview(toast: .inputSource(badge: "한", name: "2벌식")) }
        shot("5e-unlock") { model.preview(toast: .unlocked) }
        shot("6-toast-device") { model.preview(toast: .device(name: "AirPods Pro", symbol: "airpodspro", connected: true)) }
        shot("6b-toast-earpods") { model.preview(toast: .device(name: "EarPods", symbol: "earpods", connected: true)) }
        shot("7-search-empty") { model.preview(toast: nil); model.setSearching(true) }
        shot("8-search-query") { model.search.query = "saf" }
        shot("9-search-web") { model.search.query = "아이폰" }
        shot("11-timer-compact") { model.setSearching(false); model.preview(toast: nil); model.timer.start(minutes: 25) }
        shot("12-claude-toast") { model.preview(toast: .claude(event: .done, project: "MiniIsland")) }
        shot("12b-claude-permission") { model.preview(toast: .claude(event: .permission, project: "MiniIsland")) }
        shot("15-call-ringing") { model.preview(toast: nil); model.phone.preview(.init(state: .ringing, number: "010-1234-5678", name: "엄마", since: .now)) }
        shot("15b-call-expanded") { model.setExpanded(true) }
        shot("15c-call-offhook") {
            model.setExpanded(false)
            model.phone.preview(.init(state: .offhook, number: "010-1234-5678", name: "엄마", since: .now.addingTimeInterval(-83)))
        }
        shot("15e-call-outgoing") { model.phone.preview(.init(state: .offhook, number: "010-1234-5678", name: "엄마", outgoing: true, since: .now.addingTimeInterval(-12))) }
        shot("15d-call-unknown") { model.phone.preview(.init(state: .ringing, number: "02-555-0100", name: nil, since: .now)) }
        shot("16-usage-expanded") {
            model.phone.preview(nil)
            model.usage.preview(.init(
                fiveHour: .init(percent: 42, resetsAt: .now.addingTimeInterval(2 * 3600 + 900)),
                sevenDay: .init(percent: 83, resetsAt: .now.addingTimeInterval(3 * 86400))))
            model.setExpanded(true)
        }
        shot("16b-usage-alert") { model.setExpanded(false); model.preview(toast: .claudeLimit(window: "5시간", percent: 80)) }
        shot("16c-usage-reset") { model.preview(toast: nil); model.usage.preview(.init()) }
        // 선반은 UserDefaults에 남으므로 파일을 넣지 않고, 끌어 올려놓은 상태만 찍는다.
        shot("13-expanded-timer-drop") { model.phone.preview(nil); model.setExpanded(false); model.preview(toast: nil); model.setExpanded(true); model.setDropTargeted(true) }
        shot("13b-expanded-shelf-files") {
            model.setDropTargeted(false)
            model.shelf.preview(["/Applications/Safari.app", "/System/Library/CoreServices/Finder.app",
                                 "/Users/Shared", "/etc/hosts"].map { URL(fileURLWithPath: $0) })
        }
        shot("14-expanded-media-timer") {
            model.shelf.preview([])
            model.setDropTargeted(false); model.setExpanded(false)
            model.media.preview(track, artwork: art, elapsed: 155); model.setExpanded(true)
        }
        // 설정 창: 분류마다 한 장씩
        for (index, pane) in SettingsView.Pane.allCases.enumerated() {
            let host = NSHostingController(rootView: SettingsView(settings: .shared, pane: pane))
            host.sizingOptions = .preferredContentSize
            let window = NSWindow(contentViewController: host)
            window.styleMask = [.titled, .closable]
            window.orderFrontRegardless()
            RunLoop.main.run(until: Date().addingTimeInterval(1))
            let view = host.view
            if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: dir.appendingPathComponent("10\(Character(UnicodeScalar(97 + index)!))-settings-\(pane.rawValue).png"))
            }
            window.close()
        }
        exit(0)
    }
}
#endif
