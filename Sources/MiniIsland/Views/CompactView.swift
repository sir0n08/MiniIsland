import SwiftUI

/// 노치 좌우로 정보를 나눠 보여준다. 가운데는 카메라(센서) 자리로 비워 둔다.
struct CompactView: View {
    let activity: Activity
    let model: IslandModel

    var body: some View {
        let side = model.sideWidth(for: activity)
        let h = model.notchSize.height

        HStack(spacing: 0) {
            HStack { leading; Spacer(minLength: 0) }
                .padding(.leading, 9)
                .frame(width: side, height: h)
            Spacer(minLength: 0)
            HStack { Spacer(minLength: 0); trailing }
                .padding(.trailing, 11)
                .frame(width: side, height: h)
        }
        .frame(width: model.notchSize.width + 2 * side, height: h)
        .font(.system(size: 12, weight: .semibold, design: .rounded))
    }

    @ViewBuilder private var leading: some View {
        switch activity {
        case .media:
            ArtworkView(image: model.media.artwork, size: 20, radius: 5, direction: model.media.artworkDirection)
        case .toast(.charging):
            Image(systemName: "bolt.fill").foregroundStyle(.green).bounceOnAppear()
        case .toast(.volume(let level, let muted, let symbol)):
            // 출력 장치 아이콘. 내장 스피커는 볼륨에 따라 음파 개수가 바뀐다.
            if let symbol {
                Image(systemName: symbol)
                    .foregroundStyle(muted ? .secondary : .primary)
                    .contentTransition(.symbolEffect(.replace))
            } else {
                Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.3.fill", variableValue: Double(level))
                    .contentTransition(.symbolEffect(.replace))
            }
        case .toast(.lowBattery(let p)):
            Image(systemName: p <= 10 ? "battery.0percent" : "battery.25percent")
                .symbolRenderingMode(.palette)
                .foregroundStyle(.red, .white.opacity(0.5))
                .bounceOnAppear()
        case .toast(.inputSource(let badge, _)):
            Text(badge)
                .font(.system(size: 11, weight: .light))
                .frame(width: 20, height: 18)
                .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .contentTransition(.numericText())
        case .toast(.unlocked):
            UnlockIcon()
        case .toast(.brightness(let level)):
            Image(systemName: level < 0.5 ? "sun.min.fill" : "sun.max.fill")
                .contentTransition(.symbolEffect(.replace))
        case .toast(.device(_, let symbol, let connected)):
            Image(systemName: symbol)
                .foregroundStyle(connected ? .white : .secondary)
                .bounceOnAppear()
        }
    }

    @ViewBuilder private var trailing: some View {
        switch activity {
        case .media:
            Visualizer(isPlaying: model.media.isPlaying, tint: model.media.tint)
        case .toast(.charging(let p)):
            Text("\(p)%").foregroundStyle(.green)
        case .toast(.volume(let level, let muted, _)):
            LevelBar(level: muted ? 0 : CGFloat(level))
        case .toast(.brightness(let level)):
            LevelBar(level: CGFloat(level))
        case .toast(.lowBattery(let p)):
            Text("\(p)%").foregroundStyle(.red)
        case .toast(.inputSource(_, let name)):
            Text(name)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .contentTransition(.opacity)
        case .toast(.unlocked):
            EmptyView()
        case .toast(.device(let name, _, let connected)):
            Text(connected ? name : "연결 해제")
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(connected ? .white : .secondary)
        }
    }
}

/// 실기기 Face ID처럼 잠긴 자물쇠가 잠깐 뒤 열린다.
private struct UnlockIcon: View {
    @State private var open = false

    var body: some View {
        Image(systemName: open ? "lock.open.fill" : "lock.fill")
            .contentTransition(.symbolEffect(.replace))
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { open = true }
                }
            }
    }
}

/// 볼륨·밝기 막대.
private struct LevelBar: View {
    var level: CGFloat

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule(style: .continuous).fill(.white.opacity(0.2))
            Capsule(style: .continuous).fill(.white).frame(width: 52 * max(0, min(1, level)))
        }
        .frame(width: 52, height: 4)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: level)
    }
}
