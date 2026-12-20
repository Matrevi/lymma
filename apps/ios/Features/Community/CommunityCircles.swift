import SwiftUI

enum TrainingCircle: String, CaseIterable, Identifiable {
    case sprint, climb, running, cycling, racket, strength

    var id: String { rawValue }
    var isAthlete: Bool { self == .sprint || self == .climb }
    /// 目录只展示运动圈，不再展示运动员圈子。
    static var browsable: [TrainingCircle] { allCases.filter { !$0.isAthlete } }

    var title: String {
        switch self {
        case .sprint: "林澈 · 短跑"
        case .climb: "夏宁 · 攀岩"
        case .running: "城市夜跑"
        case .cycling: "周末骑行"
        case .racket: "球拍俱乐部"
        case .strength: "居家力量"
        }
    }

    var cover: TrainingCover {
        switch self {
        case .sprint: .sprinter
        case .climb: .climber
        case .running: .jog
        case .cycling: .coast
        case .racket: .table
        case .strength: .studio
        }
    }
}

struct CircleDirectory: View {
    @Binding var joinedOnly: Bool
    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let visible = TrainingCircle.browsable.filter { !joinedOnly || session.joinedCircles.contains($0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                heading
                if visible.isEmpty {
                    ContentUnavailableView {
                        Label("还没有加入圈子", systemImage: "person.2")
                    } actions: {
                        Button("查看全部圈子") { joinedOnly = false }.frame(minHeight: 44)
                    }
                } else {
                    rows(visible)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 16)
        }
        .id(joinedOnly)
    }

    func toggleJoinedFilter() { joinedOnly.toggle() }

    private var heading: some View {
        HStack(spacing: 8) {
            Text("运动圈").font(.title3.bold()).foregroundStyle(.primary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button(action: toggleJoinedFilter) {
                HStack(spacing: 5) {
                    Image(systemName: joinedOnly ? "checkmark.circle.fill" : "person.2")
                    if !size.isAccessibilitySize { Text("只看已加入") }
                }
                .font(.subheadline.weight(.medium))
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityIdentifier("joinedOnly")
            .accessibilityLabel("只看已加入的圈子")
            .accessibilityAddTraits(joinedOnly ? .isSelected : [])
        }
        .padding(.horizontal, 4)
    }

    private func link(_ circle: TrainingCircle, @ViewBuilder label: () -> some View) -> some View {
        NavigationLink(value: PhoneRoute.circle(circle)) { label().contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityIdentifier("circle." + circle.id)
            .accessibilityValue(session.joinedCircles.contains(circle) ? "已加入" : "")
    }

    private func indicator(_ circle: TrainingCircle) -> some View {
        Group {
            if session.joinedCircles.contains(circle) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint)
            } else {
                Image(systemName: "chevron.right").font(.subheadline.weight(.medium)).foregroundStyle(Palette.muted)
            }
        }
        .accessibilityHidden(true)
    }

    private func rows(_ circles: [TrainingCircle]) -> some View {
        VStack(spacing: 0) {
            ForEach(circles) { circle in
                if circle != circles.first { Divider().padding(.leading, 78) }
                link(circle) {
                    HStack(spacing: 12) {
                        PostPhoto(cover: circle.cover, square: true)
                            .frame(width: 54, height: 54)
                            .clipShape(.rect(cornerRadius: 11))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(circle.title).font(.headline)
                            if let story = session.posts(in: .circle(circle)).first {
                                Text(story.headline).font(.subheadline).foregroundStyle(Palette.muted)
                                    .lineLimit(size.isAccessibilitySize ? 2 : 1)
                            }
                        }
                        Spacer(minLength: 0)
                        indicator(circle)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
            }
        }
        .background(Palette.group, in: .rect(cornerRadius: 16))
    }
}

struct CircleDetail: View {
    let circle: TrainingCircle
    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var size
    @State private var confirmingExit = false
    @State private var composing: ComposeStart?
    @State private var chatting = false

    private var joined: Bool { session.joinedCircles.contains(circle) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    if joined { confirmingExit = true }
                    else { session.joinedCircles.insert(circle) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: joined ? "checkmark" : "person.2")
                        if !size.isAccessibilitySize { Text(joined ? "已加入" : "加入圈子") }
                    }
                }
                .accessibilityIdentifier("circleMembership")
                .accessibilityLabel(joined ? "已加入，退出圈子" : "加入圈子")
                .accessibilityAddTraits(joined ? .isSelected : [])
                .modifier(FloatingAction())
                .alert("退出「\(circle.title)」？", isPresented: $confirmingExit) {
                    Button("退出圈子", role: .destructive) { session.joinedCircles.remove(circle) }
                    Button("取消", role: .cancel) {}
                }
                Spacer()
                ChatEntryButton(chatting: $chatting)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            CommunityFeedView(scope: .circle(circle), composing: $composing)
        }
        .overlay(alignment: .bottomTrailing) { NewPostButton(composing: $composing) }
        .fullScreenCover(isPresented: $chatting) { CommunityChatEntry() }
        .background(Palette.homeCanvas.ignoresSafeArea())
        .navigationTitle(circle.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }
}
