import SwiftUI

/// 마우스를 올리면 펼쳐지는 화면.
/// 전화 · 음악 · 타이머 · Claude 한도 · 파일 선반 중 내용이 있고 설정에서 켠 것만 차례로 쌓는다. 아무것도 없으면 살짝만 내려온다.
struct ExpandedView: View {
    let model: IslandModel

    var body: some View {
        VStack(spacing: 0) {
            // 노치 줄은 비워 둔다(날짜·배터리는 메뉴 막대에 이미 있다).
            Color.clear.frame(height: model.notchSize.height)

            if model.shows(.call), let call = model.phone.call {
                CallRow(call: call, phone: model.phone)
                    .padding(.horizontal, IslandModel.expandedPadding)
                    .frame(height: IslandModel.callRowHeight)
                    .transition(.blurReplace)
            }

            if model.shows(.media) {
                MediaPlayerView(media: model.media)
                    .padding(.horizontal, IslandModel.expandedPadding)
                    .padding(.top, 2)
                    .frame(height: IslandModel.mediaHeight, alignment: .top)
                    .transition(.blurReplace)
            }
            if model.shows(.timer) {
                TimerRow(timer: model.timer)
                    .padding(.horizontal, IslandModel.expandedPadding)
                    .frame(height: IslandModel.timerRowHeight)
                    .transition(.blurReplace)
            }
            if model.shows(.usage) {
                UsageRow(usage: model.usage)
                    .padding(.horizontal, IslandModel.expandedPadding)
                    .frame(height: IslandModel.usageRowHeight)
                    .transition(.blurReplace)
            }
            if model.shows(.shelf) {
                ShelfRow(shelf: model.shelf, targeted: model.isDropTargeted)
                    .padding(.horizontal, IslandModel.expandedPadding)
                    .padding(.bottom, IslandModel.expandedPadding)
                    .frame(height: IslandModel.shelfRowHeight)
                    .transition(.blurReplace)
            }
        }
    }
}

/// 걸려 온 전화. 울리는 동안은 무음·거절, 통화 중이면 통화 시간과 끊기.
private struct CallRow: View {
    let call: PhoneBridge.Call
    let phone: PhoneBridge

    var body: some View {
        HStack(spacing: 10) {
            CallIcon(ringing: call.state == .ringing, outgoing: call.outgoing)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 30, height: 30)
                .background(.green.opacity(0.18), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(call.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Group {
                    if call.state == .ringing {
                        Text(call.name != nil && !call.number.isEmpty ? call.number : "전화 수신 중")
                    } else if call.outgoing {
                        Text(call.name != nil && !call.number.isEmpty ? "발신 · \(call.number)" : "발신")
                    } else {
                        Text(call.since, style: .timer).monospacedDigit()
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer(minLength: 6)
            if call.state == .ringing {
                RowButton(symbol: "bell.slash.fill") { phone.send(.mute) }
            }
            RowButton(symbol: "phone.down.fill", tint: .red) { phone.send(.reject) }
        }
    }
}

/// 타이머 이름 · 남은 시간 · 일시정지 · 중지.
private struct TimerRow: View {
    let timer: FocusTimer

    // iPhone 타이머 Live Activity처럼: 왼쪽에 둥근 버튼 둘, 오른쪽에 이름과 큰 남은 시간.
    var body: some View {
        let tint = TimerStyle.tint(timer)
        HStack(spacing: 10) {
            CircleButton(symbol: timer.isPaused ? "play.fill" : "pause.fill", tint: tint) { timer.togglePause() }
            CircleButton(symbol: "xmark", tint: nil) { timer.stop() }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: -2) {
                Text(timer.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                TimerText(timer: timer)
                    .font(.system(size: 30, weight: .regular, design: .rounded))
                    .foregroundStyle(timer.isPaused ? AnyShapeStyle(.secondary) : AnyShapeStyle(tint))
            }
        }
    }
}

/// 타이머 버튼. tint가 있으면 그 색의 옅은 원 위에 같은 색 기호, 없으면 회색 원 위에 흰 기호.
private struct CircleButton: View {
    let symbol: String
    let tint: Color?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint ?? .white)
                .frame(width: 38, height: 38)
                .background(tint.map { $0.opacity(0.28) } ?? .white.opacity(0.18), in: Circle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .hoverCursor(.pointingHand)
    }
}

/// Claude 요금제 사용 한도. 5시간·주간 막대와 초기화까지 남은 시간.
private struct UsageRow: View {
    let usage: ClaudeUsage

    var body: some View {
        // 오른쪽에 버튼이 없는 줄이라, 왼쪽에 둥근 아이콘을 두면 한쪽으로 쏠려 보인다.
        // 막대 두 개를 양쪽 끝까지 고르게 펴고, 로고는 첫 글자 앞에 작게 둔다.
        HStack(spacing: 16) {
            if let w = usage.fiveHour { gauge("5시간", w, logo: true) }
            if let w = usage.sevenDay { gauge("주간", w, logo: usage.fiveHour == nil) }
        }
    }

    private func gauge(_ name: String, _ window: ClaudeUsage.Window, logo: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                if logo { ClaudeIcon(size: 11) }
                Text(name).foregroundStyle(.secondary)
                Text("\(Int(window.percent.rounded()))%").fontWeight(.semibold).monospacedDigit()
                Spacer(minLength: 0)
                Text(Self.untilReset(window.resetsAt))
                    .foregroundStyle(.tertiary)
            }
            .font(.system(size: 10))
            .lineLimit(1)
            GeometryReader { geo in
                Capsule().fill(.white.opacity(0.14))
                    .overlay(alignment: .leading) {
                        Capsule().fill(Self.tint(window.percent))
                            .frame(width: geo.size.width * min(1, window.percent / 100))
                    }
            }
            .frame(height: 4)
        }
        .frame(maxWidth: .infinity)
    }

