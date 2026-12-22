import AppKit
import UniformTypeIdentifiers

/// 노치로 끌어다 놓은 파일을 잠시 보관하는 선반.
/// 파일을 복사하지 않고 위치만 기억한다. 앱을 다시 켜도 남아 있고, 지워졌거나 옮겨진 파일은 빠진다.
@Observable
final class FileShelf {
    private(set) var files: [URL]

    static let limit = 12
    private static let key = "shelfFiles"

    init() {
        let paths = UserDefaults.standard.stringArray(forKey: Self.key) ?? []
        files = paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    var isEmpty: Bool { files.isEmpty }

    /// 새로 놓은 파일을 앞에 둔다. 이미 있으면 앞으로 옮긴다.
    func add(_ urls: [URL]) {
        let new = urls.filter(\.isFileURL)
        guard !new.isEmpty else { return }
        files = Array((new + files.filter { !new.contains($0) }).prefix(Self.limit))
        save()
    }

    func remove(_ url: URL) {
        files.removeAll { $0 == url }
        save()
    }

    func clear() {
        files = []
        save()
    }

    /// 끌어다 놓은 항목에서 파일 위치를 꺼낸다.
    func accept(_ providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else { return false }
        for provider in fileProviders {
            _ = provider.loadObject(ofClass: URL.self) { [weak self] url, _ in
                guard let url else { return }
                DispatchQueue.main.async { self?.add([url]) }
            }
        }
        return true
    }

    private func save() {
        UserDefaults.standard.set(files.map(\.path), forKey: Self.key)
    }

    #if DEBUG
    /// 스냅샷용. 저장하지 않고 보이는 목록만 바꾼다.
    func preview(_ urls: [URL]) { files = urls }
    #endif
}
