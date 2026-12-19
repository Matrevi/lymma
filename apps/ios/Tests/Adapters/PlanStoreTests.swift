import Foundation
import Testing
import TrainingCore
@testable import LymmaPhone

@Test func planStorePersistsProfileCartDedupAdvisorDiffAndWeeklyCommit() async throws {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }

    let store = LocalPlanStore(folder: folder)
    let profile = TrainingProfile(goal: .muscleGain, daysPerWeek: 3, experience: .beginner, equipmentEnvironment: .dumbbellHome)
    let initialPlan = try await store.saveProfile(profile)
    #expect(initialPlan.days.filter { !$0.isRestDay }.count == 3)

    // 计划车添加 3 个推类动作并把弯举排在卧推前
    let curl = PlanExerciseItem(exerciseID: "dumbbell_bicep_curl", targetSets: 3)
    let bench = PlanExerciseItem(exerciseID: "dumbbell_bench_press", targetSets: 3)
    let press = PlanExerciseItem(exerciseID: "dumbbell_shoulder_press", targetSets: 3)
    let lat = PlanExerciseItem(exerciseID: "dumbbell_lateral_raise", targetSets: 3)

    guard case .added = try await store.addToCart(curl) else {
        Issue.record("预期首次加入成功"); return
    }
    // 重复点击同一动作默认返回防重选择
    let duplicate = try await store.addToCart(curl)
    #expect(duplicate == .duplicateRequiresChoice(existingExerciseID: "dumbbell_bicep_curl"))

    _ = try await store.addToCart(bench)
    _ = try await store.addToCart(press)
    let afterLat = try await store.addToCart(lat)
    guard case .added(let currentCart) = afterLat else {
        Issue.record("预期加入侧平举成功"); return
    }

    // 离线 Tier-1 顾问实时检出推拉失衡与排序优化
    let suggestions = try await store.inspectCurrentCart()
    #expect(suggestions.contains { $0.kind == .pushPullImbalance })
    let orderSuggestion = try #require(suggestions.first { $0.kind == .compoundOrderOptimization })

    // 采纳排序 Diff，版本不匹配被乐观锁拦截
    await #expect(throws: TrainingFailure.staleRevision) {
        _ = try await store.applyCartOperations(orderSuggestion.operations, expectedRevision: 0)
    }
    let orderedCart = try await store.applyCartOperations(orderSuggestion.operations, expectedRevision: currentCart.revision)
    #expect(orderedCart.items.first?.exerciseID == "dumbbell_bench_press")

    // 保存至周三并重开恢复
    let updatedPlan = try await store.commitCartToWeekday(.wednesday, expectedPlanRevision: initialPlan.revision)
    #expect(updatedPlan.revision == initialPlan.revision + 1)
    #expect(try await store.cart().items.isEmpty)

    let reopened = LocalPlanStore(folder: folder)
    let reloadedWednesday = try await reopened.weeklyPlan().days.first { $0.weekday == .wednesday }
    #expect(reloadedWednesday?.items.count == 4)
    #expect(reloadedWednesday?.items.first?.exerciseID == "dumbbell_bench_press")
}
