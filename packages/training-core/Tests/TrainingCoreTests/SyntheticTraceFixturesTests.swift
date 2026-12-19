import Foundation
import Testing
import TrainingCore

@Suite("合成轨迹夹具（.mtrace.jsonl）离线全量回放验证")
struct SyntheticTraceFixturesTests {
    private func loadAndReplay(_ name: String) throws -> SyntheticReplayReport {
        guard let url = Bundle.module.url(
            forResource: name,
            withExtension: "mtrace.jsonl",
            subdirectory: "Fixtures/Traces"
        ) else {
            Issue.record("Missing fixture Fixtures/Traces/\(name).mtrace.jsonl")
            throw TraceReplayError.emptyTrace
        }
        let text = try String(contentsOf: url, encoding: .utf8)
        let document = try SyntheticTraceReplay.parse(text)
        let first = try SyntheticTraceReplay.replay(document)
        let second = try SyntheticTraceReplay.replay(document)
        #expect(first == second)
        return first
    }

    @Test("徒手深蹲：2 次标准 + 1 次浅蹲忽略 + 4.5 秒静止触发待核对")
    func bodyweightSquatCleanFixture() throws {
        let report = try loadAndReplay("bodyweight-squat-clean")
        #expect(report.exerciseID == ExerciseCatalog.bodyweightSquatID)
        #expect(report.completedReps == 2)
        #expect(report.triggeredCues.isEmpty)
        #expect(report.suggestedReview == true)
    }

    @Test("单臂哑铃划船：标准基线 + 全部 4 条纠错规则 + 待核对")
    func singleArmRowFixture() throws {
        let report = try loadAndReplay("single-arm-row-scenarios")
        #expect(report.exerciseID == "single_arm_dumbbell_row")
        #expect(report.completedReps == 5)
        #expect(report.suggestedReview == true)
        let cueSet = Set(report.triggeredCues)
        #expect(cueSet.contains(.rowTorsoTwist))
        #expect(cueSet.contains(.rowWristCurl))
        #expect(cueSet.contains(.rowShortRom))
        #expect(cueSet.contains(.rowFastEcc))
    }

    @Test("哑铃侧平举：抬高不足不计次 + 4 次达标 + 全部 4 条纠错规则 + 待核对")
    func lateralRaiseFixture() throws {
        let report = try loadAndReplay("lateral-raise-scenarios")
        #expect(report.exerciseID == "dumbbell_lateral_raise")
        #expect(report.completedReps == 4)
        #expect(report.suggestedReview == true)
        let cueSet = Set(report.triggeredCues)
        #expect(cueSet.contains(.latLowHeight))
        #expect(cueSet.contains(.latWristTwist))
        #expect(cueSet.contains(.latAsym))
        #expect(cueSet.contains(.latShrug))
    }

    @Test("哑铃卧推：4 次达标 + 浅推提示 + 全部 4 条纠错规则 + 待核对")
    func benchPressFixture() throws {
        let report = try loadAndReplay("bench-press-scenarios")
        #expect(report.exerciseID == "dumbbell_bench_press")
        #expect(report.completedReps == 4)
        #expect(report.suggestedReview == true)
        let cueSet = Set(report.triggeredCues)
        #expect(cueSet.contains(.benchWristExt))
        #expect(cueSet.contains(.benchAsym))
        #expect(cueSet.contains(.benchElbowFlare))
        #expect(cueSet.contains(.benchShortRom))
    }

    @Test("哑铃弯举：标准基线 + 全部 4 条纠错规则 + 待核对")
    func bicepCurlFixture() throws {
        let report = try loadAndReplay("bicep-curl-scenarios")
        #expect(report.exerciseID == "dumbbell_bicep_curl")
        #expect(report.completedReps == 5)
        #expect(report.suggestedReview == true)
        let cueSet = Set(report.triggeredCues)
        #expect(cueSet.contains(.curlElbowDrift))
        #expect(cueSet.contains(.curlTorsoSwing))
        #expect(cueSet.contains(.curlWristSup))
        #expect(cueSet.contains(.curlFastEcc))
    }

    @Test("异常与防误报：多人入镜、低置信度不拼半次，反侧腕表不误报")
    func occlusionMultiPersonAndWrongSideWatchFixture() throws {
        let report = try loadAndReplay("bicep-curl-occlusion-and-multiperson")
        #expect(report.exerciseID == "dumbbell_bicep_curl")
        #expect(report.completedReps == 2)
        #expect(report.triggeredCues.isEmpty)
        #expect(report.suggestedReview == true)
    }
}
