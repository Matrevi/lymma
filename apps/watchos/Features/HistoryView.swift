import MotionKit
import SwiftUI

private enum HistoryDateFormat {
    static func short(_ date: Date) -> String {
        let components = Calendar.current.dateComponents([.month, .day, .hour, .minute], from: date)
        return String(format: "%02d/%02d %02d:%02d",
                      components.month ?? 0, components.day ?? 0,
                      components.hour ?? 0, components.minute ?? 0)
    }
}

/// 卡片导航链接样式：去除系统默认叠层背景，保留减弱动态效果安全的按下反馈。
private struct HistoryCardLinkStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.78 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// 手表端本地训练历史列表：离线浏览最近训练记录，支持损坏文件保护与手动重建。
struct WatchHistoryListView: View {
    @EnvironmentObject private var workout: WorkoutManager
    @Environment(\.isLuminanceReduced) private var lowPower
    @State private var confirmingReset = false

    var body: some View {
        Group {
            if workout.historyStoreDamaged {
                damagedState
            } else if workout.recentHistory.isEmpty {
                emptyState
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(workout.recentHistory) { item in
                            NavigationLink {
                                WatchHistoryDetailView(item: item)
                            } label: {
                                historyRow(item)
                            }
                            .buttonStyle(HistoryCardLinkStyle())
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 4)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .navigationTitle("训练历史")
        .onAppear { workout.reloadHistory() }
        .confirmationDialog("清空损坏历史？", isPresented: $confirmingReset, titleVisibility: .visible) {
            Button("清空并重建", role: .destructive) {
                workout.resetDamagedHistory()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将移除手表本地损坏的历史文件并重建空库，Apple 健康记录不受影响。")
        }
    }

    private var damagedState: some View {
        ScrollView {
            VStack(spacing: 10) {
                LymmaCard(padding: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("历史文件损坏", systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(LymmaColor.caution)
                        Text("历史记录文件已损坏，原文件已保留。")
                            .font(.footnote)
                            .foregroundStyle(.white)
                        Text("确认清空重建后将恢复本地历史记录，Apple 健康记录不受影响。")
                            .font(.caption2)
                            .foregroundStyle(LymmaColor.secondaryText)
                    }
                }
                if !lowPower {
                    Button(role: .destructive) {
                        confirmingReset = true
                    } label: {
                        Label("清空并重建", systemImage: "trash")
                    }
                    .buttonStyle(LymmaSecondaryButtonStyle(foreground: LymmaColor.danger))
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 4)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var emptyState: some View {
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.title2)
                    .foregroundStyle(LymmaColor.sun)
                    .accessibilityHidden(true)
                Text("暂无训练历史")
                    .font(.headline)
                    .foregroundStyle(.white)
                Text("完成训练后，最近记录会保存在手表本地供离线回看。")
                    .font(.footnote)
                    .foregroundStyle(LymmaColor.secondaryText)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 8)
            .padding(.vertical, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func historyRow(_ item: WatchWorkoutHistoryItem) -> some View {
        let primaryStat = item.kind == .motion
            ? "\(item.totalReps) 次 · \(item.setReps.count) 组"
            : String(format: "%.2f 公里", item.distanceMeters / 1000)
        let hrText = lowPower ? "—" : (item.averageHeartRate.map { "\(Int($0)) 次/分" } ?? "—")
        let symbol = item.kind == .route ? "figure.run" : "dumbbell.fill"

        return LymmaCard(padding: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: symbol)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(LymmaColor.sun)
                    Text(item.title)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(HistoryDateFormat.short(item.finishedAt))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(LymmaColor.secondaryText)
                        .lineLimit(1)
                }

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(MetricsPage.clock(item.duration))
                        .font(.system(.title3, design: .rounded).monospacedDigit().weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(LymmaColor.secondaryText)
                        .accessibilityHidden(true)
                }

                HStack(spacing: 6) {
                    Text(primaryStat)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(LymmaColor.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    HStack(spacing: 3) {
                        Image(systemName: "heart.fill")
                            .font(.caption2)
                            .foregroundStyle(LymmaColor.heart)
                        Text(hrText)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(LymmaColor.secondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// 手表端本地训练历史详情页：复用总结页同源图表与指标卡，并支持单条本地删除。
struct WatchHistoryDetailView: View {
    let item: WatchWorkoutHistoryItem

    @EnvironmentObject private var workout: WorkoutManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isLuminanceReduced) private var lowPower
    @State private var confirmingDelete = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                header
                LymmaCard(padding: 8) {
                    RecapChartView(recap: item.recap, bars: .max, reveal: 1, animated: false)
                }
                LymmaCard(padding: 8) {
                    RecapStatsView(recap: item.recap)
                }
                if !lowPower {
                    Button(role: .destructive) {
                        confirmingDelete = true
                    } label: {
                        Label("删除本条回看", systemImage: "trash")
                    }
                    .buttonStyle(LymmaSecondaryButtonStyle(foreground: LymmaColor.danger))
                    .padding(.top, 2)
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 4)
        }
        .scrollBounceBehavior(.basedOnSize)
        .navigationTitle("训练详情")
        .confirmationDialog("删除本条回看？", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("删除本条回看", role: .destructive) {
                workout.deleteHistoryItem(id: item.id)
                dismiss()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("仅删除手表本地历史回看，Apple 健康记录不受影响。")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: item.kind == .route ? "figure.run" : "dumbbell.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(LymmaColor.sun)
                Text(item.title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(LymmaColor.sun)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(HistoryDateFormat.short(item.finishedAt))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(LymmaColor.secondaryText)
                    .lineLimit(1)
            }
            Text(MetricsPage.clock(item.duration))
                .font(.system(.title3, design: .rounded).monospacedDigit().weight(.bold))
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 2)
        .accessibilityElement(children: .combine)
    }
}
