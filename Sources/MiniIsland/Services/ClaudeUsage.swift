import Foundation

/// Claude 요금제 사용 한도(5시간·주간).
///
/// Claude Code가 상태줄 명령(`MiniIsland --claude-status`)에 넘기는 JSON의 `rate_limits`를 받는다.
/// 그 프로세스가 값을 파일에 남기고 분산 알림을 보내면, 실행 중인 앱이 읽어 섬에 보인다.
/// 파일로도 남겨 두므로 앱을 나중에 켜도 마지막 값을 보인다.
///
/// `rate_limits`는 Pro·Max 구독자에게만, 세션의 첫 응답 뒤부터 온다.
@Observable
final class ClaudeUsage {
    struct Window: Codable, Equatable {
        /// 0~100.
        var percent: Double
        var resetsAt: Date
    }

    struct Limits: Codable, Equatable {
        var fiveHour: Window?
        var sevenDay: Window?
    }

    static let statusArgument = "--claude-status"
    private static let notification = Notification.Name("local.miniisland.claudeUsage")

    /// 한도가 이만큼 넘으면 접힌 섬에 잠깐 알린다.
    static let alertThresholds: [Double] = [80, 95]

    private(set) var limits = Limits()
    /// 초기화 시각이 지나면 옮겨 다시 그리게 한다.
    private var now = Date()

    /// 초기화 시각이 지난 창은 버린다(Claude Code도 그렇게 한다).
    var fiveHour: Window? { limits.fiveHour.flatMap { $0.resetsAt > now ? $0 : nil } }
    var sevenDay: Window? { limits.sevenDay.flatMap { $0.resetsAt > now ? $0 : nil } }
    var hasData: Bool { fiveHour != nil || sevenDay != nil }

    /// 한도가 알림 기준을 넘어설 때. (창 이름, 퍼센트)
    @ObservationIgnored var onThreshold: ((String, Int) -> Void)?
    @ObservationIgnored private var expiry: DispatchWorkItem?

    // MARK: 상태줄 프로세스

    /// 상태줄로 실행됐을 때. 표준 입력의 상태줄 JSON에서 한도를 꺼내 앱에 넘기고,
    /// Claude Code 아래에 보일 한 줄을 찍고 끝낸다.
    static func runStatusLine() -> Never {
        let data = FileHandle.standardInput.readDataToEndOfFile()
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let model = (json["model"] as? [String: Any])?["display_name"] as? String ?? "Claude"
        var line = model
        if let raw = json["rate_limits"] as? [String: Any] {
            let limits = Limits(fiveHour: window(raw["five_hour"]), sevenDay: window(raw["seven_day"]))
            if let data = try? JSONEncoder().encode(limits) {
                try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: fileURL, options: .atomic)
                DistributedNotificationCenter.default().postNotificationName(notification, object: nil, deliverImmediately: true)
            }
            if let w = limits.fiveHour { line += " · 5시간 \(Int(w.percent.rounded()))%" }
            if let w = limits.sevenDay { line += " · 주간 \(Int(w.percent.rounded()))%" }
        }
        print(line)
        exit(0)
    }

    private static func window(_ raw: Any?) -> Window? {
        guard let raw = raw as? [String: Any],
              let percent = (raw["used_percentage"] as? NSNumber)?.doubleValue,
              let resets = (raw["resets_at"] as? NSNumber)?.doubleValue else { return nil }
        return Window(percent: percent, resetsAt: Date(timeIntervalSince1970: resets))
    }

    private static var fileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MiniIsland/claude-usage.json")
    }

    // MARK: 앱 쪽

    func start() {
        load(alert: false)
        DistributedNotificationCenter.default().addObserver(forName: Self.notification, object: nil, queue: .main) { [weak self] _ in
            self?.load(alert: true)
        }
    }

    private func load(alert: Bool) {
        guard let data = try? Data(contentsOf: Self.fileURL),
              let new = try? JSONDecoder().decode(Limits.self, from: data) else { return }
        let old = limits
        limits = new
        now = .now
        if alert {
            check("5시간", old.fiveHour, new.fiveHour)
            check("주간", old.sevenDay, new.sevenDay)
        }
        scheduleExpiry()
    }

    /// 같은 창 안에서 기준선을 아래에서 위로 넘을 때만 알린다.
    private func check(_ name: String, _ old: Window?, _ new: Window?) {
        guard let new else { return }
        let before = old?.resetsAt == new.resetsAt ? old!.percent : 0
        if let crossed = Self.alertThresholds.last(where: { before < $0 && new.percent >= $0 }) {
            onThreshold?(name, Int(crossed))
        }
    }

    /// 가장 가까운 초기화 시각에 다시 그리게 한다(지난 창을 숨긴다).
    private func scheduleExpiry() {
        expiry?.cancel()
        let next = [limits.fiveHour, limits.sevenDay].compactMap { $0?.resetsAt }.filter { $0 > .now }.min()
        guard let next else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            now = .now
            scheduleExpiry()
        }
        expiry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + next.timeIntervalSinceNow + 1, execute: work)
    }

    #if DEBUG
    func preview(_ limits: Limits) { self.limits = limits }
    #endif
}
