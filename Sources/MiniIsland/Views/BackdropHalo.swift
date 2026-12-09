import AppKit
import CoreImage
import SwiftUI

/// 섬 뒤에 깔리는 번진 배경 블러. Alcove처럼 섬 주변의 뒤 화면이 흐리고 어둡게 가라앉아 섬이 떠 보인다.
/// 창 뒤를 흐리게 하는 NSVisualEffectView(behindWindow)를 가장자리가 부드럽게 사라지는 마스크로 오려 쓴다.
/// 마스크는 9조각 늘림 이미지라 섬 크기가 애니메이션으로 바뀌어도 가장자리 모양이 유지된다.
struct BackdropHalo: NSViewRepresentable {
    /// 섬 바깥으로 번지는 폭.
    static let feather: CGFloat = 22

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = PassthroughEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.maskImage = Self.mask
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}

    /// 둥근 사각형을 흐려 만든 부드러운 가장자리 마스크.
    private static let mask: NSImage = {
        let f = feather, r: CGFloat = 24
        let cap = r + 2 * f
        let side = 2 * cap + 1
        let size = NSSize(width: side, height: side)

        let base = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: f, dy: f), xRadius: r, yRadius: r).fill()
            return true
        }
        var image = base
        if let cg = base.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let ci = CIImage(cgImage: cg)
            let scale = CGFloat(cg.width) / side
            let blurred = ci.clampedToExtent().applyingGaussianBlur(sigma: f / 2 * scale).cropped(to: ci.extent)
            if let out = CIContext().createCGImage(blurred, from: ci.extent) {
                image = NSImage(cgImage: out, size: size)
            }
        }
        image.capInsets = NSEdgeInsets(top: cap, left: cap, bottom: cap, right: cap)
        image.resizingMode = .stretch
        return image
    }()
}

/// 클릭을 받지 않는 효과 뷰. 클릭은 뒤 앱이나 섬으로 넘어간다.
private final class PassthroughEffectView: NSVisualEffectView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
