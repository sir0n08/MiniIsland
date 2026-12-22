import SwiftUI

struct IslandView: View {
    let model: IslandModel
    /// 손쉬운 사용 → 동작 줄이기. 켜져 있으면 튕김과 크기 변화 없이 짧게 흐려지기만 한다.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 섬을 누르고 있는 동안 살짝 줄어든다.
    @State private var pressed = false

    // 펼칠 때는 살짝 튕기는 탄성(생물 같은 움직임), 접을 때는 빠르고 차분하게.
    private var expandSpring: Animation { reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.44, dampingFraction: 0.74) }
    private var collapseSpring: Animation { reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.34, dampingFraction: 0.9) }
    private var activitySpring: Animation { reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.78) }
    /// 글자를 칠 때마다 결과 개수가 바뀐다. 매번 튕기면 산만하므로 튕김 없이 빠르게 맞춘다.
    private var resultsAnimation: Animation { reduceMotion ? .easeInOut(duration: 0.15) : .smooth(duration: 0.22) }

    /// 펼친 화면·검색창이 나타날 때. 실기기처럼 섬 모양이 먼저 커지고 내용은 살짝 늦게(0.03초) 드러난다.
    /// 내용은 섬보다 빠른 스프링으로 나타나야 답답하지 않다(마우스를 올린 뒤 이미 0.12초 기다리므로).
    /// 사라질 때는 반대로 내용이 먼저 빠르게 흐려지고 섬이 줄어든다. 동작 줄이기면 흐려지기만.
    private var revealTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: AnyTransition(.blurReplace).combined(with: .scale(scale: 0.9, anchor: .top))
                .animation(.spring(response: 0.3, dampingFraction: 0.86).delay(0.03)),
            removal: AnyTransition(.blurReplace).animation(.easeOut(duration: 0.12)))
    }

    /// 노치 좌우 알림. 섬이 넓어진 뒤 조금 늦게 나타나고, 사라질 때는 먼저 빠르게 흐려진다.
    private var compactTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: AnyTransition(.blurReplace).animation(activitySpring.delay(0.06)),
            removal: AnyTransition(.blurReplace).animation(.easeOut(duration: 0.1)))
    }

    var body: some View {
        let size = model.islandSize
        // 내용을 자르는 몸통 모양. 노치 Mac에서는 위쪽을 화면 끝에 붙인다.
        let shape = UnevenRoundedRectangle(
            bottomLeadingRadius: model.bottomRadius,
            bottomTrailingRadius: model.bottomRadius,
            style: .continuous
        )

        let island = ZStack(alignment: .top) {
            // 위쪽 좌우가 베젤로 오목하게 이어지는 노치 모양. 몸통 밖으로 topRadius만큼 삐져나온다.
            NotchShape(topRadius: IslandModel.topFlareRadius, bottomRadius: model.bottomRadius)
                .fill(.black)
                .frame(width: size.width + 2 * IslandModel.topFlareRadius, height: size.height)
                // 평소에는 노치와 하나로 보여야 하므로 그림자를 없앤다. 펼쳐도 실기기처럼 은은하게.
                .shadow(color: .black.opacity(shadowOpacity), radius: model.activity == nil || model.isExpanded || model.isSearching ? 14 : 6,
                        y: model.isExpanded || model.isSearching ? 5 : 2)

            content
                .frame(width: size.width, height: size.height, alignment: .top)
                .clipShape(shape)
        }
        .frame(width: size.width, height: size.height)
        // 섬 주변 뒤 화면을 흐리고 어둡게 가라앉혀 섬이 떠 보이게 한다(Alcove처럼). 펼침·검색 때만.
        .background(alignment: .top) {
            // 위쪽은 화면 위로 넉넉히 밀어 올려 잘라 낸다. 남겨 두면 섬 옆 메뉴 막대 위에 둥근 얼룩이 생기고,
            // 높이가 모자라면 가장자리 마스크가 찌그러져 아래쪽이 흐려지지 않고 뚝 끊긴다.
            BackdropHalo()
                .frame(width: size.width + 2 * BackdropHalo.feather,
                       height: size.height + BackdropHalo.feather + BackdropHalo.overscan)
                .offset(y: -BackdropHalo.overscan)
                .opacity(haloOpacity)
                .allowsHitTesting(false)
        }
        // 파일을 끌어 섬에 놓으면 선반에 보관한다. 올려놓는 순간 펼쳐져 선반 자리가 보인다.
        .onDrop(of: [.fileURL], isTargeted: Binding(get: { model.isDropTargeted },
                                                    set: { model.setDropTargeted($0) })) { providers in
            model.settings.isShown(.shelf) && model.shelf.accept(providers)
        }
        // 누르면 위쪽(화면 끝)을 기준으로 살짝 줄었다가 놓으면 튕겨 돌아온다. 버튼 클릭은 막지 않는다.
        .scaleEffect(pressed && !reduceMotion ? 0.965 : 1, anchor: .top)
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: pressed)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in if !pressed { pressed = true } }
                .onEnded { _ in pressed = false }
        )

        VStack(spacing: IslandModel.resultsGap) {
            island
            if model.resultsHeight > 0 {
                SearchResultsView(model: model)
                    .transition(reduceMotion ? .opacity : AnyTransition(.blurReplace).combined(with: .scale(scale: 0.95, anchor: .top)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .animation(model.isExpanded ? expandSpring : collapseSpring, value: model.isExpanded)
        .animation(model.isSearching ? expandSpring : collapseSpring, value: model.isSearching)
        .animation(resultsAnimation, value: model.search.results)
        .animation(activitySpring, value: model.activity)
        .animation(activitySpring, value: model.media.track?.id)
        .animation(activitySpring, value: model.expandedContentHeight)
    }

    /// 배경 블러는 펼쳤을 때와 검색할 때만. 노치 옆 작은 상태에서는 주지 않는다.
    private var haloOpacity: Double {
        model.isExpanded || model.isSearching ? 1 : 0
    }

    private var shadowOpacity: Double {
        if model.isExpanded || model.isSearching { return 0.4 }
        return model.activity != nil ? 0.25 : 0
    }

    @ViewBuilder
    private var content: some View {
        ZStack(alignment: .top) {
            if model.isSearching {
                SearchFieldView(model: model)
                    .frame(width: IslandModel.searchWidth,
                           height: model.notchSize.height + IslandModel.searchFieldHeight,
                           alignment: .top)
                    .transition(revealTransition)
            } else if model.isExpanded {
                // 펼친 화면은 최종 크기로 고정해 두고, 섬이 커지며 "드러나게" 한다.
                ExpandedView(model: model)
                    .frame(width: IslandModel.expandedWidth,
                           height: model.notchSize.height + model.expandedContentHeight,
                           alignment: .top)
                    .transition(revealTransition)
            } else if let activity = model.activity {
                CompactView(activity: activity, model: model)
                    .id(activity.kind)
                    .transition(compactTransition)
            }
        }
    }
}
