import AudioToolbox
import CoreAudio
import Foundation

/// 기본 출력 장치의 볼륨과 음소거 상태, 그리고 장치 종류에 맞는 아이콘. 값이 바뀌면 `onChange`를 부른다.
/// 유선(USB·Thunderbolt·HDMI 등) 출력 장치가 연결·해제되면 `onDeviceEvent`를 부른다.
/// Bluetooth 장치는 BluetoothMonitor가 따로 알리므로 여기서는 뺀다.
/// 시스템 볼륨 HUD 자체를 숨기려면 키 이벤트를 가로채야 해서(손쉬운 사용 권한) 하지 않는다.
@Observable
final class VolumeMonitor {
    private(set) var volume: Float = 0
    private(set) var isMuted = false
    /// 출력 장치 아이콘. nil이면 내장 스피커처럼 볼륨에 따라 음파가 바뀌는 스피커 기호를 쓴다.
    private(set) var deviceSymbol: String?

    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored var onDeviceEvent: ((_ name: String, _ symbol: String, _ connected: Bool) -> Void)?
    /// 지금 연결된 유선 출력 장치. 빠질 때는 장치 정보를 읽을 수 없으므로 이름과 아이콘을 미리 기억한다.
    @ObservationIgnored private var wiredOutputs: [AudioObjectID: (name: String, symbol: String)] = [:]
    @ObservationIgnored private var device = AudioObjectID(kAudioObjectUnknown)
    @ObservationIgnored private var listener: AudioObjectPropertyListenerBlock!
    /// 출력 장치를 바꾼 시각. 이어폰을 연결하면 새 장치가 자리 잡으며 볼륨 값을 몇 번 다시 알리는데,
    /// 이를 볼륨 알림으로 띄우면 기기 연결 알림과 겹쳐 두 번 뜨는 것처럼 보이므로 잠시 무시한다.
    @ObservationIgnored private var attachedAt = Date.distantPast
    private static let settleInterval: TimeInterval = 2

    private static let volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
    )
    private static let muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
    )
    private static let defaultDeviceAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )

    init() {
        listener = { [weak self] _, _ in self?.read(notify: true) }
        var address = Self.defaultDeviceAddress
        // 출력 장치가 바뀌면(이어폰 연결 등) 새 장치에 다시 붙는다.
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            self?.attach()
        }
        attach()

        var devices = Self.devicesAddress
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &devices, .main) { [weak self] _, _ in
            self?.devicesChanged()
        }
        wiredOutputs = Self.currentWiredOutputs()
    }

    private static let devicesAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDevices,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )

    private func devicesChanged() {
        let now = Self.currentWiredOutputs()
        for (id, info) in now where wiredOutputs[id] == nil { onDeviceEvent?(info.name, info.symbol, true) }
        for (id, info) in wiredOutputs where now[id] == nil { onDeviceEvent?(info.name, info.symbol, false) }
        wiredOutputs = now
    }

    /// 내장·Bluetooth·가상 장치를 뺀, 소리를 낼 수 있는 장치.
    private static func currentWiredOutputs() -> [AudioObjectID: (name: String, symbol: String)] {
        var address = devicesAddress
        var size = UInt32(0)
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [:] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [:] }

        var result: [AudioObjectID: (name: String, symbol: String)] = [:]
        for id in ids where hasOutput(id) {
            switch transport(id) {
            case kAudioDeviceTransportTypeUSB, kAudioDeviceTransportTypeThunderbolt, kAudioDeviceTransportTypeFireWire,
                 kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort, kAudioDeviceTransportTypePCI:
                let name = string(id, kAudioObjectPropertyName) ?? "오디오 기기"
                result[id] = (name, symbol(for: id) ?? "hifispeaker.fill")
            default:
                continue
            }
        }
        return result
    }

    private static func hasOutput(_ device: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                 mScope: kAudioDevicePropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(0)
        return AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr && size > 0
    }

    private static func transport(_ device: AudioObjectID) -> UInt32 {
        var value = UInt32(0)
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value)
        return value
    }

    private func attach() {
        if device != kAudioObjectUnknown {
            var v = Self.volumeAddress, m = Self.muteAddress
            AudioObjectRemovePropertyListenerBlock(device, &v, .main, listener)
            AudioObjectRemovePropertyListenerBlock(device, &m, .main, listener)
        }
        var address = Self.defaultDeviceAddress
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr else { return }
        device = id
        deviceSymbol = Self.symbol(for: id)
        attachedAt = .now

        var v = Self.volumeAddress, m = Self.muteAddress
        AudioObjectAddPropertyListenerBlock(device, &v, .main, listener)
        AudioObjectAddPropertyListenerBlock(device, &m, .main, listener)
        read(notify: false)
    }

    /// 연결 방식(내장·Bluetooth·HDMI·AirPlay·USB)과 이름으로 아이콘을 고른다.
    private static func symbol(for device: AudioObjectID) -> String? {
        let name = string(device, kAudioObjectPropertyName) ?? ""
        switch transport(device) {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return BluetoothMonitor.headphoneSymbol(for: name) ?? "headphones"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort:
            return "tv"
        case kAudioDeviceTransportTypeAirPlay:
            return "airplay.audio"
        case kAudioDeviceTransportTypeUSB, kAudioDeviceTransportTypeThunderbolt:
            return BluetoothMonitor.headphoneSymbol(for: name) ?? "hifispeaker.fill"
        default:
            // 내장: 헤드폰 단자("외장 헤드폰")면 헤드폰, 아니면 스피커.
            return BluetoothMonitor.headphoneSymbol(for: name)
        }
    }

    private static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    // MARK: 직접 조절 (볼륨 키를 가로챌 때)

    /// 볼륨을 delta만큼 바꾼다. 이 장치의 볼륨을 바꿀 수 없으면 false.
    func adjust(by delta: Float) -> Bool {
        var address = Self.volumeAddress
        guard Self.isSettable(device, &address) else { return false }
        attachedAt = .distantPast   // 사용자가 직접 바꾼 값은 장치를 막 바꿨어도 보여 준다
        // 시스템처럼 칸 경계에 맞춘다.
        let step = abs(delta)
        var value = ((volume / step).rounded() * step + delta)
        value = min(1, max(0, value))
        var v = Float32(value)
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
        if delta > 0 && isMuted { setMuted(false) }
        return true
    }

    func toggleMute() -> Bool {
        var address = Self.muteAddress
        guard Self.isSettable(device, &address) else { return false }
        attachedAt = .distantPast
        setMuted(!isMuted)
        return true
    }

    private func setMuted(_ muted: Bool) {
        var address = Self.muteAddress
        var m = UInt32(muted ? 1 : 0)
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m)
    }

    private static func isSettable(_ device: AudioObjectID, _ address: inout AudioObjectPropertyAddress) -> Bool {
        var settable = DarwinBoolean(false)
        return AudioObjectHasProperty(device, &address)
            && AudioObjectIsPropertySettable(device, &address, &settable) == noErr
            && settable.boolValue
    }

    private func read(notify: Bool) {
        var address = Self.volumeAddress
        var v = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        if AudioObjectGetPropertyData(device, &address, 0, nil, &size, &v) == noErr { volume = v }

        address = Self.muteAddress
        var m = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        if AudioObjectGetPropertyData(device, &address, 0, nil, &size, &m) == noErr { isMuted = m != 0 }

        if notify && Date.now.timeIntervalSince(attachedAt) > Self.settleInterval { onChange?() }
    }
}
