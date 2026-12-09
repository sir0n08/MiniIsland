import SwiftUI

/// 섬 안의 검색창. 노치 줄 아래에 놓는다.
/// 실기기처럼 선택된 결과 이름의 나머지와 "— 열기"를 입력한 글자 바로 뒤에 선택 영역처럼 잇고,
/// 오른쪽에 그 아이콘을 둔다.
struct SearchFieldView: View {
    let model: IslandModel
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var search = model.search

        VStack(spacing: 0) {
            Color.clear.frame(height: model.notchSize.height)
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))

                // 같은 글꼴의 보이지 않는 검색어 뒤에 추천을 그려 입력 글자와 틈 없이 붙인다.
                ZStack(alignment: .leading) {
                    if let top = search.selected, !search.query.isEmpty {
                        // 검색어가 길어 입력 칸이 옆으로 밀리면 숨은 글자와 실제 글자 위치가 어긋나 겹친다.
                        // 검색어와 추천이 칸 안에 다 들어갈 때만 그린다.
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 0) {
                                Text(search.query).hidden()
                                Text(search.completion + " — " + Self.action(for: top))
                                    .foregroundStyle(.white.opacity(0.55))
                                    .padding(.horizontal, 3)
                                    .padding(.vertical, 1)
                                    .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                            .fixedSize()
                            Color.clear.frame(width: 0, height: 0)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .lineLimit(1)
                        .allowsHitTesting(false)
                    }
                    TextField("Spotlight 검색", text: $search.query)
                        .textFieldStyle(.plain)
                        .focused($focused)
                        .hoverCursor(.iBeam)
                }
                .font(.system(size: 18))

                Spacer(minLength: 8)

                if let top = search.selected {
                    ResultIcon(result: top, size: 28)
                        .id(top.id)
                        .transition(.blurReplace)
                }
            }
            .padding(.horizontal, 18)
            .frame(height: IslandModel.searchFieldHeight)
        }
        .onAppear { DispatchQueue.main.async { focused = true } }
    }

    private static func action(for result: SearchResult) -> String {
        switch result.kind {
        case .app: "열기"
        case .suggestion: "웹에서 검색"
        case .assistant: result.subtitle
        case .file: result.name
        }
    }
}

/// 섬 아래 유리 판에 뜨는 결과 목록.
struct SearchResultsView: View {
    let model: IslandModel
    /// 선택 줄 배경 하나를 줄 사이로 미끄러지게 옮긴다(실기기처럼).
    @Namespace private var selectionSpace

    var body: some View {
        let search = model.search
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)

        VStack(spacing: 0) {
            ForEach(Array(search.results.enumerated()), id: \.element.id) { index, result in
                ResultRow(result: result, selected: index == search.selection, showsTabHint: !search.query.isEmpty && result.kind != .assistant,
                          selectionSpace: selectionSpace)
                    .onTapGesture {
                        search.selection = index
                        search.openSelected()
                        model.setSearching(false)
                    }
                    .onHover { if $0 { search.selection = index } }
                    .hoverCursor(.pointingHand)
            }
        }
        .animation(.snappy(duration: 0.2), value: search.selection)
        .padding(IslandModel.resultsPadding)
        .frame(width: IslandModel.searchWidth)
        // 실기기처럼 위쪽은 검색창(검은 섬)에 가까운 어두운 색으로 시작해 아래로 갈수록 유리가 밝게 드러난다.
        .background(
            LinearGradient(stops: [.init(color: .black.opacity(0.45), location: 0),
                                   .init(color: .black.opacity(0.12), location: 0.4),
                                   .init(color: .clear, location: 0.8)],
                           startPoint: .top, endPoint: .bottom),
            in: shape)
        // 가장자리 빛과 그림자는 Liquid Glass가 스스로 그린다. 따로 테두리나 그림자를 더하지 않는다.
        .modifier(GlassBackground(shape: shape))
    }

    /// 실기기 사진처럼 크게 둥근 판. 안쪽 선택 줄은 여기서 여백을 뺀 반지름(동심원).
    static let radius: CGFloat = 24
}

private struct ResultRow: View {
    let result: SearchResult
    let selected: Bool
    let showsTabHint: Bool
    let selectionSpace: Namespace.ID

    var body: some View {
        HStack(spacing: 12) {
            ResultIcon(result: result, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                // 고정 흰색 대신 계층 색을 써야 유리 위에서 배경에 맞춰 선명도(vibrancy)가 조절된다.
                Text(result.name)
                    .font(.system(size: 15))
                    .foregroundStyle(.primary)
                subtitle
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            // 실기기처럼 선택된 줄 오른쪽에 Tab 자동완성 안내.
            if selected && showsTabHint {
                HStack(spacing: 5) {
                    Text("\(result.name) 채우기").lineLimit(1)
                    Text("tab")
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(maxWidth: 170, alignment: .trailing)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: IslandModel.resultRowHeight)
        .background {
            // 바깥 판 반지름 - 여백 = 안쪽 반지름(동심원). 실기기처럼 밝은 유리 알약에 가는 테두리.
            if selected {
                let row = RoundedRectangle(cornerRadius: SearchResultsView.radius - IslandModel.resultsPadding, style: .continuous)
                row.fill(.white.opacity(0.1))
                    .matchedGeometryEffect(id: "selection", in: selectionSpace)
            }
        }
        .contentShape(Rectangle())
    }

    /// "오늘 오전 9:34 · 📁 폴더"
    private var subtitle: Text {
        guard let folder = result.folder else { return Text(result.subtitle) }
        let lead = result.subtitle.isEmpty ? Text("") : Text(result.subtitle + " · ")
        return lead + Text(Image(systemName: "folder")) + Text(" " + folder)
    }
}

/// 파일·앱은 Finder 아이콘, 추천 검색어는 돋보기, AI 항목은 그 앱 아이콘(없으면 기호).
private struct ResultIcon: View {
    let result: SearchResult
    let size: CGFloat

    var body: some View {
        if let icon = result.icon {
            Image(nsImage: icon)
                .resizable()
                .frame(width: size, height: size)
        } else {
            Image(systemName: result.symbol)
                .font(.system(size: size * 0.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: size, height: size)
        }
    }
}

/// macOS 26 이상은 Liquid Glass, 그 아래는 반투명 재질.
/// 공식 SwiftUI Liquid Glass(`glassEffect`)를 색을 덧칠하지 않고 그대로 쓴다.
/// (clear 유리는 뒤의 글자가 굴절돼 그대로 비쳐 결과가 읽기 어렵다.)
private struct GlassBackground<S: Shape>: ViewModifier {
    let shape: S

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(.ultraThinMaterial, in: shape)
        }
    }
}
