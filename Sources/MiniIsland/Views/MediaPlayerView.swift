import SwiftUI

/// 2026 MacBook Pro의 음악 Live Activity 배치를 따른다.
/// 1줄: 앨범 아트 · 제목/아티스트 · 작은 파형
/// 2줄: 경과 시간 · 재생 막대 · 남은 시간
/// 3줄: 이전 · 재생/일시정지 · 다음 (가운데 정렬, 넓은 간격)
struct MediaPlayerView: View {
    let media: NowPlaying

    var body: some View {
        if let track = media.track {
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 10) {
                    ArtworkView(image: media.artwork, size: 38, radius: 8, direction: media.artworkDirection)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title)
                            .font(.system(size: 13, weight: .semibold))
                        Text(track.artist)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    .lineLimit(1)
                    .padding(.top, 4)
                    .id(track.id)
                    .transition(.blurReplace)

                    Spacer(minLength: 6)

                    Visualizer(isPlaying: media.isPlaying, tint: media.tint.opacity(0.8))
                        .padding(.top, 6)
                }
                .frame(height: 38)

                ProgressRow(media: media, duration: track.duration)
                    .frame(height: 12)
                    .padding(.top, 8)

                HStack {
                    Spacer()
                    IconButton(symbol: "backward.fill", size: 15) { media.previous() }
                    Spacer()
                    IconButton(symbol: media.isPlaying ? "pause.fill" : "play.fill", size: 20) { media.playPause() }
                    Spacer()
                    IconButton(symbol: "forward.fill", size: 15) { media.next() }
                    Spacer()
                }
                .frame(height: 28)
                .padding(.top, 6)
            }
        }
    }
}

/// 재생 위치. 마우스를 올리면 막대가 조금 두꺼워지고, 클릭한 곳으로 이동한다.
private struct ProgressRow: View {
    let media: NowPlaying
    let duration: Double
    @State private var hovering = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let elapsed = media.elapsed(at: context.date)
            let ratio = duration > 0 ? elapsed / duration : 0

            HStack(spacing: 8) {
                Text(formatTime(elapsed))
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule(style: .continuous).fill(.white.opacity(0.16))
                        Capsule(style: .continuous).fill(.white.opacity(0.6)).frame(width: g.size.width * ratio)
                            // 0.5초마다 갱신되므로 그 사이를 같은 시간 동안 일정하게 이어 막대가 끊김 없이 움직이게 한다.
                            .animation(.linear(duration: 0.5), value: ratio)
                    }
                    .frame(height: hovering ? 5 : 3)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .hoverCursor(.pointingHand)
                    .onTapGesture(coordinateSpace: .local) { location in
                        media.seek(to: duration * max(0, min(1, location.x / g.size.width)))
                    }
                }
                Text("−" + formatTime(duration - elapsed))
            }
            .font(.system(size: 10, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.55))
        }
        .onHover { h in withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { hovering = h } }
    }
}

func formatTime(_ t: TimeInterval) -> String {
    let s = max(0, Int(t.rounded(.down)))
    return String(format: "%d:%02d", s / 60, s % 60)
}
