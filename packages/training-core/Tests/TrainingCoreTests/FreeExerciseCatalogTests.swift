import Testing
@testable import TrainingCore

@Suite("离线 887 全量动作库导入与筛选验证（F01）")
struct FreeExerciseCatalogTests {
    @Test("清单与条目数严格匹配 1970b4a8 固定提交的 887 条纯 JSON")
    func manifestAndTotalCount() {
        let manifest = FreeExerciseCatalog.manifest
        #expect(manifest != nil)
        #expect(manifest?.upstreamCommit == FreeExerciseCatalog.upstreamCommit)
        #expect(manifest?.acceptedCount == 887)
        #expect(manifest?.rejectedCount == 0)
        #expect(FreeExerciseCatalog.all.count == 887)
    }

    @Test("12 项精确器械分布与规格完全一致")
    func equipmentDistributionMatchesSpec() {
        let expected: [EquipmentKind: Int] = [
            .bodyOnly: 186,
            .barbell: 170,
            .other: 134,
            .dumbbell: 123,
            .cable: 81,
            .machine: 68,
            .kettlebells: 56,
            .bands: 20,
            .medicineBall: 17,
            .exerciseBall: 12,
            .foamRoll: 11,
            .ezCurlBar: 9
        ]
        for (kind, count) in expected {
            #expect(FreeExerciseCatalog.filter(equipment: kind).count == count)
        }
    }

    @Test("重点动作映射完整，侧平举屏蔽过时倒水指令且仅验证动作开启计次")
    func curatedMappingsAndSafetyFlags() {
        for def in ExerciseCatalog.all where def.upstreamID != nil {
            let record = FreeExerciseCatalog.record(forInternalID: def.id)
            #expect(record != nil)
            #expect(record?.effectiveID == def.id)
            #expect(record?.displayName == def.displayName)
        }

        let lateralRaise = FreeExerciseCatalog.record(forUpstreamID: "Side_Lateral_Raise")
        #expect(lateralRaise != nil)
        #expect(lateralRaise?.supportsCameraCounter == true)
        #expect(lateralRaise?.supportsCoachingCues == true)
        let joinedSteps = (lateralRaise?.guidanceSteps ?? []).joined(separator: " ")
        #expect(!joinedSteps.lowercased().contains("pouring water"))
        #expect(!joinedSteps.contains("倒水"))

        let ordinary = FreeExerciseCatalog.record(forUpstreamID: "3_4_Sit-Up")
        #expect(ordinary != nil)
        #expect(ordinary?.canManualLog == true)
        #expect(ordinary?.supportsCameraCounter == false)
        #expect(ordinary?.supportsCoachingCues == false)
        #expect(ordinary?.hasGuidance == true)
    }

    @Test("离线支持按中文名、英文名、器械与肌群区组合过滤")
    func offlineSearchAndFiltering() {
        let byChinese = FreeExerciseCatalog.filter(equipment: .dumbbell, query: "哑铃弯举")
        #expect(byChinese.contains { $0.id == "Dumbbell_Bicep_Curl" })

        let byZone = FreeExerciseCatalog.filter(equipment: .dumbbell, zone: .shoulders, query: "lateral")
        #expect(byZone.contains { $0.id == "Side_Lateral_Raise" })
    }
}