    /// 초기화까지 남은 시간. 앱이 한국어 지역화를 갖지 않아 직접 쓴다.
    private static func untilReset(_ date: Date) -> String {
        let minutes = max(1, Int(date.timeIntervalSinceNow / 60))
        if minutes < 60 { return "\(minutes)분 뒤" }
        if minutes < 48 * 60 { return "\(minutes / 60)시간 뒤" }
        return "\(minutes / (24 * 60))일 뒤"
    }

    private static func tint(_ percent: Double) -> Color {
        percent >= 95 ? .red : percent >= 80 ? .orange : .white
    }
}

private struct RowButton: View {
    let symbol: String
    var tint: Color? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .frame(width: 26, height: 26)
                .background(tint ?? .white.opacity(0.14), in: Circle())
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

    // Finder처럼: 파일은 아이콘과 이름만 늘어놓고, 끌어 올리면 강조색 테두리로 받을 자리를 보인다.
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        ZStack {
            shape.fill(targeted ? Color.accentColor.opacity(0.18) : .white.opacity(shelf.isEmpty ? 0.06 : 0))
            shape.strokeBorder(Color.accentColor.opacity(targeted ? 0.9 : 0), lineWidth: 2)

            if shelf.isEmpty {
                VStack(spacing: 4) {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 18, weight: .medium))
                    Text("파일을 놓아 잠시 보관")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(targeted ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        ForEach(shelf.files, id: \.self) { url in
                            ShelfItem(url: url, shelf: shelf)
                        }
                    }
                    .padding(.horizontal, 4)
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
        VStack(spacing: 3) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 38, height: 38)
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
            Text(url.lastPathComponent)
                .font(.system(size: 10))
                .foregroundStyle(hovering ? .white : .secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 4)
                .background(hovering ? Color.accentColor.opacity(0.8) : .clear, in: Capsule())
        }
        .frame(width: 60)
        .padding(.vertical, 4)
        // 마우스를 올리면 왼쪽 위에 지우기 버튼(macOS Launchpad처럼).
        .overlay(alignment: .topLeading) {
            if hovering {
                Button { shelf.remove(url) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.black, .white.opacity(0.85))
                        .font(.system(size: 14))
                }
                .buttonStyle(.plain)
                .offset(x: 4, y: 0)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.15), value: hovering)
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .help(url.path)
        .hoverCursor(.openHand)
    }
}
