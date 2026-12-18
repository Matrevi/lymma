import SwiftUI

/// 保留实际读数。只有绘图比例需要限制在一圈以内。
struct LymmaProgress {
    let value: Int?
    let goal: Int?

    init(value: Int?, goal: Int?) {
        self.value = value.flatMap { $0 >= 0 ? $0 : nil }
        self.goal = goal.flatMap { $0 > 0 ? $0 : nil }
    }

    var fraction: Double? {
        guard let value, let goal else { return nil }
        return min(1, Double(value) / Double(goal))
    }

    var readout: String {
        "\(value.map(String.init) ?? "—")/\(goal.map(String.init) ?? "—")"
    }

    func spoken(unit: String) -> String {
        let actual = value.map { "当前 \($0) \(unit)" } ?? "暂无读数"
        let target = goal.map { "目标 \($0) \(unit)" } ?? "目标未设置"
        return "\(actual)，\(target)"
    }
}

struct LymmaElapsed {
    let seconds: Int?

    var spoken: String {
        guard let seconds, seconds >= 0 else { return "暂无读数" }
        let prefix = seconds >= 3600 ? "\(seconds / 3600) 小时 " : ""
        return "\(prefix)\(seconds / 60 % 60) 分 \(seconds % 60) 秒"
    }

    var clock: String {
        guard let seconds, seconds >= 0 else { return "—" }
        let tail = String(format: "%02d:%02d", seconds / 60 % 60, seconds % 60)
        return seconds < 3600 ? tail : "\(seconds / 3600):\(tail)"
    }
}

#if os(iOS) || os(watchOS)
/// 仅限独立操作。系统栏内使用系统默认按钮，避免重复施加材质。
private struct StandaloneControl: ViewModifier {
    let forceSolid: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    #if os(watchOS)
    @Environment(\.isLuminanceReduced) private var dimmed
    #else
    private let dimmed = false
    #endif

    @ViewBuilder func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, watchOS 26, *), !forceSolid, !opaque, contrast == .standard, !dimmed {
            content.buttonStyle(.glass)
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    private func fallback(_ content: Content) -> some View {
        content.buttonStyle(.plain)
            .foregroundStyle(scheme == .dark ? Color.black : Color.white)
            .background(scheme == .dark ? Color.white : Color.black, in: Capsule())
    }
}
#endif

#if os(iOS)
struct LymmaHistoryButton: View {
    var forceSolid = false
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Label("训练记录", systemImage: "clock.arrow.circlepath")
                .labelStyle(.iconOnly).font(.title3.weight(.medium))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Circle())
        }
        .buttonBorderShape(.circle)
        .modifier(StandaloneControl(forceSolid: forceSolid))
        .accessibilityLabel("训练记录")
    }
}

struct LymmaGoalRing: View {
    let title: String
    let progress: LymmaProgress
    let unit: String
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 16))
        layout {
            if let fraction = progress.fraction {
                Gauge(value: fraction) {
                    Text(title)
                } currentValueLabel: {
                    Text(fraction, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(Color(red: 1, green: 0.796, blue: 0.18))
                .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                let amount = Text(progress.readout).font(.title.weight(.semibold))
                Text("\(amount) \(unit)").monospacedDigit().fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .background(Color(red: 0.129, green: 0.122, blue: 0.110), in: .rect(cornerRadius: 20))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(progress.spoken(unit: unit)))
    }
}
#endif

#if os(watchOS)
/// 调用方传入计时快照，按钮只请求切换。等下一份快照确认后才变更状态。
struct LymmaWatchTimer: View {
    let seconds: Int?
    let paused: Bool
    let pending: Bool
    var forceSolid = false
    let toggle: () -> Void

    var body: some View {
        let elapsed = LymmaElapsed(seconds: seconds)
        VStack(spacing: 6) {
            Text(paused ? "已暂停" : "计时中").font(.headline)
            ViewThatFits(in: .horizontal) {
                Text(elapsed.clock).font(.largeTitle.weight(.semibold)).fixedSize()
                Text(elapsed.clock).font(.title3.weight(.semibold)).fixedSize()
                Text(elapsed.clock).font(.body.bold()).fixedSize(horizontal: false, vertical: true)
            }
            .monospacedDigit()
            .accessibilityLabel("已用时间")
            .accessibilityValue(Text(elapsed.spoken))
            Button(action: toggle) {
                Label(paused ? "继续" : "暂停", systemImage: paused ? "play.fill" : "pause.fill")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .modifier(StandaloneControl(forceSolid: forceSolid))
            .disabled(pending)
            .accessibilityValue(pending ? "请求处理中" : "")
        }
        .frame(maxWidth: .infinity)
        .foregroundStyle(.white)
        .background(Color.black)
    }
}
#endif
