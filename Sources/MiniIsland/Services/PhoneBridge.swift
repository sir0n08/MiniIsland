import CoreBluetooth
import Foundation

/// Android 폰과 BLE로 이어져 걸려 온 전화를 섬에 띄운다.
///
/// Mac이 peripheral로 서비스를 광고하고, 폰(android/ 앱)이 central로 붙는다.
/// - event: 폰 → Mac write. `{"state":"ringing|offhook|idle","number":"…","name":"…","outgoing":true}`
///   (`outgoing`은 내가 건 전화일 때만 붙는다)
/// - command: Mac → 폰 notify. `reject`(거절·통화 종료) 또는 `mute`(벨소리 끄기)
///
/// 두 characteristic 모두 암호화를 요구하므로, 처음 붙을 때 OS 페어링을 거친 기기만 쓸 수 있다.
/// UUID와 메시지 형식을 바꾸면 android/ 앱의 `Protocol.kt`도 같이 고친다.
@Observable
final class PhoneBridge: NSObject {
    static let shared = PhoneBridge()

    static let serviceUUID = CBUUID(string: "8F46D0AF-B342-401F-9856-CC0527AAF9EB")
    static let eventUUID = CBUUID(string: "DDD8A74C-EC2E-4FBC-8162-29E2B1B5E913")
    static let commandUUID = CBUUID(string: "64ED49FF-7332-4C17-88B1-ECEC7BFFB812")

    enum CallState: String, Decodable { case ringing, offhook, idle }

    struct Call: Equatable {
        var state: CallState
        var number: String
        var name: String?
        /// 내가 건 전화. 상대가 받았는지는 기본 전화 앱이 아니면 알 수 없으므로
        /// 통화 시간을 재지 않고 "발신 중"으로만 보인다.
        var outgoing = false
        /// 이 상태가 된 시각. 통화 중이면 통화 시간을 여기서 잰다.
        var since: Date
        var title: String { name ?? (number.isEmpty ? "알 수 없는 번호" : number) }
        /// 접힌 섬 오른쪽에 통화 시간 대신 이름을 둘지. 벨이 울리거나 내가 건 전화일 때.
        var showsTitleCompact: Bool { state == .ringing || outgoing }
    }

    enum Command: String { case reject, mute }

    enum Status: Equatable {
        case off
        case starting
        /// 블루투스가 꺼졌거나 권한이 없음.
        case unavailable(String)
        case advertising
    }

    /// 지금 울리거나 통화 중인 전화. 끝나면 nil.
    private(set) var call: Call?
    private(set) var status: Status = .off
    /// command를 구독한(연결된) 폰 수.
    private(set) var connectedCount = 0

    @ObservationIgnored private var manager: CBPeripheralManager?
    @ObservationIgnored private var commandCharacteristic: CBMutableCharacteristic?
    @ObservationIgnored private var subscribers: [CBCentral] = []
    @ObservationIgnored private var pendingCommand: Data?
    @ObservationIgnored private var staleWork: DispatchWorkItem?

    /// 폰이 idle을 못 보내고 끊겨도 섬에 전화가 남지 않게, 이 시간 동안 소식이 없으면 지운다.
    private static let ringTimeout: TimeInterval = 90

    func setEnabled(_ enabled: Bool) {
        if enabled {
            guard manager == nil else { return }
            status = .starting
            manager = CBPeripheralManager(delegate: self, queue: .main)
        } else {
            manager?.stopAdvertising()
            manager?.removeAllServices()
            manager = nil
            subscribers = []
            connectedCount = 0
            status = .off
            update(nil)
        }
    }

    func send(_ command: Command) {
        guard let manager, let characteristic = commandCharacteristic else { return }
        let data = Data(command.rawValue.utf8)
        if !manager.updateValue(data, for: characteristic, onSubscribedCentrals: nil) {
            pendingCommand = data   // 보낼 줄이 차 있으면 peripheralManagerIsReady에서 다시 보낸다
        }
    }

