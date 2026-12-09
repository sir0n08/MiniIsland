import AppKit
import SwiftUI

/// 재생 중일 때 출렁이는 가는 막대. 실제 오디오 레벨은 공개 API로 얻을 수 없어 의사 파형을 그린다.
/// 매 프레임 SwiftUI로 다시 그리면 창 전체를 다시 합성해 CPU를 꽤 쓴다. 그래서 막대 높이 변화를
/// 미리 계산한 Core Animation 키프레임으로 넘겨, 재생 중 움직임은 macOS 렌더 서버가 맡게 한다.
struct Visualizer: NSViewRepresentable {
    var isPlaying: Bool
    var tint: Color
    var height: CGFloat = 10

    private static let bars = 5
    private static let barWidth: CGFloat = 1.5
    private static let spacing: CGFloat = 1.5
    /// 키프레임 한 바퀴 길이와 초당 키프레임 수. 길게 잡아 반복이 눈에 띄지 않게 한다.
    private static let period: Double = 12
    private static let fps: Double = 30

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        for _ in 0..<Self.bars {
            let bar = CALayer()
            bar.cornerRadius = Self.barWidth / 2
            bar.cornerCurve = .continuous
            view.layer?.addSublayer(bar)
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard let bars = view.layer?.sublayers else { return }
        let color = NSColor(tint).cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, bar) in bars.enumerated() {
            bar.backgroundColor = color
            let x = CGFloat(i) * (Self.barWidth + Self.spacing) + Self.barWidth / 2
            bar.position = CGPoint(x: x, y: height / 2)
            bar.bounds = CGRect(x: 0, y: 0, width: Self.barWidth, height: max(1.5, height * 0.2))
            let running = bar.animation(forKey: "level") != nil
            if isPlaying, !running {
                bar.add(Self.animation(bar: i, height: height), forKey: "level")
            } else if !isPlaying, running {
                bar.removeAnimation(forKey: "level")
            }
        }
        CATransaction.commit()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? {
        let n = CGFloat(Self.bars)
        return CGSize(width: n * Self.barWidth + (n - 1) * Self.spacing, height: height)
    }

    /// 이전과 같은 식으로 막대 높이를 한 바퀴 계산해 둔다.
    /// 식 자체는 주기가 맞지 않아, 끝 1초 동안 처음 값으로 서서히 섞어 반복 이음매에서 튀지 않게 한다.
    private static func animation(bar i: Int, height: CGFloat) -> CAKeyframeAnimation {
        let d = Double(i)
        let count = Int(period * fps)
        let blend = 1.0
        func level(_ t: Double) -> Double {
            0.3 + 0.7 * abs(sin(t * (2.6 + d * 1.1) + d * 1.7)) * (0.6 + 0.4 * abs(sin(t * 1.1 + d)))
        }
        let values: [NSValue] = (0...count).map { k in
            let t = Double(k) / fps
            var v = level(t)
            if t > period - blend {
                let w = (t - (period - blend)) / blend
                let eased = w * w * (3 - 2 * w)
                v = v * (1 - eased) + level(t - period) * eased
            }
            return NSValue(rect: CGRect(x: 0, y: 0, width: barWidth, height: max(1.5, height * v)))
        }
        let anim = CAKeyframeAnimation(keyPath: "bounds")
        anim.values = values
        anim.duration = period
        anim.repeatCount = .infinity
        anim.calculationMode = .linear
        anim.isRemovedOnCompletion = false
        // 뷰가 새로 만들어져도(펼침·접힘) 처음부터 다시 시작하지 않고 같은 시간 흐름을 이어 간다.
        anim.timeOffset = CACurrentMediaTime().truncatingRemainder(dividingBy: period)
        return anim
    }
}

/// 앨범 아트. 없으면 음표 자리표시자를 보여준다.
/// 곡이 바뀌어 새 아트가 오면, 이전 아트는 반대쪽으로 조금 밀리며 강하게 흐려져 사라지고,
/// 새 아트는 흐린 채 옆에서 조금 밀려 들어오며 선명해진다. 끝까지 밀어내지 않아야 흐려지는 게 보인다.
/// direction: 1이면 다음 곡(오른쪽에서 들어옴), -1이면 이전 곡(왼쪽에서 들어옴).
struct ArtworkView: View {
    var image: NSImage?
    var size: CGFloat
    var radius: CGFloat
    var direction: CGFloat = 1

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let key = image.map(ObjectIdentifier.init)
        ZStack {
            Group {
                if let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    shape.fill(.white.opacity(0.1))
                        .overlay(Image(systemName: "music.note").font(.system(size: size * 0.4)).foregroundStyle(.secondary))
                }
            }
            .frame(width: size, height: size)
            .id(key)
            .transition(.asymmetric(
                insertion: .modifier(active: SlideBlur(x: direction * size * 0.35, blur: size * 0.45, opacity: 0),
                                     identity: SlideBlur(x: 0, blur: 0, opacity: 1)),
                removal: .modifier(active: SlideBlur(x: -direction * size * 0.35, blur: size * 0.45, opacity: 0),
                                   identity: SlideBlur(x: 0, blur: 0, opacity: 1))))
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .animation(.spring(response: 0.5, dampingFraction: 0.9), value: key)
    }
}

/// 가로로 밀리면서 흐려지는 전환 한 프레임.
private struct SlideBlur: ViewModifier {
    var x: CGFloat
    var blur: CGFloat
    var opacity: Double

    func body(content: Content) -> some View {
        content.offset(x: x).blur(radius: blur).opacity(opacity)
    }
}

/// 누르면 살짝 줄어들고 놓으면 튕겨 돌아오는 버튼.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// 원형 아이콘 버튼. 마우스를 올리면 뒤에 옅은 원이 생긴다.
struct IconButton: View {
    var symbol: String
    var size: CGFloat
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 36, height: 28)
                .background(Circle().fill(.white.opacity(hovering ? 0.12 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
        .hoverCursor(.pointingHand)
    }
}

/// 나타날 때 SF Symbol을 한 번 튕긴다.
struct BounceOnAppear: ViewModifier {
    @State private var trigger = false

    func body(content: Content) -> some View {
        content
            .symbolEffect(.bounce, value: trigger)
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { trigger.toggle() }
            }
    }
}

extension View {
    func bounceOnAppear() -> some View { modifier(BounceOnAppear()) }
}

/// 마우스를 올린 동안 커서를 바꾼다. MiniIsland는 활성 앱이 되지 않는 패널이라
/// 시스템의 커서 영역(cursor rect)이 동작하지 않아서, 올림/내림 때 직접 바꾸고 되돌린다.
private struct HoverCursor: ViewModifier {
    let cursor: NSCursor
    @State private var pushed = false

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                if inside, !pushed { cursor.push(); pushed = true }
                else if !inside, pushed { NSCursor.pop(); pushed = false }
            }
            // 마우스를 올린 채 뷰가 사라져도(검색 닫힘 등) 커서를 되돌린다.
            .onDisappear { if pushed { NSCursor.pop(); pushed = false } }
    }
}

extension View {
    func hoverCursor(_ cursor: NSCursor) -> some View { modifier(HoverCursor(cursor: cursor)) }
}
