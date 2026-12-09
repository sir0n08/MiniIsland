import AppKit
import CoreImage
import SwiftUI

/// 지원하는 재생 앱. macOS 15.4부터 시스템 전역 재생 정보(MediaRemote)는
/// 서드파티에 막혀 있으므로, 각 앱의 분산 알림과 AppleScript로 직접 읽는다.
enum MediaApp: String, CaseIterable {
    case music = "com.apple.Music"
    case spotify = "com.spotify.client"

    var scriptName: String { self == .music ? "Music" : "Spotify" }

    /// 재생 상태가 바뀔 때 앱이 보내는 분산 알림.
    var notification: Notification.Name {
        .init(self == .music ? "com.apple.Music.playerInfo" : "com.spotify.client.PlaybackStateChanged")
    }

    var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty
    }

    /// 상태, ID, 제목, 아티스트, 앨범, 길이(초), 재생 위치(초)를 목록으로 돌려준다.
    var stateScript: String {
        let duration = self == .music ? "duration of t" : "(duration of t) / 1000"
        let id = self == .music ? "persistent ID of t" : "id of t"
        return """
        tell application "\(scriptName)"
            if player state is stopped then return {"stopped"}
            set t to current track
            return {player state as text, \(id), name of t, artist of t, album of t, \(duration), player position}
        end tell
        """
    }
}

struct Track: Equatable {
    var id: String
    var title: String
    var artist: String
    var album: String
    var duration: Double
}

@Observable
final class NowPlaying {
    private(set) var app: MediaApp?
    private(set) var track: Track?
    private(set) var isPlaying = false
    private(set) var artwork: NSImage?
    /// 앨범 아트 평균색. 진행 막대, 비주얼라이저, 글로우에 쓴다.
    private(set) var tint: Color = .white
    /// 앨범 아트가 밀려 들어오는 방향. 이전 곡이면 -1, 그 밖(다음 곡, 자동으로 넘어감)은 1.
    private(set) var artworkDirection: CGFloat = 1
    @ObservationIgnored private var pendingDirection: CGFloat = 1

    private var position: Double = 0
    private var positionDate = Date()

    /// NSAppleScript는 스레드 안전하지 않으므로 직렬 큐 하나에서만 실행한다.
    @ObservationIgnored private let queue = DispatchQueue(label: "MiniIsland.applescript")
    @ObservationIgnored private var artworkTrackID: String?

    init() {
        for app in MediaApp.allCases {
            DistributedNotificationCenter.default().addObserver(
                forName: app.notification, object: nil, queue: .main
            ) { [weak self] _ in self?.refresh(app) }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self,
                  let quit = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  quit.bundleIdentifier == app?.rawValue else { return }
            clear()
        }
        NotificationCenter.default.addObserver(
            forName: AppSettings.mediaSourceDidChange, object: nil, queue: .main
        ) { [weak self] _ in self?.reloadSource() }
        for app in MediaApp.allCases where app.isRunning { refresh(app) }
    }

    /// 설정에서 대상 앱을 바꾸면 지금 곡을 비우고 허용된 앱에서 다시 읽는다.
    private func reloadSource() {
        clear()
        for app in MediaApp.allCases where app.isRunning { refresh(app) }
    }

    func elapsed(at date: Date) -> Double {
        guard let track else { return 0 }
        let live = isPlaying ? date.timeIntervalSince(positionDate) : 0
        return min(track.duration, max(0, position + live))
    }

    // MARK: 제어

    func refreshCurrent() {
        if let app { refresh(app) }
    }

    func playPause() {
        guard let app else { return }
        position = elapsed(at: Date()); positionDate = Date()
        isPlaying.toggle()                    // 응답을 기다리지 않고 바로 반영
        run("tell application \"\(app.scriptName)\" to playpause")
    }

    func next() { pendingDirection = 1; command("next track") }
    func previous() { pendingDirection = -1; command("previous track") }

    func seek(to seconds: Double) {
        guard let app else { return }
        position = seconds; positionDate = Date()
        run("tell application \"\(app.scriptName)\" to set player position to \(String(format: "%.2f", seconds))")
    }

    private func command(_ verb: String) {
        guard let app else { return }
        run("tell application \"\(app.scriptName)\" to \(verb)") { [weak self] _ in self?.refresh(app) }
    }

    // MARK: 상태 읽기

    private func refresh(_ app: MediaApp) {
        guard AppSettings.shared.allows(app) else { return }
        // 실행 중이 아닐 때 스크립트를 보내면 앱이 켜지므로 먼저 확인한다.
        guard app.isRunning else {
            if self.app == app { clear() }
            return
        }
        run(app.stateScript) { [weak self] result in self?.apply(result, from: app) }
    }

