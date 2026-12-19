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
