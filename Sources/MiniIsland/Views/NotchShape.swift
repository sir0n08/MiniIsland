import SwiftUI

/// 실제 노치 모양. 위쪽 양 끝이 바깥으로 오목하게 휘어 화면 위 베젤에 이어지고, 아래쪽은 둥글다.
/// 그리는 사각형은 몸통보다 좌우로 topRadius만큼 넓다. 몸통은 가운데 `width - 2 * topRadius`.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let t = min(topRadius, rect.width / 4, rect.height / 2)
        let left = rect.minX + t, right = rect.maxX - t
        let b = min(bottomRadius, (right - left) / 2, rect.height - t)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        // 오른쪽 위: 베젤에서 몸통으로 오목하게 내려온다.
        p.addQuadCurve(to: CGPoint(x: right, y: rect.minY + t), control: CGPoint(x: right, y: rect.minY))
        p.addLine(to: CGPoint(x: right, y: rect.maxY - b))
        p.addQuadCurve(to: CGPoint(x: right - b, y: rect.maxY), control: CGPoint(x: right, y: rect.maxY))
        p.addLine(to: CGPoint(x: left + b, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: left, y: rect.maxY - b), control: CGPoint(x: left, y: rect.maxY))
        p.addLine(to: CGPoint(x: left, y: rect.minY + t))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY), control: CGPoint(x: left, y: rect.minY))
        p.closeSubpath()
        return p
    }
}