    private func update(_ call: Call?) {
        staleWork?.cancel()
        self.call = call
        guard call != nil else { return }
        let work = DispatchWorkItem { [weak self] in
            if self?.call?.state == .ringing { self?.update(nil) }
        }
        staleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.ringTimeout, execute: work)
    }

    private struct Event: Decodable {
        var state: CallState
        var number: String?
        var name: String?
        var outgoing: Bool?
    }

    /// 받은 event를 반영한다. 형식이 틀리면 false.
    @discardableResult
    func handle(_ data: Data) -> Bool {
        guard let event = try? JSONDecoder().decode(Event.self, from: data) else { return false }
        switch event.state {
        case .idle:
            update(nil)
        case .ringing, .offhook:
            let name = event.name.flatMap { $0.isEmpty ? nil : $0 }
            // 같은 상태가 다시 오면(재전송) 시작 시각을 유지한다.
            let since = call?.state == event.state ? call!.since : .now
            update(Call(state: event.state, number: event.number ?? call?.number ?? "", name: name ?? call?.name, outgoing: event.outgoing ?? false, since: since))
        }
        return true
    }

    private func publish() {
        guard let manager else { return }
        let event = CBMutableCharacteristic(
            type: Self.eventUUID, properties: [.write],
            value: nil, permissions: [.writeEncryptionRequired])
        let command = CBMutableCharacteristic(
            type: Self.commandUUID, properties: [.notify],
            value: nil, permissions: [.readEncryptionRequired])
        let service = CBMutableService(type: Self.serviceUUID, primary: true)
        service.characteristics = [event, command]
        commandCharacteristic = command
        manager.removeAllServices()
        manager.add(service)
    }
}

extension PhoneBridge: CBPeripheralManagerDelegate {
    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        switch peripheral.state {
        case .poweredOn:
            publish()
        case .poweredOff:
            status = .unavailable("블루투스가 꺼져 있습니다.")
        case .unauthorized:
            status = .unavailable("시스템 설정 → 개인정보 보호 및 보안 → 블루투스에서 MiniIsland를 허용해야 합니다.")
        case .unsupported:
            status = .unavailable("이 Mac은 BLE peripheral을 지원하지 않습니다.")
        default:
            status = .starting
        }
        if peripheral.state != .poweredOn {
            subscribers = []
            connectedCount = 0
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        if let error {
            status = .unavailable("서비스 등록 실패: \(error.localizedDescription)")
            return
        }
        peripheral.startAdvertising([
            CBAdvertisementDataServiceUUIDsKey: [Self.serviceUUID],
            CBAdvertisementDataLocalNameKey: "MiniIsland",
        ])
    }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        status = error.map { .unavailable("광고 실패: \($0.localizedDescription)") } ?? .advertising
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        // 긴 쓰기(prepared write)는 offset별로 나뉘어 한꺼번에 온다.
        let parts = requests.filter { $0.characteristic.uuid == Self.eventUUID }.sorted { $0.offset < $1.offset }
        guard let first = requests.first else { return }
        guard !parts.isEmpty else {
            peripheral.respond(to: first, withResult: .requestNotSupported)
            return
        }
        let data = parts.reduce(into: Data()) { $0.append($1.value ?? Data()) }
        peripheral.respond(to: first, withResult: handle(data) ? .success : .unlikelyError)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        guard !subscribers.contains(where: { $0.identifier == central.identifier }) else { return }
        subscribers.append(central)
        connectedCount = subscribers.count
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        subscribers.removeAll { $0.identifier == central.identifier }
        connectedCount = subscribers.count
        if subscribers.isEmpty { update(nil) }   // 폰이 끊기면 남은 전화 표시를 지운다
    }

    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        guard let data = pendingCommand, let characteristic = commandCharacteristic else { return }
        if peripheral.updateValue(data, for: characteristic, onSubscribedCentrals: nil) { pendingCommand = nil }
    }
}

#if DEBUG
extension PhoneBridge {
    /// 스냅샷용.
    func preview(_ call: Call?) { self.call = call }
}
#endif
