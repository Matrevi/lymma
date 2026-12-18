import SwiftUI

enum HistoryRoute: Hashable { case all }

struct TodayView: View {
    let sets: [SavedSet]?
    let start: () -> Void
    let remove: (SavedSet) -> Void

    private var total: String {
        guard let sets else { return "—" }
        return sets.reduce(Decimal.zero) { $0 + Decimal($1.confirmedReps) }.description
    }

    var body: some View {
        List {
            Section {
                HStack {
                    TrainingMetric(title: "完成组数", value: sets.map { String($0.count) } ?? "—", unit: "组")
                    Divider().padding(.trailing, 12)
                    TrainingMetric(title: "深蹲总数", value: total, unit: "次")
                }
                .padding(.vertical, 6)
            }
            Section {
                SquatCard(start: start)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            Section {
                if let sets {
                    if sets.isEmpty {
                        Label("还没有记录，完成一组后在这里查看。", systemImage: "list.bullet.clipboard")
                            .foregroundStyle(Palette.muted).font(.callout).padding(.vertical, 10)
                    }
                    ForEach(sets, id: \.draft.setID) { saved in
                        RecordRow(saved: saved, remove: remove)
                    }
                } else {
                    Text("暂无可用数据").foregroundStyle(Palette.muted)
                }
            } header: {
                HStack {
                    Text("今日记录").font(.headline).foregroundStyle(.primary)
                    Spacer()
                    NavigationLink(value: HistoryRoute.all) {
                        Label("全部记录", systemImage: "chevron.right").labelStyle(.titleOnly)
                            .font(.subheadline).frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("history")
                }
            }
        }
        .listSectionSpacing(18)
        .navigationTitle("今日")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Text(Date.now, format: .dateTime.month().day().weekday(.wide))
                    .font(.subheadline.weight(.medium)).foregroundStyle(Palette.muted)
                    .padding(.horizontal, 6)
            }
        }
    }
}

struct SquatCard: View {
    let start: () -> Void
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        VStack(spacing: 16) {
            let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
            layout {
                VStack(alignment: .leading, spacing: 9) {
                    Label("自由训练", systemImage: "bolt.fill")
                        .font(.subheadline.weight(.medium))
                    Text("徒手深蹲").font(.title.bold())
                    Text("自重 · 无需器械").font(.footnote).foregroundStyle(Color(red: 0.34, green: 0.32, blue: 0.27))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                SquatArt().frame(maxWidth: 156, maxHeight: 140)
            }
            .foregroundStyle(Palette.ink)
            Button(action: start) {
                Label("手记一组", systemImage: "plus")
            }
            .buttonStyle(PrimaryAction())
            .accessibilityIdentifier("startManual")
        }
        .padding(18)
        .background(Color(red: 1, green: 0.96, blue: 0.83), in: RoundedRectangle(cornerRadius: 24))
    }
}
