import SwiftUI
import TrainingCore

/// Apple Watch 连接与传感器只读诊断面板。
/// 遵循纯黑 `#000000` 底色、文字+图标双重表达（不单靠颜色）、动态字体与小表盘滚动适配及心率期零触感约束（F07）。
/// 仅消费冻结契约 `WatchDiagnosticsSnapshot`，关闭面板绝不中断或结束当前训练。
struct DiagnosticsSheetView: View {
    let loadSnapshot: @Sendable () async -> WatchDiagnosticsSnapshot

    @Environment(\.dismiss) private var dismiss
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var snapshot: WatchDiagnosticsSnapshot?
    @State private var isRefreshing = false

    private let savedGreen = Color("SavedGreen")
    private let restBlue = Color("RestBlue")
    private let adjustAmber = Color("AdjustAmber")
    private let failedRed = Color("FailedRed")
    private let heartRed = Color("HeartRed")

    init(
        initialSnapshot: WatchDiagnosticsSnapshot? = nil,
        loadSnapshot: @escaping @Sendable () async -> WatchDiagnosticsSnapshot
    ) {
        self.loadSnapshot = loadSnapshot
        _snapshot = State(initialValue: initialSnapshot)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    headerSection

                    if let current = snapshot {
                        phoneConnectivitySection(current)
                        offlineQueueSection(current)
                        telemetryAndReceiptSection(current)
                        heartRateSafetySection(current)
                    } else {
                        loadingSection
                    }
                }
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .preferredColorScheme(.dark)
        .transaction { transaction in
            if reduceMotion || isLuminanceReduced {
                transaction.animation = nil
            }
        }
        .task {
            await performRefresh()
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        let actionLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 6))
            : AnyLayout(HStackLayout(spacing: 6))

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "stethoscope")
                    .font(.footnote)
                    .foregroundStyle(restBlue)
                    .accessibilityHidden(true)

                Text("连接与传感器诊断")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
                    .accessibilityAddTraits(.isHeader)
            }

            actionLayout {
                Button {
                    Task {
                        await performRefresh()
                    }
                } label: {
                    HStack(spacing: 4) {
                        if isRefreshing {
                            ProgressView()
                                .controlSize(.mini)
                                .accessibilityHidden(true)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .accessibilityHidden(true)
                        }
                        Text(isRefreshing ? "刷新中" : "刷新")
                    }
                    .font(.caption2.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .tint(restBlue)
                .disabled(isRefreshing)
                .accessibilityIdentifier("refreshDiagnostics")
                .accessibilityLabel("刷新连接与传感器诊断")
                .accessibilityValue(isRefreshing ? "正在刷新" : "")

                Button {
                    dismiss()
                } label: {
                    Label("关闭", systemImage: "xmark")
                        .font(.caption2.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .tint(Color.white.opacity(0.24))
                .accessibilityIdentifier("closeDiagnostics")
                .accessibilityLabel("关闭连接与传感器诊断")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var loadingSection: some View {
        VStack(spacing: 8) {
            ProgressView()
                .tint(restBlue)
            Text("正在读取诊断信息…")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Section 1: Phone Connectivity

    private func phoneConnectivitySection(_ current: WatchDiagnosticsSnapshot) -> some View {
        let sessionDisplay: String
        let sessionAccessible: String
        if isLuminanceReduced {
            sessionDisplay = "—"
            sessionAccessible = "腕落已隐藏关联会话编号"
        } else if let sessionID = current.linkedSessionID {
            let prefix = String(sessionID.uuidString.prefix(8))
            sessionDisplay = prefix
            sessionAccessible = "当前显式关联会话编号前八位 \(prefix)"
        } else {
            sessionDisplay = "未关联"
            sessionAccessible = "当前显式关联会话：未关联"
        }

        return sectionCard(icon: "iphone", iconColor: restBlue, title: "手机连接") {
            statusRow(
                label: "WCSession 支持",
                isOK: current.wcSupported,
                okIcon: "checkmark.circle.fill",
                failIcon: "xmark.circle.fill",
                failColor: failedRed,
                okText: "支持",
                failText: "不支持"
            )

            statusRow(
                label: "WCSession 激活",
                isOK: current.wcActivated,
                okIcon: "checkmark.circle.fill",
                failIcon: "exclamationmark.triangle.fill",
                failColor: adjustAmber,
                okText: "已激活",
                failText: "未激活"
            )

            statusRow(
                label: "WCSession 可达",
                isOK: current.wcReachable,
                okIcon: "checkmark.circle.fill",
                failIcon: "minus.circle.fill",
                failColor: adjustAmber,
                okText: "可达",
                failText: "不可达"
            )

            keyValueRow(
                label: "显式关联会话",
                value: sessionDisplay,
                valueColor: current.linkedSessionID != nil && !isLuminanceReduced ? .white : .secondary,
                leadingIcon: current.linkedSessionID != nil && !isLuminanceReduced ? "link.circle.fill" : "link",
                leadingIconColor: current.linkedSessionID != nil && !isLuminanceReduced ? restBlue : .secondary,
                monospaced: current.linkedSessionID != nil && !isLuminanceReduced,
                accessibilityLabel: sessionAccessible
            )
        }
    }

    // MARK: - Section 2: Offline Queue

    private func offlineQueueSection(_ current: WatchDiagnosticsSnapshot) -> some View {
        let ackCount = max(0, current.pendingAckCount)
        let segmentCount = max(0, current.pendingSegmentCount)
        let fileCount = max(0, current.pendingFileCount)

        return sectionCard(icon: "tray.full.fill", iconColor: restBlue, title: "离线队列") {
            queueCountRow(label: "待发回执", count: ackCount, accessibilityUnit: "条")
            queueCountRow(label: "待发候选摘要", count: segmentCount, accessibilityUnit: "条")
            queueCountRow(label: "待发路线/轨迹文件", count: fileCount, accessibilityUnit: "个")
        }
    }

    // MARK: - Section 3: Wrist Telemetry & Receipt

    private func telemetryAndReceiptSection(_ current: WatchDiagnosticsSnapshot) -> some View {
        let requestedText = "\(max(0, current.requestedTelemetryHz)) Hz"
        let actualText: String
        let actualAccessible: String
        if isLuminanceReduced {
            actualText = "—"
            actualAccessible = "实测频率已隐藏"
        } else if let actual = current.actualTelemetryHz, actual.isFinite, actual >= 0 {
            let formatted = String(format: "%.1f Hz", actual)
            actualText = formatted
            actualAccessible = "实测频率 \(formatted)"
        } else {
            actualText = "—"
            actualAccessible = "实测频率暂无读数"
        }

        let dropped = max(0, current.droppedTelemetryPackets)
        let droppedDisplay = isLuminanceReduced ? "—" : "\(dropped)"
        let droppedAccessible = isLuminanceReduced ? "腕落已隐藏丢包数" : "丢包数 \(dropped)"
        let wearText = isLuminanceReduced ? "—" : wearSideLabel(current.wearSide)
        let wearAccessible = isLuminanceReduced ? "腕落已隐藏佩戴侧" : "佩戴侧：\(wearSideLabel(current.wearSide))"
        let trimmedReceipt = current.receiptStatus.trimmingCharacters(in: .whitespacesAndNewlines)
        let receiptDisplay = isLuminanceReduced ? "—" : (trimmedReceipt.isEmpty ? "—" : trimmedReceipt)
        let receiptAccessible = isLuminanceReduced
            ? "腕落已隐藏本机收据状态"
            : "本机收据状态：\(trimmedReceipt.isEmpty ? "无" : trimmedReceipt)"

        return sectionCard(icon: "waveform.path.ecg", iconColor: restBlue, title: "腕部采样与收据") {
            keyValueRow(
                label: "请求频率",
                value: requestedText,
                valueColor: .white,
                monospaced: true,
                accessibilityLabel: "请求频率 \(requestedText)"
            )

            keyValueRow(
                label: "实测频率",
                value: actualText,
                valueColor: actualText == "—" ? .secondary : .white,
                monospaced: true,
                accessibilityLabel: actualAccessible
            )

            keyValueRow(
                label: "丢包数",
                value: droppedDisplay,
                valueColor: isLuminanceReduced ? .secondary : (dropped > 0 ? adjustAmber : .white),
                leadingIcon: (!isLuminanceReduced && dropped > 0) ? "exclamationmark.triangle.fill" : nil,
                leadingIconColor: adjustAmber,
                monospaced: true,
                accessibilityLabel: droppedAccessible
            )

            keyValueRow(
                label: "佩戴侧",
                value: wearText,
                valueColor: (isLuminanceReduced || current.wearSide == .unknown) ? .secondary : .white,
                monospaced: false,
                accessibilityLabel: wearAccessible
            )

            VStack(alignment: .leading, spacing: 2) {
                Text("本机收据")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(receiptDisplay)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(receiptDisplay == "—" ? Color.secondary : Color.white)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(receiptAccessible)
        }
    }

    // MARK: - Section 4: Heart Rate Safety Constraint (F07)

    private func heartRateSafetySection(_ current: WatchDiagnosticsSnapshot) -> some View {
        sectionCard(icon: "heart.fill", iconColor: heartRed, title: "心率安全约束") {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: current.hapticsDisabledDuringHR ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(current.hapticsDisabledDuringHR ? savedGreen : adjustAmber)
                    .accessibilityHidden(true)

                Text(current.hapticsDisabledDuringHR ? "心率期触感：已禁用 (F07)" : "心率期触感：异常开启 (F07)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(current.hapticsDisabledDuringHR ? savedGreen : adjustAmber)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text("采集心率期间不主动播放腕上触感，反馈仅通过文字与图标传达")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
        }
    }

    // MARK: - Reusable Components

    private func sectionCard<Content: View>(
        icon: String,
        iconColor: Color,
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption2)
                    .foregroundStyle(iconColor)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
            }

            content()
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func statusRow(
        label: String,
        isOK: Bool,
        okIcon: String,
        failIcon: String,
        failColor: Color,
        okText: String,
        failText: String
    ) -> some View {
        let text = isOK ? okText : failText
        let color = isOK ? savedGreen : failColor
        let symbol = isOK ? okIcon : failIcon

        return keyValueRow(
            label: label,
            value: text,
            valueColor: color,
            leadingIcon: symbol,
            leadingIconColor: color,
            monospaced: false,
            accessibilityLabel: "\(label)：\(text)"
        )
    }

    private func queueCountRow(label: String, count: Int, accessibilityUnit: String) -> some View {
        keyValueRow(
            label: label,
            value: "\(count)",
            valueColor: count > 0 ? adjustAmber : .white,
            leadingIcon: count > 0 ? "exclamationmark.triangle.fill" : "checkmark.circle.fill",
            leadingIconColor: count > 0 ? adjustAmber : savedGreen,
            monospaced: true,
            accessibilityLabel: "\(label) \(count) \(accessibilityUnit)"
        )
    }

    private func keyValueRow(
        label: String,
        value: String,
        valueColor: Color,
        leadingIcon: String? = nil,
        leadingIconColor: Color = .secondary,
        monospaced: Bool,
        accessibilityLabel: String
    ) -> some View {
        let rowLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 4))

        return rowLayout {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)

            if !dynamicTypeSize.isAccessibilitySize {
                Spacer(minLength: 4)
            }

            HStack(spacing: 4) {
                if let leadingIcon {
                    Image(systemName: leadingIcon)
                        .font(.caption2)
                        .foregroundStyle(leadingIconColor)
                        .accessibilityHidden(true)
                }
                Text(value)
                    .font(monospaced ? .caption2.weight(.semibold).monospacedDigit() : .caption2.weight(.semibold))
                    .foregroundStyle(valueColor)
                    .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
    }

    // MARK: - Helpers

    private func performRefresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        let latest = await loadSnapshot()
        guard !Task.isCancelled else { return }
        snapshot = latest
    }

    private func wearSideLabel(_ side: WearWristSide) -> String {
        switch side {
        case .left:
            return "左手"
        case .right:
            return "右手"
        case .unknown:
            return "未知"
        }
    }
}