    private func apply(_ d: NSAppleEventDescriptor?, from app: MediaApp) {
        guard let d, d.numberOfItems >= 1 else { return }
        let state = d.atIndex(1)?.stringValue ?? "stopped"
        guard state != "stopped", d.numberOfItems >= 7 else {
            if self.app == app { clear() }
            return
        }
        let playing = state == "playing"
        // 다른 앱이 재생 중이면 일시정지된 앱으로 바꾸지 않는다.
        if let current = self.app, current != app, isPlaying, !playing { return }

        let t = Track(
            id: d.atIndex(2)?.stringValue ?? "",
            title: d.atIndex(3)?.stringValue ?? "",
            artist: d.atIndex(4)?.stringValue ?? "",
            album: d.atIndex(5)?.stringValue ?? "",
            duration: d.atIndex(6)?.doubleValue ?? 0
        )
        self.app = app
        if track != t { track = t }
        isPlaying = playing
        position = d.atIndex(7)?.doubleValue ?? 0
        positionDate = Date()

        if artworkTrackID != t.id {
            artworkTrackID = t.id
            loadArtwork(app, track: t)
        }
    }

    private func clear() {
        app = nil; track = nil; isPlaying = false
        artwork = nil; tint = .white; artworkTrackID = nil
    }

    // MARK: 앨범 아트

    private func loadArtwork(_ app: MediaApp, track: Track) {
        switch app {
        case .music:
            // 보관함에 없는 스트리밍 곡은 AppleScript로 아트를 읽을 수 없다(artwork 개수 0).
            // 그때는 iTunes Search API에서 같은 곡의 아트를 찾는다.
            run("tell application \"Music\" to get raw data of artwork 1 of current track") { [weak self] d in
                if let image = d.flatMap({ NSImage(data: $0.data) }) {
                    self?.setArtwork(image, for: track.id)
                } else {
                    self?.searchArtwork(for: track)
                }
            }
        case .spotify:
            run("tell application \"Spotify\" to get artwork url of current track") { [weak self] d in
                guard let s = d?.stringValue, let url = URL(string: s) else {
                    self?.setArtwork(nil, for: track.id); return
                }
                self?.download(url, for: track.id)
            }
        }
    }

    private func searchArtwork(for track: Track) {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [
            URLQueryItem(name: "term", value: "\(track.artist) \(track.title)"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "1"),
        ]
        URLSession.shared.dataTask(with: c.url!) { [weak self] data, _, _ in
            let results = data
                .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["results"] as? [[String: Any]]
            guard let small = results?.first?["artworkUrl100"] as? String,
                  let url = URL(string: small.replacingOccurrences(of: "100x100bb", with: "600x600bb")) else {
                DispatchQueue.main.async { self?.setArtwork(nil, for: track.id) }
                return
            }
            self?.download(url, for: track.id)
        }.resume()
    }

    private func download(_ url: URL, for trackID: String) {
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            let image = data.flatMap(NSImage.init(data:))
            DispatchQueue.main.async { self?.setArtwork(image, for: trackID) }
        }.resume()
    }

    private func setArtwork(_ image: NSImage?, for trackID: String) {
        guard artworkTrackID == trackID else { return }   // 그 사이 곡이 바뀌었으면 버린다
        artworkDirection = pendingDirection
        pendingDirection = 1
        artwork = image
        tint = image.flatMap(Self.accentColor).map { Color(nsColor: $0) } ?? .white
    }

    /// 평균색을 구한 뒤 검은 배경에서 잘 보이도록 밝기와 채도를 끌어올린다.
    private static func accentColor(of image: NSImage) -> NSColor? {
        guard let tiff = image.tiffRepresentation, let ci = CIImage(data: tiff),
              let out = CIFilter(name: "CIAreaAverage", parameters: [
                  kCIInputImageKey: ci, kCIInputExtentKey: CIVector(cgRect: ci.extent),
              ])?.outputImage else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        CIContext(options: [.workingColorSpace: NSNull()]).render(
            out, toBitmap: &px, rowBytes: 4,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil
        )
        let avg = NSColor(srgbRed: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        avg.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return NSColor(hue: h, saturation: min(s * 1.4, 0.85), brightness: max(b, 0.88), alpha: 1)
    }

    // MARK: AppleScript

    private func run(_ source: String, completion: ((NSAppleEventDescriptor?) -> Void)? = nil) {
        queue.async {
            var error: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
            if let error { NSLog("MiniIsland AppleScript error: \(error)") }
            DispatchQueue.main.async { completion?(error == nil ? result : nil) }
        }
    }
}

#if DEBUG
extension NowPlaying {
    /// 스냅샷용 가짜 재생 상태.
    func preview(_ track: Track?, artwork: NSImage?, elapsed: Double) {
        app = .music
        self.track = track
        isPlaying = track != nil
        self.artwork = artwork
        tint = .white
        position = elapsed
        positionDate = Date()
    }
}
#endif
