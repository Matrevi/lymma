import SwiftUI

struct BadgeDisplayEditor: View {
    let badges: BadgeCollection
    let apply: (BadgeDisplay) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var custom: Bool
    @State private var selection: [ProfileBadge]

    init(badges: BadgeCollection, display: BadgeDisplay, apply: @escaping (BadgeDisplay) -> Void) {
        self.badges = badges
        self.apply = apply
        _custom = State(initialValue: display != .automatic)
        _selection = State(initialValue: badges.featured(for: display))
    }

    private var draft: BadgeDisplay { custom ? .custom(selection) : .automatic }
    private var shown: [ProfileBadge] { badges.featured(for: draft) }
    private var available: [ProfileBadge] { badges.ranked.filter { !selection.contains($0) } }

    var body: some View {
        NavigationStack {
            List {
                VStack(spacing: 18) {
                    Picker("展示方式", selection: $custom) {
                        Text("自动").tag(false)
                        Text("自选").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 300)
                    BadgeStack(badges: shown)
                        .frame(maxWidth: 316).frame(height: 148)
                        .accessibilityIdentifier("badgeDisplayPreview")
                    Text(hint)
                        .font(.subheadline).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                if custom {
                    editingSections
                } else {
                    Section {
                        ForEach(shown) { badge in
                            row(badge)
                        }
                    }
                }
            }
            .contentMargins(.top, 12, for: .scrollContent)
            .environment(\.editMode, .constant(custom ? .active : .inactive))
            .navigationTitle("主页展示")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", systemImage: "xmark") { dismiss() }
                        .accessibilityIdentifier("cancelBadgeDisplay")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成", systemImage: "checkmark") {
                        apply(draft)
                        dismiss()
                    }
                    .accessibilityIdentifier("applyBadgeDisplay")
                }
            }
        }
    }

    private var hint: String {
        if badges.earned.isEmpty { return "获得徽章后可在这里展示" }
        if !custom { return "星级优先，首枚居中" }
        return selection.count > 1 ? "拖动排序，首枚居中" : "最多展示 3 枚徽章"
    }

    @ViewBuilder private var editingSections: some View {
        if !selection.isEmpty {
            Section {
                ForEach(selection) { badge in
                    HStack(spacing: 8) {
                        Button {
                            withAnimation(reduceMotion ? nil : .snappy) {
                                selection.removeAll { $0 == badge }
                            }
                        } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                                .font(.title3).frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("移除\(badge.title)")
                        .accessibilityIdentifier("removeBadge-\(badge.id)")
                        row(badge)
                    }
                }
                .onMove { offsets, destination in
                    selection.move(fromOffsets: offsets, toOffset: destination)
                }
                .moveDisabled(selection.count < 2)
            } header: {
                Text("展示中 \(selection.count)/\(BadgeDisplay.limit)")
            }
        }
        if !available.isEmpty {
            Section("可添加") {
                ForEach(available) { badge in
                    Button {
                        guard selection.count < BadgeDisplay.limit, !selection.contains(badge) else { return }
                        withAnimation(reduceMotion ? nil : .snappy) { selection.append(badge) }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "plus.circle.fill")
                                .font(.title3).frame(width: 44, height: 44)
                            row(badge).foregroundStyle(.primary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .accessibilityLabel("添加\(badge.title)")
                    .accessibilityIdentifier("addBadge-\(badge.id)")
                    .disabled(selection.count >= BadgeDisplay.limit)
                }
            }
        }
    }

    private func row(_ badge: ProfileBadge) -> some View {
        HStack(spacing: 12) {
            BadgeArt(badge: badge, earned: true).frame(width: 42, height: 42)
            Text(badge.title).font(.body.weight(.medium)).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(badge.title)，\(badge.stars) 星")
    }
}
