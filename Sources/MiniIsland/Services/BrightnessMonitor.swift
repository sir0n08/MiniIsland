import CoreGraphics
import Foundation

/// 내장 화면 밝기. 공개 API가 없어 비공개 프레임워크 DisplayServices를 실행 중에 불러 쓴다.
/// 불러오지 못하면(외장 화면만 있거나 OS가 바뀐 경우) 아무것도 하지 않는다.
final class BrightnessMonitor {
    /// 사용자가 밝기를 바꿨을 때 0...1 값으로 부른다.
    var onChange: ((Float) -> Void)?
    /// 알림이 떠 있는 동안에는 작은 변화도 따라가도록 IslandModel이 알려준다.
    var isShowing: () -> Bool = { false }

    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias Register = @convention(c) (CGDirectDisplayID, UnsafeRawPointer?, CFNotificationCallback) -> Int32

    private var last: Float?
    private var display: CGDirectDisplayID?
    private var setBrightness: SetBrightness?

    func start() {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW),
              let getSym = dlsym(handle, "DisplayServicesGetBrightness"),
              let regSym = dlsym(handle, "DisplayServicesRegisterForBrightnessChangeNotifications"),
              let display = Self.builtinDisplay() else { return }

        self.display = display
        if let setSym = dlsym(handle, "DisplayServicesSetBrightness") {
            setBrightness = unsafeBitCast(setSym, to: SetBrightness.self)
        }
        let get = unsafeBitCast(getSym, to: GetBrightness.self)
        var value: Float = 0
        if get(display, &value) == 0 { last = value }

        let register = unsafeBitCast(regSym, to: Register.self)
        _ = register(display, Unmanaged.passUnretained(self).toOpaque()) { _, observer, _, _, info in
            guard let observer,
                  let dict = info as NSDictionary?,
                  let raw = dict["value"],
                  let value = Float("\(raw)") else { return }
            let monitor = Unmanaged<BrightnessMonitor>.fromOpaque(observer).takeUnretainedValue()
            DispatchQueue.main.async { monitor.update(value) }
        }
    }

    /// 밝기를 delta만큼 바꾼다(밝기 키를 가로챌 때). 내장 화면이 없으면 false.
    func adjust(by delta: Float) -> Bool {
        guard let display, let setBrightness, let current = last else { return false }
        let step = abs(delta)
        let value = min(1, max(0, (current / step).rounded() * step + delta))
        guard setBrightness(display, value) == 0 else { return false }
        // 변경 알림이 오기 전에 바로 보여주고, 뒤따르는 알림은 같은 값이라 무시된다.
        last = value
        onChange?(value)
        return true
    }

    /// 자동 밝기는 아주 조금씩 여러 번 바뀐다. 한 번에 크게 바뀐 것(밝기 키 한 칸 = 1/16)만
    /// 사용자 조작으로 보고, 알림이 떠 있는 동안에는 슬라이더처럼 작은 변화도 따라간다.
    private func update(_ value: Float) {
        defer { last = value }
        guard let last else { return }
        let delta = abs(value - last)
        if delta >= 0.03 || (delta > 0.001 && isShowing()) {
            onChange?(value)
        }
    }

    private static func builtinDisplay() -> CGDirectDisplayID? {
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &ids, &count)
        return ids.first { CGDisplayIsBuiltin($0) != 0 }
    }
}
