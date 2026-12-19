#if DEBUG
import SwiftUI

#Preview("待开始 · 力量训练") {
    WorkoutView(training: WorkoutStub(scenario: .interactive))
}

#Preview("训练中 · 联动与休息") {
    WorkoutView(training: WorkoutStub(scenario: .restActive))
}

#Preview("训练中 · 手机关联请求") {
    WorkoutView(training: WorkoutStub(scenario: .linkProposed))
}

#Preview("已暂停 · 跨小时边界") {
    WorkoutView(training: WorkoutStub(scenario: .interactive, initialPhase: .paused))
}

#Preview("已存到 Apple 健康") {
    WorkoutView(training: WorkoutStub(scenario: .saved))
}

#Preview("训练中断核对") {
    WorkoutView(training: WorkoutStub(scenario: .interrupted))
}

#Preview("健康权限被拒") {
    WorkoutView(training: WorkoutStub(scenario: .denied, initialPhase: .failed(.denied)))
}

#Preview("组间休息独立页") {
    RestView(
        restUntil: Date().addingTimeInterval(75),
        lastConfirmedReps: 10,
        canControlRest: true,
        onSkip: {},
        onExtend: {}
    )
}

#Preview("前台计时回退") {
    WorkoutView(training: ForegroundTimer())
}

#Preview("跑步有氧 · 第二页") {
    WorkoutView(training: WorkoutStub(scenario: .runningCardio), initialPage: .telemetryAndLink)
}

#Preview("腕部候选 · 待核对") {
    WorkoutView(training: WorkoutStub(scenario: .strengthCandidate), initialPage: .telemetryAndLink)
}

#Preview("硬件与连接诊断") {
    let stub = WorkoutStub(scenario: .restActive)
    return DiagnosticsSheetView {
        await stub.diagnosticsSnapshot()
    }
}
#endif
