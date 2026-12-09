import AppKit
import ApplicationServices

/// 볼륨·밝기 키를 시스템보다 먼저 받아 직접 처리하고 삼킨다. 그래서 macOS의 볼륨·밝기 알림이 뜨지 않는다.
/// 이벤트 탭은 손쉬운 사용 권한이 있어야 만들 수 있다. 권한이 없으면 시스템 기본 동작 그대로 둔다.
final class MediaKeyTap {
    enum Key { case volumeUp, volumeDown, mute, brightnessUp, brightnessDown }

    /// 키를 처리했으면 true. false면 이벤트를 시스템에 넘긴다(예: 조절할 수 없는 출력 장치).
    var handler: ((_ key: Key, _ fine: Bool) -> Bool)?

    private var tap: CFMachPort?
    private var retryTimer: Timer?

    /// 권한이 없으면 한 번 요청하고, 사용자가 허용할 때까지 2초마다 다시 확인한다.
    func start() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        if AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary) {
            install()
            return
        }
        retryTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            guard AXIsProcessTrusted() else { return }
            timer.invalidate()
            self?.install()
        }
    }

    private func install() {
        guard tap == nil else { return }
        let mask = CGEventMask(1) << 14   // NSEvent.EventType.systemDefined
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, info in
                let me = Unmanaged<MediaKeyTap>.fromOpaque(info!).takeUnretainedValue()
                return me.handle(type, event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        // 처리가 늦으면 시스템이 탭을 끈다. 다시 켠다.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else {
            return Unmanaged.passUnretained(event)
        }
        // data1: 위 16비트 키 코드, 그 아래 8비트 눌림 상태(0xA 누름, 0xB 뗌)
        let code = Int32((ns.data1 & 0xFFFF_0000) >> 16)
        let isDown = (ns.data1 & 0xFF00) >> 8 == 0xA

        let key: Key
        switch code {
        case NX_KEYTYPE_SOUND_UP: key = .volumeUp
        case NX_KEYTYPE_SOUND_DOWN: key = .volumeDown
        case NX_KEYTYPE_MUTE: key = .mute
        case NX_KEYTYPE_BRIGHTNESS_UP: key = .brightnessUp
        case NX_KEYTYPE_BRIGHTNESS_DOWN: key = .brightnessDown
        default: return Unmanaged.passUnretained(event)
        }
        // 키를 뗄 때는 할 일이 없지만, 누름을 삼켰다면 뗌도 같이 삼킨다.
        guard isDown else { return handledKeys.contains(code) ? nil : Unmanaged.passUnretained(event) }

        // 시스템처럼 ⌥⇧를 누르고 있으면 네 배 잘게 조절한다.
        let fine = ns.modifierFlags.contains([.option, .shift])
        if handler?(key, fine) == true {
            handledKeys.insert(code)
            return nil
        }
        handledKeys.remove(code)
        return Unmanaged.passUnretained(event)
    }

    private var handledKeys: Set<Int32> = []
}
