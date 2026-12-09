import AppKit
import ApplicationServices

/// 앞에 있는 앱의 메뉴가 노치 옆 섬 자리까지 차지하는지 살핀다.
/// 메뉴가 많은 앱(Figma 등)은 메뉴 일부가 노치 오른쪽으로 넘어가는데, 노치 좌우로 넓어진 섬이 그 메뉴를 가린다.
/// 메뉴 위치는 손쉬운 사용 API로 읽는다(권한이 없으면 겹치지 않는다고 본다).
final class MenuBarMonitor {
    /// 겹침 여부가 바뀌면 불린다.
    var onChange: ((Bool) -> Void)?
    /// 노치 옆 섬이 차지할 가로 범위(화면 좌표, 왼쪽 원점).
    var guardedRange: () -> ClosedRange<CGFloat>? = { nil }

    private(set) var isCrowded = false
    private var timer: Timer?
    private var observer: NSObjectProtocol?

    func start() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.check() }
        // 같은 앱 안에서도 문서를 열면 메뉴가 늘어난다(Figma 등). 가볍게 주기적으로 다시 본다.
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.check() }
        check()
    }

    /// 섬을 띄운 화면. 이 화면의 메뉴 막대만 본다.
    var screen: NSScreen?

    private func check() {
        let crowded = menusOverlap()
        guard crowded != isCrowded else { return }
        isCrowded = crowded
        onChange?(crowded)
    }

    private func menusOverlap() -> Bool {
        guard AXIsProcessTrusted(),
              let screen, let range = guardedRange(),
              let app = NSWorkspace.shared.frontmostApplication else { return false }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        // 앞 앱이 응답하지 않으면 기본 6초씩 기다리며 섬 전체가 멈춘다. 짧게 끊고 다음 확인에 맡긴다.
        AXUIElementSetMessagingTimeout(element, 0.25)
        guard let menuBar: AXUIElement = attribute(element, kAXMenuBarAttribute),
              let items: [AXUIElement] = attribute(menuBar, kAXChildrenAttribute) else { return false }

        // 손쉬운 사용 좌표는 주 화면 왼쪽 위가 원점이다. 이 화면의 메뉴 막대 줄만 본다.
        let primaryHeight = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
        let barTop = primaryHeight - screen.frame.maxY
        let barBottom = barTop + max(24, screen.safeAreaInsets.top)

        for item in items {
            guard let origin = point(item), let size = size(item), size.width > 0 else { continue }
            let midY = origin.y + size.height / 2
            guard midY >= barTop, midY <= barBottom else { continue }
            if origin.x < range.upperBound && origin.x + size.width > range.lowerBound { return true }
        }
        return false
    }

    private func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? T
    }

    private func point(_ element: AXUIElement) -> CGPoint? {
        guard let value: AXValue = attribute(element, kAXPositionAttribute) else { return nil }
        var p = CGPoint.zero
        return AXValueGetValue(value, .cgPoint, &p) ? p : nil
    }

    private func size(_ element: AXUIElement) -> CGSize? {
        guard let value: AXValue = attribute(element, kAXSizeAttribute) else { return nil }
        var s = CGSize.zero
        return AXValueGetValue(value, .cgSize, &s) ? s : nil
    }
}
