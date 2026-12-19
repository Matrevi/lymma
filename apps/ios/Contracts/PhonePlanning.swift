import Foundation
import TrainingCore

/// iPhone 端周计划、日历排课、训练目标与计划车的统一契约（PB → PF）。
/// 允许 PF 在 `PreviewSupport/` 提供内存替身，与 `LocalPlanStore` 共享同一签名。
protocol PhonePlanStore: Sendable {
    func profile() async throws(TrainingFailure) -> TrainingProfile
    @discardableResult
    func saveProfile(_ profile: TrainingProfile, regenerateWeeklyPlan: Bool) async throws(TrainingFailure) -> WeeklyPlan

    func weeklyPlan() async throws(TrainingFailure) -> WeeklyPlan
    func applyPlanOperations(_ operations: [PlanOperation], expectedRevision: Int) async throws(TrainingFailure) -> WeeklyPlan

    func cart() async throws(TrainingFailure) -> TrainingCore.WorkoutCart
    func addToCart(_ item: PlanExerciseItem, duplicatePolicy: DuplicateCartAddPolicy) async throws(TrainingFailure) -> CartAddOutcome
    func applyCartOperations(_ operations: [PlanOperation], expectedRevision: Int) async throws(TrainingFailure) -> TrainingCore.WorkoutCart
    @discardableResult
    func replaceCartItems(_ items: [PlanExerciseItem]) async throws(TrainingFailure) -> TrainingCore.WorkoutCart
    @discardableResult
    func clearCart() async throws(TrainingFailure) -> TrainingCore.WorkoutCart
    func commitCartToWeekday(_ weekday: PlanWeekday, expectedPlanRevision: Int) async throws(TrainingFailure) -> WeeklyPlan
    func inspectCurrentCart(
        highLoadZones48h: Set<AvatarMuscleZone>,
        unavailableEquipment: Set<EquipmentKind>
    ) async throws(TrainingFailure) -> [PlanAdjustmentSuggestion]

    // MARK: - v3 训练目标与日历级排课

    func trainingGoals() async throws(TrainingFailure) -> TrainingGoalsRecord?
    @discardableResult
    func saveTrainingGoals(_ goals: TrainingGoalsRecord) async throws(TrainingFailure) -> TrainingGoalsRecord

    func calendarSchedule() async throws(TrainingFailure) -> WorkoutScheduleBook
    func calendarPlan(for localDate: String) async throws(TrainingFailure) -> CalendarDayPlan?
    func isDateExplicitlyCleared(_ localDate: String) async throws(TrainingFailure) -> Bool
    @discardableResult
    func saveCalendarPlans(_ plans: [CalendarDayPlan]) async throws(TrainingFailure) -> WorkoutScheduleBook
    @discardableResult
    func clearCalendarPlan(for localDate: String) async throws(TrainingFailure) -> WorkoutScheduleBook
    @discardableResult
    func commitCartToDate(_ localDate: String, title: String, note: String) async throws(TrainingFailure) -> WorkoutScheduleBook
}
