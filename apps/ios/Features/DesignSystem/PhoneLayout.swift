import SwiftUI

struct PageHeading<Trailing: View>: View {
    let title: String
    @ViewBuilder let trailing: () -> Trailing
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        layout {
            Text(title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            if !size.isAccessibilitySize { Spacer() }
            trailing().frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SummaryRow: View {
    let summary: TrainingSummary?
    var target: Int? = nil
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        ViewThatFits(in: .horizontal) {
            if !size.isAccessibilitySize { HStack(spacing: 16) { metrics } }
            VStack(alignment: .leading, spacing: 16) { metrics }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var metrics: some View {
        TrainingMetric(title: "训练天数", value: summary.map { value in
            if let target { return "\(value.days)/\(target)" }
            return "\(value.days)"
        } ?? "—", unit: "天")
        Divider()
        TrainingMetric(title: "完成组数", value: summary.map { String($0.groups) } ?? "—", unit: "组")
        Divider()
        TrainingMetric(title: "累计次数", value: summary?.reps.description ?? "—", unit: "次")
    }
}

/// 每个方格均为独立的合成运动照片，按视图尺寸显示对应区域。
struct ExercisePhoto: View {
    let exercise: Exercise
    var portrait = false

    private var tile: (x: CGFloat, y: CGFloat, rows: CGFloat)? {
        switch exercise {
        case .calf: (0, 0, 3)
        case .curl: (1, 0, 3)
        case .press: (0, 1, 3)
        case .raise: (1, 1, 3)
        case .row: (0, 2, 3)
        case .pushUp: (1, 2, 3)
        case .rope: (0, 0, 2)
        case .jack: (1, 0, 2)
        case .crunch: (0, 1, 2)
        case .highKnees: (1, 1, 2)
        case .squat: nil
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let edge = max(proxy.size.width, proxy.size.height) * (portrait ? 2.5 : 1.01)
            if let tile {
                Image(tile.rows == 3 ? "lymma-exercises" : "lymma-cardio").resizable()
                    .frame(width: edge * 2, height: edge * tile.rows)
                    .offset(x: -tile.x * edge + (proxy.size.width - edge) / 2,
                            y: -tile.y * edge + (portrait ? 0 : (proxy.size.height - edge) / 2))
            } else {
                Image(systemName: "figure.strengthtraining.functional")
                    .resizable().scaledToFit().padding(edge * 0.2)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .foregroundStyle(.white).background(Palette.ink)
            }
        }
        .clipped()
        // 裁切只改变显示范围。避免图集中未显示的区域挡住相邻行的触摸。
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct ExerciseLabel: View {
    let exercise: Exercise
    let detail: String

    var body: some View {
        HStack(spacing: 14) {
            ExercisePhoto(exercise: exercise)
                .frame(width: 78, height: 68)
                .clipShape(.rect(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 5) {
                Text(exercise.title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(Palette.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct DemoNotice: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "info.circle")
            .font(.footnote).foregroundStyle(Palette.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension View {
    @ViewBuilder func adaptiveSegments(_ size: DynamicTypeSize) -> some View {
        if size.isAccessibilitySize {
            pickerStyle(.menu).frame(minHeight: 44)
        } else {
            pickerStyle(.segmented)
        }
    }
}
