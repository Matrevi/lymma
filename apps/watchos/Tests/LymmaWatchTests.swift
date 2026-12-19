import MotionKit
import Testing
@testable import LymmaWatch

/// 开始页只保留三个模式：力量训练、跑步（含步行）、自由运动。
@Test func workoutModesAreStrengthRunAndFree() {
    #expect(WorkoutMode.all.map(\.id) == ["strength", "run", "free"])
}

/// 旧版 iPhone 仍可能发来步行或功能训练的启动请求，名称要映射到现有入口。
@Test func retiredActivitiesKeepTheirTitles() {
    #expect(WorkoutMode.title(for: .walking) == "跑步")
    #expect(WorkoutMode.title(for: .functionalStrengthTraining) == "力量训练")
}

/// 跑步目标距离通过 LiveLink 的 application context 传到手表。
@Test func runTargetContextRoundTrips() {
    let context = LiveLink.runTargetContext(meters: 5000)
    #expect(LiveLink.parseRunTarget(context) == 5000)
    #expect(LiveLink.parseRunTarget([:]) == nil)
    #expect(LiveLink.parseRunTarget([LiveLink.runTargetKey: -1.0]) == 0)
}

/// 深色小马冷启动动画：柔颈探头期间 L 底座保持稳固、2.89 s 定格态完整展开且静止顶点与官方 SVG 零偏差。
@Test func ponyLaunchTimelineGroundsBaseAndCompletesByClimax() {
    // 1. 静止无变形时，顶点严格等于官方 SVG 坐标。
    let restEarTip = LymmaLaunchTimeline.deformPonyPoint(672, 173, rig: .neutral)
    #expect(abs(restEarTip.x - 672) < 0.0001)
    #expect(abs(restEarTip.y - 173) < 0.0001)

    // 2. 左探（0.55 s）与右探（1.18 s 眨眼瞬间）：头部转向明显，但 L 底座（y >= 845）不发生旋转漂移。
    let leftPeek = LymmaLaunchTimeline.sample(at: 0.55)
    #expect(leftPeek.rig.headAngleDeg < -10.0)
    #expect(leftPeek.scarfVisible == false)
    let groundedFoot = LymmaLaunchTimeline.deformPonyPoint(453, 1049, rig: LymmaLaunchFrameState.Rig(
        headAngleDeg: leftPeek.rig.headAngleDeg,
        headShiftX: leftPeek.rig.headShiftX,
        headArcY: leftPeek.rig.headArcY,
        earLagDeg: leftPeek.rig.earLagDeg,
        earPerkDeg: leftPeek.rig.earPerkDeg,
        squashY: 1.0
    ))
    #expect(abs(groundedFoot.x - 453) < 0.0001)
    #expect(abs(groundedFoot.y - 1049) < 0.0001)

    let rightBlink = LymmaLaunchTimeline.sample(at: 1.18)
    #expect(rightBlink.rig.headAngleDeg > 8.0)
    #expect(rightBlink.eyeScaleY < 0.15)

    // 3. 2.89 s 完整定格态：围巾 100% 展开、居中归位、全部 5 个字标字母可见。
    let climax = LymmaLaunchTimeline.sample(at: 2.89)
    #expect(climax.ponyAlpha == 1.0)
    #expect(abs(climax.centerShiftX) < 0.0001)
    #expect(climax.scarfVisible == true)
    #expect(climax.scarfTailProgress == 1.0)
    #expect(climax.wordmarkLetters.count == 5)
    #expect(climax.wordmarkLetters.allSatisfy { $0.opacity > 0.99 && abs($0.offsetY) < 0.01 })
}
