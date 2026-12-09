import Carbon
import Foundation

/// 키보드 입력 소스(한/영 등) 전환. 바뀔 때마다 `onChange(배지, 이름)`을 부른다.
final class InputSourceMonitor {
    var onChange: ((_ badge: String, _ name: String) -> Void)?
    private var lastID: String?

    init() {
        lastID = Self.current()?.id
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil, queue: .main
        ) { [weak self] _ in self?.changed() }
    }

    private func changed() {
        guard let source = Self.current(), source.id != lastID else { return }
        lastID = source.id
        onChange?(source.badge, source.name)
    }

    private static func current() -> (id: String, badge: String, name: String)? {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return nil }
        let id = string(source, kTISPropertyInputSourceID) ?? ""
        let name = string(source, kTISPropertyLocalizedName) ?? id
        let languages = property(source, kTISPropertyInputSourceLanguages) as? [String] ?? []
        return (id, badge(for: languages.first ?? ""), name)
    }

    /// 메뉴 막대 입력 메뉴처럼 언어를 한 글자로.
    private static func badge(for language: String) -> String {
        switch language.prefix(2) {
        case "ko": "한"
        case "en": "A"
        case "ja": "あ"
        case "zh": "中"
        case "": "?"
        default: language.prefix(2).uppercased()
        }
    }

    private static func property(_ source: TISInputSource, _ key: CFString) -> AnyObject? {
        guard let raw = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(raw).takeUnretainedValue()
    }

    private static func string(_ source: TISInputSource, _ key: CFString) -> String? {
        property(source, key) as? String
    }
}
