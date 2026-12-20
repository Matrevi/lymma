import Foundation

/// 日历、当天记录、图表与明细读取同一份会话快照。计划不参与汇总。
struct HealthDiary {
    struct Day: Identifiable {
        let date: Date
        let watchEnergy: Int?
        let additionalEnergy: Int?
        var energy: Int? {
            guard let watchEnergy else { return additionalEnergy }
            let (total, overflow) = watchEnergy.addingReportingOverflow(additionalEnergy ?? 0)
            return overflow ? nil : total
        }
        let intake: Int?
        let water: Int?
        let incomplete: Bool
        let hasTraining: Bool
        let hasMeal: Bool
        var id: Date { date }
        var shortDate: String {
            let calendar = SportDates.calendar
            return "\(calendar.component(.month, from: date))/\(calendar.component(.day, from: date))"
        }
        var hasEnergyReading: Bool {
            if energy != nil { return true }
            guard let intake else { return false }
            return intake > 0 || hasMeal
        }
    }

    private let calendar = SportDates.calendar
    private let today: Date
    private let now: Date
    private let confirmedSets: [SavedSet]?
    private let schedule: WorkoutSchedule
    let intakeHistory: IntakeHistory
    private let training: [Date: [SavedSet]]
    private let watches: [Date: [WatchStoredSessionSummary]]
    private let representedWatchIDs: Set<UUID>
    private let additionalEnergyByDate: [String: Int]
    private let preview: Bool

    @MainActor init(today: Date, session: FrontendSession, records: [SavedSet]?) {
        let calendar = SportDates.calendar
        now = today
        self.today = calendar.startOfDay(for: today)
        schedule = session.schedule
        watches = FitnessReport.byDay(session.healthWorkouts, through: today)
        // 手表按开始日归档，手机组按完成日归档。跨午夜的同场记录仍需去重。
        let confirmed = SportHistory.confirmedSets(records, through: today)
        confirmedSets = records == nil ? nil : confirmed
        representedWatchIDs = FitnessReport.representedSessions(sets: confirmed, watches: watches.values.flatMap { $0 })
        training = Dictionary(grouping: confirmed) {
            calendar.startOfDay(for: $0.draft.finishedAt)
        }
        intakeHistory = IntakeHistory(endingAt: today, food: session.food)
        additionalEnergyByDate = session.additionalEnergyByDate
        preview = session.previewContent
    }

    func report(_ selection: Date) -> FitnessReport {
        let date = calendar.startOfDay(for: selection)
        let sets = training[date, default: []].sorted { $0.draft.finishedAt < $1.draft.finishedAt }
        let rest = schedule.day(date, today: today, focus: nil)?.isRest == true
        let progress = FitnessReport.MuscleProgress(confirmed: confirmedSets, day: date, now: now,
                                                     plannedRest: rest, allowReference: !schedule.unreadable)
        return FitnessReport(date: date, sets: sets, watches: watches[date, default: []],
                             representedWatchIDs: representedWatchIDs, muscleProgress: progress)
    }

    func day(_ selection: Date) -> Day {
        let date = calendar.startOfDay(for: selection)
        let current = date == today
        let food = intakeHistory.day(date)
        let sample = preview && date < today ? HealthSamples.reading(on: date, today: today) : nil
        let kcal = food.total.kcal.map { Int($0.rounded()) }
        let workouts = watches[date, default: []]
        let watchEnergy = FitnessReport(date: date, sets: [], watches: workouts).watchEnergy
        return Day(date: date, watchEnergy: watchEnergy ?? (preview && current ? 335 : sample?.energy),
                   additionalEnergy: additionalEnergyByDate[SportDates.key(date, calendar: calendar)],
                   intake: kcal,
                   water: intakeHistory.water(on: date),
                   incomplete: food.incomplete,
                   hasTraining: !workouts.isEmpty || training[date]?.isEmpty == false,
                   hasMeal: food.hasMeal)
    }

    func series(_ days: Int, ending date: Date) -> [Day] {
        let end = min(today, calendar.startOfDay(for: date))
        return (0..<days).reversed().compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: end).map(day)
        }
    }
}
