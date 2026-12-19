import SwiftUI

struct BadgeLibrary: View {
    @Environment(FrontendSession.self) private var session
    @Environment(\.profileBadges) private var badges
    @ScaledMetric(relativeTo: .headline) private var columnWidth = 100.0
    @State private var selected: ProfileBadge?
    @State private var editingDisplay = false

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: columnWidth), spacing: 12)], spacing: 26) {
                ForEach(badges.ordered) { badge in
                    let earned = badges.earned.contains(badge)
                    Button {
                        selected = badge
                    } label: {
                        VStack(spacing: 12) {
                            BadgeArt(badge: badge, earned: earned)
                                .frame(maxWidth: 118)
                                .padding(.horizontal, 5)
                            HStack(spacing: 3) {
                                if !earned {
                                    Image(systemName: "lock.fill").font(.caption2)
                                }
                                Text(badge.title).font(.callout.weight(.semibold))
                                    .multilineTextAlignment(.center)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .foregroundStyle(earned ? Color.primary : Palette.muted)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(badge.title)
                    .accessibilityValue(earned ? "已获得" : "未获得")
                    .accessibilityHint("查看徽章和解锁条件")
                    .accessibilityIdentifier("achievement-\(badge.id)")
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 24)
        }
        .navigationTitle("徽章库")
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            collectionCount
            ToolbarItem(placement: .topBarTrailing) {
                Button("展示") { editingDisplay = true }
                    .accessibilityHint("选择在个人主页展示的徽章")
                    .accessibilityIdentifier("editBadgeDisplay")
            }
        }
        .sheet(isPresented: $editingDisplay) {
            BadgeDisplayEditor(badges: badges, display: session.badgeDisplay) {
                session.badgeDisplay = $0
            }
        }
        .sheet(item: $selected) { badge in
            BadgeDetail(badge: badge, earned: badges.earned.contains(badge),
                        progress: badges.progress[badge] ?? [])
        }
    }

    @ToolbarContentBuilder private var collectionCount: some ToolbarContent {
        let count = ToolbarItem(placement: .topBarTrailing) {
            Text("\(badges.earnedCount)/\(BadgeCollection.regular.count)")
                .font(.subheadline.weight(.semibold)).monospacedDigit()
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(Palette.muted)
                .accessibilityLabel("已获得 \(badges.earnedCount) 枚普通徽章，共 \(BadgeCollection.regular.count) 枚")
        }
        if #available(iOS 26, *) {
            count.sharedBackgroundVisibility(.hidden)
        } else {
            count
        }
    }
}

struct BadgeDetail: View {
    let badge: ProfileBadge
    let earned: Bool
    let progress: [BadgeProgress]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    InspectableBadge(badge: badge, earned: earned)
                        .frame(width: 172, height: 172)
                        .padding(.bottom, 4)
                    VStack(spacing: 8) {
                        HStack(spacing: 5) {
                            Image(systemName: earned ? "checkmark.circle.fill" : "lock.fill")
                                .accessibilityHidden(true)
                            Text(earned ? "已获得" : "未获得")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(earned ? Palette.success : Palette.muted)
                        Text(badge.title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                    }
                    VStack(spacing: 8) {
                        Text("解锁条件").font(.subheadline).foregroundStyle(Palette.muted)
                        Text(badge.condition).font(.body.weight(.medium))
                        if badge.usesTrainingDays {
                            Text("当天累计训练满 5 分钟计 1 天")
                                .font(.subheadline).foregroundStyle(Palette.muted)
                        }
                    }
                    if !earned {
                        ForEach(progress, id: \.unit) { item in
                            let layout = size.isAccessibilitySize
                                ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 14))
                            layout {
                                ProgressView(value: Double(item.value), total: Double(item.goal))
                                    .tint(Palette.muted).accessibilityHidden(true)
                                Text(verbatim: "\(item.value)/\(item.goal) \(item.unit)")
                                    .monospacedDigit().fixedSize(horizontal: !size.isAccessibilitySize, vertical: true)
                                    .accessibilityLabel("已完成 \(item.value) \(item.unit)，目标 \(item.goal) \(item.unit)")
                            }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Palette.muted)
                            .frame(maxWidth: 310)
                        }
                    }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24).padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", systemImage: "xmark") { dismiss() }
                        .accessibilityIdentifier("closeBadge")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents(size >= .xxLarge ? [.large] : [.fraction(badge.usesTrainingDays ? 0.65 : 0.56), .large])
        .presentationDragIndicator(.visible)
    }
}
