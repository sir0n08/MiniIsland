import SwiftUI

/// 마우스를 올리면 펼쳐지는 화면.
/// 음악이 있으면 플레이어만, 없으면 노치 좌우에 날짜와 배터리만 보여준다.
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
                    .transition(.blurReplace)
            }
        }
    }
}
