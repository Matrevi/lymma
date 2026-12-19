import Foundation
import Testing
import TrainingCore

@Test func bodySnapshotUsesSingleEnergySourceAndLeavesMissingMetricsNil() {
    let growth = AvatarGrowthEngine.evaluate(events: [], currentLocalDate: "2026-12-19")

    // body-model.md 示例：静息 1500 + 全天活动 400（已含训练 120），摄入 1800 -> 差额 -100，不重复加 120
    let finishedDay = BodyModelEngine.computeSnapshot(from: BodySnapshotInput(
        localDate: "2026-12-18",
        isDayFinished: true,
        confirmedIntakeKcal: 1_800,
        fullDayActiveEnergyKcal: 400,
        restingEnergyEstimateKcal: 1_500,
        proteinGrams: 120,
        proteinTargetGrams: 140,
        waterMilliliters: 2_000,
        confirmedExerciseIDsLast48h: Array(repeating: "dumbbell_bench_press", count: 6),
        weightKg: 70,
        bodyFatPercent: nil, // 体脂缺失不算去脂指标
        growth: growth
    ))
    #expect(finishedDay.netEnergyBalanceKcal == -100.0)
    #expect(finishedDay.leanBodyMassKg == nil)
    #expect(finishedDay.restingHeartRateBPM == nil)
    #expect(finishedDay.muscleZoneLevels[.chest] == .coralHigh)
    #expect(finishedDay.highLoadZones48h.contains(.chest))

    // 未结束的今日不计算全日能量差额
    let ongoingDay = BodyModelEngine.computeSnapshot(from: BodySnapshotInput(
        localDate: "2026-12-19",
        isDayFinished: false,
        confirmedIntakeKcal: 600,
        fullDayActiveEnergyKcal: 200,
        restingEnergyEstimateKcal: 1_500,
        growth: growth
    ))
    #expect(ongoingDay.netEnergyBalanceKcal == nil)
}

@Test func avatarGrowthDeduplicatesXPAndEnforcesGraceDecayAnd14DayReset() {
    // 构造足够升至 Tier 3 (900+ XP) 的事件，附带重复 sourceKey 验证不重复发奖
    var events: [GrowthXPEvent] = []
    for i in 1...30 {
        events.append(GrowthXPEvent(sourceKey: "set-\(i)", localDate: "2026-12-01", kind: .confirmedSet, bonusQualified: true))
    }
    // 重复同一 sourceKey 绝不重复加分
    events.append(GrowthXPEvent(sourceKey: "set-1", localDate: "2026-12-01", kind: .confirmedSet, bonusQualified: true))

    // 当日获得 30 * 35 = 1050 XP -> Tier 3
    let activeDay = AvatarGrowthEngine.evaluate(events: events, currentLocalDate: "2026-12-01")
    #expect(activeDay.effectiveXP == 1_050)
    #expect(activeDay.currentTier == .toned)
    #expect(activeDay.hasFirstSetHeadband)

    // 连续未活跃 3 天（宽限期）：不扣分、不降级
    let graceDay = AvatarGrowthEngine.evaluate(events: events, currentLocalDate: "2026-12-04")
    #expect(graceDay.inactiveDays == 3)
    #expect(graceDay.effectiveXP == 1_050)
    #expect(graceDay.currentTier == .toned)

    // 连续未活跃 6 天（扣 3 天：1050 -> 945 -> 851 -> 766），跌破 900 降回 Tier 2，且同日重复计算结果完全一致
    let decayDayFirst = AvatarGrowthEngine.evaluate(events: events, currentLocalDate: "2026-12-07")
    let decayDaySecond = AvatarGrowthEngine.evaluate(events: events, currentLocalDate: "2026-12-07")
    #expect(decayDayFirst == decayDaySecond)
    #expect(decayDayFirst.inactiveDays == 6)
    #expect(decayDayFirst.effectiveXP == 766)
    #expect(decayDayFirst.currentTier == .active)
    #expect(decayDayFirst.peakTierReached == .toned)
    #expect(decayDayFirst.postureMood == .lowFuel)

    // 连续未活跃 14 天：effectiveXP 归 0，回退 Tier 1，保留 peakTierReached 与纪念发带
    let resetDay = AvatarGrowthEngine.evaluate(events: events, currentLocalDate: "2026-12-15")
    #expect(resetDay.inactiveDays == 14)
    #expect(resetDay.effectiveXP == 0)
    #expect(resetDay.currentTier == .starter)
    #expect(resetDay.streakDays == 0)
    #expect(resetDay.peakTierReached == .toned)
    #expect(resetDay.hasFirstSetHeadband)
    #expect(resetDay.postureMood == .exhausted)
}
