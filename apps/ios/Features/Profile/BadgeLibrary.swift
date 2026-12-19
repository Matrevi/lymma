import SwiftUI

/// 图鉴顺序与随包图集逐行对应，不表示当前用户的获得状态。
enum ProfileBadge: Int, CaseIterable, Identifiable {
    case debut, flame, summit
    case runner, strength, swim
    case bike, basketball, breath
    case night, sprint, finish

    var id: Self { self }
    static let featured = allCases.prefix(3)

    var title: String {
        switch self {
        case .debut: "初露锋芒"
        case .flame: "七日热力"
        case .summit: "翻山越岭"
        case .runner: "追风者"
        case .strength: "力量觉醒"
        case .swim: "破浪前行"
        case .bike: "自由骑行"
        case .basketball: "球场时刻"
        case .breath: "轻盈呼吸"
        case .night: "月下漫跑"
        case .sprint: "全力冲刺"
        case .finish: "冲过终点"
        }
    }

    // 1086 × 1448 原图的外边距与行列间距不同。切片保留透明边缘。
    var region: CGRect {
        CGRect(x: 25 + rawValue % 3 * 349, y: 49 + rawValue / 3 * 339, width: 332, height: 332)
    }

    @MainActor private static let atlas = UIImage(named: "lymma-sport-badges")?.cgImage
    @MainActor var artwork: CGImage? { Self.atlas?.cropping(to: region) }
}

struct BadgeArt: View {
    let badge: ProfileBadge

    var body: some View {
        Group {
            if let art = badge.artwork {
                Image(decorative: art, scale: 1).resizable().interpolation(.high)
            } else {
                Image(systemName: "medal.fill").resizable().scaledToFit().foregroundStyle(Palette.amber)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .shadow(color: .black.opacity(0.14), radius: 3, y: 3)
        .accessibilityHidden(true)
    }
}

struct BadgeLibrary: View {
    @Environment(\.dynamicTypeSize) private var size
    @ScaledMetric(relativeTo: .headline) private var columnWidth = 100.0
    @State private var selected: ProfileBadge?

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: columnWidth), spacing: 12)], spacing: 30) {
                ForEach(ProfileBadge.allCases) { badge in
                    Button {
                        selected = badge
                    } label: {
                        VStack(spacing: 10) {
                            BadgeArt(badge: badge).frame(maxWidth: 128)
                            Text(badge.title).font(.headline)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("放大查看")
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 28)
        }
        .navigationTitle("徽章库")
        .toolbar(.hidden, for: .tabBar)
        .sheet(item: $selected) { badge in
            NavigationStack {
                VStack(spacing: 20) {
                    BadgeArt(badge: badge).frame(maxWidth: 200, maxHeight: 200)
                    Text(badge.title).font(.title.bold()).multilineTextAlignment(.center)
                }
                .padding()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭", systemImage: "xmark") { selected = nil }
                            .accessibilityIdentifier("closeBadge")
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
            }
            .presentationDetents(size.isAccessibilitySize ? [.large] : [.medium, .large])
        }
    }
}
