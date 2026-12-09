import Foundation
import IOBluetooth

/// 블루투스 기기 연결·해제 감지. AirPods 배터리는 공개 API가 없어 다루지 않는다.
final class BluetoothMonitor: NSObject {
    var onEvent: ((_ name: String, _ symbol: String, _ connected: Bool) -> Void)?

    private var connectNotification: IOBluetoothUserNotification?
    private var startedAt = Date()

    func start() {
        startedAt = Date()
        connectNotification = IOBluetoothDevice.register(
            forConnectNotifications: self,
            selector: #selector(deviceConnected(_:device:))
        )
    }

    @objc private func deviceConnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        device.register(forDisconnectNotification: self, selector: #selector(deviceDisconnected(_:device:)))
        // 등록 직후에는 이미 연결된 기기들도 알림이 오므로 무시한다.
        guard Date().timeIntervalSince(startedAt) > 2 else { return }
        report(device, connected: true)
    }

    @objc private func deviceDisconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        note.unregister()
        report(device, connected: false)
    }

    private func report(_ device: IOBluetoothDevice, connected: Bool) {
        let name = device.name ?? "Bluetooth 기기"
        DispatchQueue.main.async { self.onEvent?(name, Self.symbol(for: device, name: name), connected) }
    }

    /// 이름으로 알아볼 수 있는 이어폰·헤드폰 기호. 볼륨 알림도 같이 쓴다.
    static func headphoneSymbol(for name: String) -> String? {
        let n = name.lowercased()
        if n.contains("airpods max") { return "airpodsmax" }
        if n.contains("airpods pro") { return "airpodspro" }
        if n.contains("airpods") { return "airpods" }
        if n.contains("earpods") { return "earpods" }
        if n.contains("beats") { return "beats.headphones" }
        if n.contains("headphone") || n.contains("headset") || n.contains("헤드폰") || n.contains("헤드셋") { return "headphones" }
        return nil
    }

    private static func symbol(for device: IOBluetoothDevice, name: String) -> String {
        if let s = headphoneSymbol(for: name) { return s }
        let n = name.lowercased()
        if n.contains("keyboard") { return "keyboard" }
        if n.contains("trackpad") { return "rectangle.and.hand.point.up.left" }
        if n.contains("mouse") { return "magicmouse" }
        if device.deviceClassMajor == kBluetoothDeviceClassMajorAudio { return "headphones" }
        return "dot.radiowaves.left.and.right"
    }
}
