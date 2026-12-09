import Foundation
import IOKit.ps

/// 내장 배터리 잔량과 전원 연결 상태. 전원이 연결되는 순간 `onPlugIn`을,
/// 배터리로 쓰다가 20%·10% 아래로 처음 내려갈 때 `onLowBattery`를 부른다.
@Observable
final class PowerMonitor {
    private(set) var percent = 100
    private(set) var isPluggedIn = false
    private(set) var hasBattery = false

    @ObservationIgnored var onPlugIn: ((Int) -> Void)?
    @ObservationIgnored var onLowBattery: ((Int) -> Void)?
    /// 이미 경고한 가장 낮은 기준. 충전하거나 기준 위로 올라가면 다시 경고한다.
    @ObservationIgnored private var warnedLevel: Int?
    static let lowBatteryLevels = [20, 10]
    @ObservationIgnored private var source: CFRunLoopSource?

    init() {
        read()
        // C 콜백은 캡처를 못 하므로 알림으로 넘긴다.
        let source = IOPSNotificationCreateRunLoopSource({ _ in
            NotificationCenter.default.post(name: .powerSourceChanged, object: nil)
        }, nil).takeRetainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        self.source = source

        NotificationCenter.default.addObserver(forName: .powerSourceChanged, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            let wasPluggedIn = isPluggedIn
            read()
            if isPluggedIn && !wasPluggedIn { onPlugIn?(percent) }
            checkLowBattery()
        }
    }

    private func checkLowBattery() {
        guard hasBattery, !isPluggedIn else { warnedLevel = nil; return }
        if let w = warnedLevel, percent > w { warnedLevel = nil }
        guard let level = Self.lowBatteryLevels.last(where: { percent <= $0 }),
              warnedLevel.map({ level < $0 }) ?? true else { return }
        warnedLevel = level
        onLowBattery?(percent)
    }

    private func read() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  desc[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            let current = desc[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = desc[kIOPSMaxCapacityKey] as? Int ?? 100
            hasBattery = true
            percent = max > 0 ? current * 100 / max : 0
            isPluggedIn = desc[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            return
        }
    }
}

extension Notification.Name {
    static let powerSourceChanged = Notification.Name("MiniIsland.powerSourceChanged")
}
