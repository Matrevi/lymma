import SwiftUI

struct RecordRow: View {
    let saved: SavedSet
    var showDate = false
    let remove: (SavedSet) -> Void

    var body: some View {
        HStack {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.success)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(Exercise.recordTitle(for: saved.draft.exerciseID)).font(.headline)
                Text(saved.draft.finishedAt.formatted(date: showDate ? .abbreviated : .omitted, time: .shortened))
                    .font(.footnote).foregroundStyle(Palette.muted)
            }
            Spacer()
            Text("\(saved.confirmedReps) 次").monospacedDigit()
                .font(.headline).accessibilityIdentifier(showDate ? "historySet" : "savedSet")
        }
        .padding(.vertical, 4)
        .swipeActions(allowsFullSwipe: false) {
            // 这里只打开确认框，避免 List 在用户确认前先移除这一行。
            Button("删除") { remove(saved) }
                .tint(.red)
                .accessibilityIdentifier("removeSet")
        }
    }
}

struct HistoryView: View {
    @Binding var records: [SavedSet]?
    let remove: (SavedSet) -> Void

    var body: some View {
        Group {
            if let records {
                if records.isEmpty {
                    ContentUnavailableView("暂无本机记录", systemImage: "calendar")
                } else {
                    List(records, id: \.draft.setID) { item in
                        RecordRow(saved: item, showDate: true, remove: remove)
                    }
                }
            } else {
                Text("暂无可用数据")
            }
        }
        .navigationTitle("训练记录")
        .navigationBarTitleDisplayMode(.inline)
    }
}
