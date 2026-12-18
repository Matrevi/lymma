import SwiftUI

/// 正式组间休息界面：仅在手机确认并落盘后返回有效未过期 `restUntil` 时展示。
/// 采集心率期间不播放任何主动触感，全部反馈依赖高对比文字与符号呈现。
struct RestView: View {
    let restUntil: Date
    let lastConfirmedReps: Int?
    let canControlRest: Bool
    let onSkip: @Sendable () async -> Void
    let onExtend: @Sendable () async -> Void
    let onExpired: ((Date) -> Void)?
    let onReturnToWorkout: (() -> Void)?

    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isSubmitting = false
    @State private var hasNotifiedExpiry = false
    @State private var notifiedExpiredDeadline: Date?

    private let restBlue = Color("RestBlue")

    init(
        restUntil: Date,
        lastConfirmedReps: Int?,
        canControlRest: Bool,
        onSkip: @escaping @Sendable () async -> Void,
        onExtend: @escaping @Sendable () async -> Void,
        onExpired: ((Date) -> Void)? = nil,
        onReturnToWorkout: (() -> Void)? = nil
    ) {
        self.restUntil = restUntil
        self.lastConfirmedReps = lastConfirmedReps
        self.canControlRest = canControlRest
        self.onSkip = onSkip
        self.onExtend = onExtend
        self.onExpired = onExpired
        self.onReturnToWorkout = onReturnToWorkout
    }

    nonisolated static func formattedRemaining(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        let minutes = String(format: "%02d:%02d", (clamped % 3600) / 60, clamped % 60)
        return clamped < 3600 ? minutes : "\(clamped / 3600):\(minutes)"
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Group {
                if isLuminanceReduced {
                    TimelineView(.everyMinute) { context in
                        restContent(at: context.date)
                    }
                } else {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        restContent(at: context.date)
                    }
                }
            }
        }
        .transaction { transaction in
            if reduceMotion || isLuminanceReduced {
                transaction.animation = nil
            }
        }
        .task(id: restUntil) {
            hasNotifiedExpiry = (notifiedExpiredDeadline == restUntil)
            guard !hasNotifiedExpiry else { return }
            let remaining = restUntil.timeIntervalSinceNow
            if remaining > 0 {
                do {
                    try await Task.sleep(for: .seconds(remaining))
                } catch {
                    return
                }
            }
            guard !Task.isCancelled, !hasNotifiedExpiry, notifiedExpiredDeadline != restUntil else { return }
            hasNotifiedExpiry = true
            notifiedExpiredDeadline = restUntil
            if let onExpired {
                onExpired(restUntil)
            } else {
                AccessibilityNotification.Announcement("休息结束").post()
            }
        }
    }

    private func restContent(at date: Date) -> some View {
        let remainingSeconds = max(0, Int(ceil(restUntil.timeIntervalSince(date))))
        let isExpired = restUntil.timeIntervalSince(date) <= 0

        return ScrollView {
            VStack(spacing: 8) {
                headerView(isExpired: isExpired)
                countdownView(remainingSeconds: remainingSeconds, isExpired: isExpired)
                confirmedRepsView

                if isExpired {
                    if let onReturnToWorkout {
                        Button {
                            onReturnToWorkout()
                        } label: {
                            Label("返回训练", systemImage: "arrow.uturn.left")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(restBlue)
                        .foregroundStyle(.black)
                        .accessibilityIdentifier("returnFromRest")
                        .accessibilityLabel("休息已结束，返回训练主屏")
                    }
                } else if canControlRest {
                    controlsView
                }
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
        }
    }

    private func headerView(isExpired: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: isExpired ? "checkmark.circle.fill" : "stopwatch.fill")
                .foregroundStyle(isLuminanceReduced ? restBlue.opacity(0.65) : restBlue)
                .accessibilityHidden(true)
            Text(isExpired ? "休息结束" : "组间休息")
                .font(.headline)
                .foregroundStyle(isExpired ? restBlue : .white)
                .multilineTextAlignment(.center)
        }
    }

    private func countdownView(remainingSeconds: Int, isExpired: Bool) -> some View {
        Group {
            if isExpired {
                Text("00:00")
                    .font(.system(.title, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(restBlue)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityLabel("剩余休息时间 0 秒，休息结束")
            } else if isLuminanceReduced {
                let coarseText = remainingSeconds >= 60
                    ? "约 \(Int(ceil(Double(remainingSeconds) / 60.0))) 分"
                    : "不足 1 分"
                Text(coarseText)
                    .font(.system(.title2, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityLabel("剩余休息时间\(coarseText)")
            } else {
                Text(Self.formattedRemaining(remainingSeconds))
                    .font(.system(.title, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityLabel("剩余休息时间")
                    .accessibilityValue(accessibleCountdown(remainingSeconds))
            }
        }
        .frame(minHeight: 34)
    }

    @ViewBuilder
    private var confirmedRepsView: some View {
        if let reps = lastConfirmedReps, reps > 0 {
            Text(isLuminanceReduced ? "—" : "上一组已确认 \(reps) 次")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .accessibilityLabel(isLuminanceReduced ? "腕落隐藏上一组次数" : "上一组已确认 \(reps) 次")
        }
    }

    private var controlsView: some View {
        VStack(spacing: 6) {
            Button {
                submitRestAction(onExtend)
            } label: {
                Label("+30 秒", systemImage: "plus.circle.fill")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(restBlue)
            .foregroundStyle(.black)
            .disabled(isSubmitting)
            .accessibilityIdentifier("extendRest")
            .accessibilityLabel("延长组间休息 30 秒")

            Button {
                submitRestAction(onSkip)
            } label: {
                Label("跳过休息", systemImage: "forward.end.fill")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.bordered)
            .foregroundStyle(.white)
            .disabled(isSubmitting)
            .accessibilityIdentifier("skipRest")
            .accessibilityLabel("跳过当前组间休息")
        }
        .opacity(isLuminanceReduced ? 0.45 : 1.0)
    }

    private func submitRestAction(_ action: @escaping @Sendable () async -> Void) {
        guard !isSubmitting else { return }
        isSubmitting = true
        Task {
            await action()
            isSubmitting = false
        }
    }

    private func accessibleCountdown(_ seconds: Int) -> String {
        let mins = seconds / 60
        let secs = seconds % 60
        if mins > 0 && secs > 0 {
            return "\(mins) 分 \(secs) 秒"
        } else if mins > 0 {
            return "\(mins) 分钟"
        } else {
            return "\(secs) 秒"
        }
    }
}
