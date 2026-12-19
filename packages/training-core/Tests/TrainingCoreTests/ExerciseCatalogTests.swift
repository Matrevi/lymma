import Foundation
import Testing
import TrainingCore

@Test func equipmentNormalizationCoversTwelveExactEnumsAndAliases() {
    #expect(EquipmentKind.allCases.count == 12)
    #expect(EquipmentKind.normalize("bodyweight") == .bodyOnly)
    #expect(EquipmentKind.normalize("Body Only") == .bodyOnly)
    #expect(EquipmentKind.normalize("kettlebell") == .kettlebells)
    #expect(EquipmentKind.normalize("ez curl bar") == .ezCurlBar)
    #expect(EquipmentKind.normalize("e-z curl bar") == .ezCurlBar)
    #expect(EquipmentKind.normalize("foam roller") == .foamRoll)
    #expect(EquipmentKind.normalize("resistance band") == .bands)
    #expect(EquipmentKind.normalize("dumbbells") == .dumbbell)
    #expect(EquipmentKind.normalize("unknown_machine_xyz") == nil)
}

@Test func lockedExercisesAndMuscleZonesMatchSpec() {
    #expect(ExerciseCatalog.isSupported("bodyweight-squat"))
    #expect(ExerciseCatalog.isSupported("single_arm_dumbbell_row"))
    #expect(ExerciseCatalog.isSupported("dumbbell_lateral_raise"))
    #expect(ExerciseCatalog.isSupported("dumbbell_bench_press"))
    #expect(ExerciseCatalog.isSupported("dumbbell_bicep_curl"))
    #expect(ExerciseCatalog.isSupported("plank"))
    #expect(ExerciseCatalog.isSupported("dumbbell_squat"))
    #expect(ExerciseCatalog.isSupported("dumbbell_romanian_deadlift"))
    #expect(ExerciseCatalog.isSupported("dumbbell_overhead_tricep_extension"))
    #expect(ExerciseCatalog.isSupported("jumping_jack"))
    #expect(ExerciseCatalog.isSupported("dumbbell_shoulder_press"))
    #expect(ExerciseCatalog.isSupported("jump_rope"))
    #expect(ExerciseCatalog.isSupported("outdoor_running"))
    #expect(ExerciseCatalog.isSupported("burpee"))
    #expect(!ExerciseCatalog.isSupported("hallucinated_exercise"))

    #expect(ExerciseCatalog.definition(for: "plank")?.metricKind == .durationSeconds)
    #expect(ExerciseCatalog.definition(for: "outdoor_running")?.metricKind == .distanceMeters)
    #expect(ExerciseCatalog.definition(for: "jumping_jack")?.metricKind == .reps)

    #expect(AvatarProfileCatalog.communityProfiles.count == 12)
    #expect(AvatarProfileCatalog.isValidAvatarID("01"))
    #expect(AvatarProfileCatalog.isValidAvatarID("12"))
    #expect(AvatarProfileCatalog.isValidAvatarID("mochi"))
    #expect(!AvatarProfileCatalog.isValidAvatarID("1"))
    #expect(!AvatarProfileCatalog.isValidAvatarID("13"))
    #expect(!AvatarProfileCatalog.isValidAvatarID("badge-13"))

    #expect(AvatarMuscleZone.fromUpstreamMuscle("chest") == .chest)
    #expect(AvatarMuscleZone.fromUpstreamMuscle("middle back") == .back)
    #expect(AvatarMuscleZone.fromUpstreamMuscle("quadriceps") == .legs)
    #expect(AvatarMuscleZone.fromUpstreamMuscle("biceps") == .arms)
    #expect(AvatarMuscleZone.fromUpstreamMuscle("abdominals") == .abs)
    #expect(AvatarMuscleZone.fromUpstreamMuscle("shoulders") == .shoulders)
}

@Test func loadVolumeMatchesF03Examples() {
    // F03: 单只 10 lb 弯举 8 次 ≈ 36.29 kg·次
    let curl = LoadCalculator.volumeKgReps(
        value: 10,
        unit: .lb,
        scope: .perHandSingleArm,
        confirmedReps: 8
    )
    #expect(curl != nil)
    if let curl {
        #expect(abs(curl - 36.2873896) < 0.01)
    }

    // F03: 双手各 5 kg 卧推 8 次 = 80 kg·次；改为合计 10 kg 仍为 80 kg·次
    let pressPerHand = LoadCalculator.volumeKgReps(
        value: 5,
        unit: .kg,
        scope: .perHandBothArms,
        confirmedReps: 8
    )
    let pressTotal = LoadCalculator.volumeKgReps(
        value: 10,
        unit: .kg,
        scope: .total,
        confirmedReps: 8
    )
    #expect(pressPerHand == 80.0)
    #expect(pressTotal == 80.0)

    // 单位不明或非法数值不计负重
    #expect(LoadCalculator.volumeKgReps(value: 10, unit: .unknown, scope: .total, confirmedReps: 8) == nil)
    #expect(LoadCalculator.volumeKgReps(value: 10, unit: .kg, scope: .unknown, confirmedReps: 8) == nil)
    #expect(LoadCalculator.volumeKgReps(value: 0, unit: .kg, scope: .total, confirmedReps: 8) == nil)
    #expect(LoadCalculator.volumeKgReps(value: 10, unit: .kg, scope: .total, confirmedReps: 0) == nil)
}

@Test func v3FrontendExercisesAndFull887CatalogAreSupportedForJournal() {
    #expect(ExerciseCatalog.all.count == 18)
    let expectedFrontendPairs: [(String, String)] = [
        ("rope", "jump_rope"),
        ("curl", "dumbbell_bicep_curl"),
        ("press", "dumbbell_bench_press"),
        ("crunch", "crunch"),
        ("row", "single_arm_dumbbell_row"),
        ("jack", "jumping_jack"),
        ("squat", "bodyweight-squat"),
        ("raise", "dumbbell_lateral_raise"),
        ("pushUp", "push_up"),
        ("calf", "standing_calf_raise"),
        ("highKnees", "high_knees")
    ]
    for (frontendKey, backendID) in expectedFrontendPairs {
        #expect(ExerciseCatalog.frontendJournalID(for: frontendKey) == backendID)
        #expect(ExerciseCatalog.isSupported(backendID))
        #expect(FreeExerciseCatalog.supportsForJournal(backendID))
    }

    // 上游 ID 命中精编动作时规范化为内部 ID；其余 887 动作同样允许记组
    #expect(FreeExerciseCatalog.canonicalJournalID(for: "Pushups")?.id == "push_up")
    #expect(FreeExerciseCatalog.canonicalJournalID(for: "Crunches")?.id == "crunch")
    #expect(FreeExerciseCatalog.canonicalJournalID(for: "Barbell_Curl")?.id == "Barbell_Curl")
    #expect(FreeExerciseCatalog.supportsForJournal("Barbell_Curl"))
    #expect(!FreeExerciseCatalog.supportsForJournal("nonexistent_exercise_xyz"))
}
