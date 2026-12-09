import SwiftUI

/// 마우스를 올리면 펼쳐지는 화면.
/// 음악 · 타이머 · 파일 선반을 있는 것만 차례로 쌓는다. 음악이 없으면 노치 좌우에 날짜와 배터리를 보여준다.
struct ExpandedView: View {
    let model: IslandModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if model.media.track == nil {
                    TimelineView(.everyMinute) { context in
                        Text(context.date, format: .dateTime.month().day().weekday())
                    }
                    Spacer(minLength: model.notchSize.width + 24)
                    if model.power.hasBattery {
                        Text("\(model.power.percent)%")
                            .foregroundStyle(model.power.isPluggedIn ? .green : .white)
                    }
                }
            }
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 22)
            .frame(height: model.notchSize.height)

            if model.media.track != nil {
                MediaPlayerView(media: model.media)
                    .padding(.horizontal, IslandModel.expandedPadding)
                    .padding(.top, 2)
                    .frame(height: IslandModel.mediaHeight, alignment: .top)
                    .transition(.blurReplace)
            }
            if model.timer.isActive {
                TimerRow(timer: model.timer)
                    .padding(.horizontal, IslandModel.expandedPadding)
                    .frame(height: IslandModel.timerRowHeight)
                    .transition(.blurReplace)
            }
            if model.showsShelf {
                ShelfRow(shelf: model.shelf, targeted: model.isDropTargeted)
                    .padding(.horizontal, IslandModel.expandedPadding)
                    .padding(.bottom, IslandModel.expandedPadding)
                    .frame(height: IslandModel.shelfRowHeight)
                    .transition(.blurReplace)
            }
        }
    }
}

/// 타이머 이름 · 남은 시간 · 일시정지 · 중지.
private struct TimerRow: View {
    let timer: FocusTimer

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: timer.symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(TimerStyle.tint(timer))
                .frame(width: 30, height: 30)
                .background(.white.opacity(0.1), in: Circle())
            Text(timer.title)
                .font(.system(size: 13, weight: .semibold))
            Spacer(minLength: 6)
            TimerText(timer: timer)
                .font(.system(size: 20, weight: .semibold, design: .rounded))
            RowButton(symbol: timer.isPaused ? "play.fill" : "pause.fill") { timer.togglePause() }
            RowButton(symbol: "xmark") { timer.stop() }
        }
    }
}

private struct RowButton: View {
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .frame(width: 26, height: 26)
                .background(.white.opacity(0.14), in: Circle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .hoverCursor(.pointingHand)
    }
}

/// 노치로 끌어다 놓은 파일들. 끌어내면 다른 곳에 놓을 수 있고, 두 번 누르면 연다.
private struct ShelfRow: View {
    let shelf: FileShelf
    let targeted: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        ZStack {
            shape.fill(.white.opacity(targeted ? 0.14 : 0.07))
            shape.strokeBorder(.white.opacity(targeted ? 0.5 : 0), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))

            if shelf.isEmpty {
                Label("여기에 놓아 보관", systemImage: "tray.and.arrow.down")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(shelf.files, id: \.self) { url in
                            ShelfItem(url: url, shelf: shelf)
                        }
                    }
                    .padding(.horizontal, 6)
                }
            }
        }
        .animation(.smooth(duration: 0.2), value: targeted)
        .animation(.smooth(duration: 0.25), value: shelf.files)
    }
}

private struct ShelfItem: View {
    let url: URL
    let shelf: FileShelf
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 2) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 32, height: 32)
            Text(url.lastPathComponent)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(width: 52)
        .padding(.vertical, 3)
        .background(.white.opacity(hovering ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        // 마우스를 올리면 오른쪽 위에 빼기 버튼.
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button { shelf.remove(url) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .gray)
                        .font(.system(size: 13))
                }
                .buttonStyle(.plain)
                .offset(x: 2, y: -2)
            }
        }
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .help(url.path)
        .hoverCursor(.openHand)
    }
}
