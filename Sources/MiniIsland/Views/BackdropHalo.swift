import AppKit
import CoreImage
import SwiftUI

/// 섬 뒤에 깔리는 번진 배경 블러. Alcove처럼 섬 주변의 뒤 화면이 흐리고 어둡게 가라앉아 섬이 떠 보인다.
/// 창 뒤를 흐리게 하는 NSVisualEffectView(behindWindow)를 가장자리가 부드럽게 사라지는 마스크로 오려 쓴다.
/// 마스크는 9조각 늘림 이미지라 섬 크기가 애니메이션으로 바뀌어도 가장자리 모양이 유지된다.
struct BackdropHalo: View {
    /// 섬 바깥으로 번지는 폭.
    static let feather: CGFloat = 22
    /// 화면 위로 밀어 올려 감추는 높이. 마스크의 위아래 가장자리 조각(각각 cap)이 겹치지 않을 만큼.
    static let overscan: CGFloat = 2 * BlurView.cap
    /// 블러 위에 덮는 검은 막의 진하기. 블러만으로는 밝은 배경화면이 그대로 비쳐 어두워지지 않는다.
    private static let dim = 0.45

    var body: some View {
        let edge = BlurView.mask.capInsets
        BlurView()
            .overlay {
                Color.black.opacity(Self.dim)
                    .mask {
                        Image(nsImage: BlurView.mask)
                            .resizable(capInsets: EdgeInsets(top: edge.top, leading: edge.left,
                                                             bottom: edge.bottom, trailing: edge.right),
                                       resizingMode: .stretch)
                    }
            }
    }
}

private struct BlurView: NSViewRepresentable {
    private static let feather = BackdropHalo.feather

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = PassthroughEffectView()
        view.material = .hudWindow
        // 재질은 시스템 모양을 따르므로 라이트 모드에서는 하얗게 칠해진다. 섬처럼 늘 어둡게 가라앉도록 다크로 고정한다.
        view.appearance = NSAppearance(named: .darkAqua)
        view.blendingMode = .behindWindow
        view.state = .active
        view.maskImage = Self.mask
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}

    /// 둥근 사각형을 흐려 만든 부드러운 가장자리 마스크.
    static let radius: CGFloat = 24
    /// 늘리지 않고 그대로 두는 가장자리 조각의 크기.
    static let cap = radius + 2 * feather

    static let mask: NSImage = {
        let f = feather, r = radius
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
            let blurred = ci.clampedToExtent().applyingGaussianBlur(sigma: f / 3 * scale)   // 3σ = f: 가장자리에서 0까지 사라져 선이 남지 않게.cropped(to: ci.extent)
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
