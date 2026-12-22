#if DEBUG
import AppKit
import SwiftUI

/// `MiniIsland --thumbnail <파일.png>`: README 맨 위에 쓰는 그림을 실제 섬 화면으로 그려 저장하고 끝낸다.
/// 곡·한도는 모두 예시 값이다. 섬 디자인이 바뀌면 다시 실행해 Support/Thumbnail.png를 갱신한다.
enum Thumbnail {
    /// 섬을 원래 크기로 두고 4배로 그린다(2560×1280px).
    private static let size = CGSize(width: 640, height: 320)

    @MainActor static func run(to file: URL) -> Never {
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main!
        let model = IslandModel()
        model.updateGeometry(for: screen)
        model.shelf.preview([])
        model.media.preview(Track(id: "1", title: "Blue Hour", artist: "MiniIsland", album: "", duration: 214),
                            artwork: artwork, elapsed: 86)
        model.usage.preview(.init(
            fiveHour: .init(percent: 42, resetsAt: .now.addingTimeInterval(2 * 3600 + 900)),
            sevenDay: .init(percent: 61, resetsAt: .now.addingTimeInterval(3 * 86400 + 900))))
        model.setExpanded(true)

        // 기다리지 않고 바로 그린다. 틈을 두면 실제로 재생 중인 곡이 예시를 덮어쓴다.
        let renderer = ImageRenderer(content: ThumbnailView(model: model).frame(width: size.width, height: size.height))
        renderer.scale = 4
        guard let image = renderer.cgImage else {
            print("그리지 못했습니다.")
            exit(1)
        }
        let rep = NSBitmapImageRep(cgImage: image)
        do {
            try rep.representation(using: .png, properties: [:])!.write(to: file)
        } catch {
            print("저장 실패: \(error.localizedDescription)")
            exit(1)
        }
        exit(0)
    }

    /// 예시 앨범 아트: 물 위로 지는 해.
    private static let artwork = NSImage(size: NSSize(width: 300, height: 300), flipped: false) { r in
        NSGradient(colors: [NSColor(red: 0.98, green: 0.62, blue: 0.42, alpha: 1), NSColor(red: 0.20, green: 0.24, blue: 0.62, alpha: 1)])!
            .draw(in: r, angle: 90)
        NSColor(red: 1, green: 0.90, blue: 0.74, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 85, y: 75, width: 130, height: 130)).fill()
        NSColor(red: 0.10, green: 0.13, blue: 0.38, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: 300, height: 120).fill()
        NSColor(red: 1, green: 0.78, blue: 0.58, alpha: 0.85).setFill()
        for (i, w) in [116.0, 84, 52, 24].enumerated() {
            NSBezierPath(roundedRect: NSRect(x: 150 - w / 2, y: 98 - Double(i) * 24, width: w, height: 8), xRadius: 4, yRadius: 4).fill()
        }
        return true
    }
}

private struct ThumbnailView: View {
    let model: IslandModel

    var body: some View {
        ZStack(alignment: .top) {
            // 앱 아이콘과 같은 색.
            LinearGradient(colors: [Color(red: 0.85, green: 0.855, blue: 0.886), Color(red: 0.60, green: 0.66, blue: 0.95),
                                    Color(red: 0.29, green: 0.40, blue: 1)],
                           startPoint: .top, endPoint: .bottom)
            // 화면 위 베젤. 섬은 여기서 매달린다.
            Rectangle().fill(.black).frame(height: 7)
            ZStack(alignment: .top) {
                NotchShape(topRadius: IslandModel.topFlareRadius, bottomRadius: model.bottomRadius)
                    .fill(.black)
                    .frame(width: model.islandSize.width + 2 * IslandModel.topFlareRadius, height: model.islandSize.height)
                    .shadow(color: Color(red: 0.08, green: 0.12, blue: 0.45).opacity(0.35), radius: 14, y: 8)
                ExpandedView(model: model)
                    .frame(width: model.islandSize.width, height: model.islandSize.height, alignment: .top)
                    .foregroundStyle(.white)
                    // 파형은 AppKit 뷰라 ImageRenderer가 그리지 못한다(금지 표시가 나온다). 같은 자리에 멈춘 파형을 덮는다.
                    .overlay(alignment: .topTrailing) {
                        HStack(spacing: 1.5) {
                            ForEach([5.0, 9, 12, 7, 4], id: \.self) { Capsule().frame(width: 1.8, height: $0) }
                        }
                        .foregroundStyle(.white)
                        .frame(width: 17, height: 14)
                        .background(.black)
                        .padding(.top, 38)
                        .padding(.trailing, 10.5)
                    }
            }
            .padding(.top, 6.5)
            VStack(spacing: 5) {
                Text("MiniIsland")
                    .font(.system(size: 42, weight: .bold))
                    .tracking(-1)
                Text("음악, 전화, 타이머, Claude 한도까지 노치에서")
                    .font(.system(size: 14, weight: .medium))
            }
            .foregroundStyle(.white)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, 24)
        }
        .environment(\.colorScheme, .dark)
    }
}
#endif
