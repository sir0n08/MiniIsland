import AppKit

/// 섬의 타이머와 뽀모도로.
/// 남은 시간은 끝나는 시각(endDate)으로 들고 있어서, 화면은 SwiftUI의 카운트다운 글자가 알아서 갱신하고
/// 앱은 끝나는 순간 한 번만 깨어난다(초마다 타이머를 돌리지 않는다).
@Observable
final class FocusTimer {
    enum Mode: Equatable {
        case timer(minutes: Int)
        case pomodoro
    }

    enum Phase: Equatable {
        case focus, shortBreak, longBreak

        var minutes: Int {
            switch self {
            case .focus: 25
            case .shortBreak: 5
            case .longBreak: 15
            }
        }
    }

    /// 집중을 이만큼 마치면 긴 휴식.
    static let roundsPerSet = 4

    private(set) var mode: Mode?
    private(set) var phase: Phase = .focus
    /// 지금(또는 마지막으로) 진행한 집중 회차. 1부터.
    private(set) var round = 1
    private(set) var endDate: Date?
    /// 일시정지 중이면 남은 시간.
    private(set) var pausedRemaining: TimeInterval?

    var isActive: Bool { mode != nil }
    var isPaused: Bool { pausedRemaining != nil }

    /// 단계가 끝날 때. 다음 단계가 있으면(뽀모도로) 그 단계가 이미 시작된 뒤에 부른다.
    @ObservationIgnored var onFinish: ((_ finished: Mode, _ next: Phase?) -> Void)?
    @ObservationIgnored private var work: DispatchWorkItem?

    /// 지금 단계 길이(초).
    var duration: TimeInterval {
        switch mode {
        case .timer(let minutes): TimeInterval(minutes * 60)
        case .pomodoro: TimeInterval(phase.minutes * 60)
        case nil: 0
        }
    }

    var remaining: TimeInterval {
        if let pausedRemaining { return pausedRemaining }
        return max(0, endDate?.timeIntervalSinceNow ?? 0)
    }

    var title: String {
        switch mode {
        case .timer(let minutes): "타이머 \(minutes)분"
        case .pomodoro:
            switch phase {
            case .focus: "집중 \(round)/\(Self.roundsPerSet)"
            case .shortBreak: "휴식"
            case .longBreak: "긴 휴식"
            }
        case nil: ""
        }
    }

    var symbol: String {
        switch (mode, phase) {
        case (.timer?, _): "timer"
        case (.pomodoro?, .focus): "flame.fill"
        default: "cup.and.saucer.fill"
        }
    }

    func start(minutes: Int) {
        mode = .timer(minutes: minutes)
        phase = .focus
        run(for: TimeInterval(minutes * 60))
    }

    func startPomodoro() {
        mode = .pomodoro
        phase = .focus
        round = 1
        run(for: TimeInterval(phase.minutes * 60))
    }

    func pause() {
        guard isActive, !isPaused else { return }
        pausedRemaining = remaining
        endDate = nil
        work?.cancel()
    }

    func resume() {
        guard let left = pausedRemaining else { return }
        run(for: left)
    }

    func togglePause() { isPaused ? resume() : pause() }

    func stop() {
        work?.cancel()
        mode = nil
        endDate = nil
        pausedRemaining = nil
    }

    private func run(for seconds: TimeInterval) {
        work?.cancel()
        pausedRemaining = nil
        endDate = Date().addingTimeInterval(seconds)
        let work = DispatchWorkItem { [weak self] in self?.finish() }
        self.work = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// 타이머는 끝내고, 뽀모도로는 집중 → 휴식 → 집중 … 으로 이어 간다.
    private func finish() {
        guard let finished = mode else { return }
        switch finished {
        case .timer:
            stop()
            onFinish?(finished, nil)
        case .pomodoro:
            switch phase {
            case .focus:
                phase = round % Self.roundsPerSet == 0 ? .longBreak : .shortBreak
            case .shortBreak, .longBreak:
                round = round % Self.roundsPerSet + 1
                phase = .focus
            }
            run(for: TimeInterval(phase.minutes * 60))
            onFinish?(finished, phase)
        }
    }
}
