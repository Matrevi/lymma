import Foundation

/// 日历、当天记录、图表与明细读取同一份会话快照。计划不参与汇总。
struct HealthDiary {
    struct Event: Identifiable {
        let id: UUID
        let time: Date
        let title: String
        let value: String
        let meal: Bool
    }

    struct Day: Identifiable {
        let date: Date
        let energy: Int?
        let intake: Int?
        let water: Int?
        let events: [Event]
        let incomplete: Bool
        let watchSessions: Int
        var id: Date { date }
        var shortDate: String {
            let calendar = SportDates.calendar
            return "\(calendar.component(.month, from: date))/\(calendar.component(.day, from: date))"
        }
        var hasTraining: Bool { watchSessions > 0 || events.contains { !$0.meal } }
        var hasMeal: Bool { events.contains(where: \.meal) }
        var hasEnergyReading: Bool {
            if energy != nil { return true }
            guard let intake else { return false }
            return intake > 0 || hasMeal
        }
    }

    private let calendar = SportDates.calendar
    private let today: Date
    private let meals: [Date: [MealEntry]]
    private let training: [Date: [SavedSet]]
    private let watches: [Date: [WatchStoredSessionSummary]]
    private let useWatch: Bool
    private let hydration: HydrationLog
    private let energy: EnergyReading
    private let energyHistory: [Date: Int]
    private let preview: Bool

    @MainActor init(today: Date, session: FrontendSession, records: [SavedSet]?) {
        let calendar = SportDates.calendar
        self.today = calendar.startOfDay(for: today)
        watches = FitnessReport.byDay(session.healthWorkouts, through: today)
        useWatch = session.energySource == .watch
        training = Dictionary(grouping: SportHistory.confirmedSets(records, through: today)) {
            calendar.startOfDay(for: $0.draft.finishedAt)
        }
        meals = Dictionary(grouping: session.food.entries) { calendar.startOfDay(for: $0.recordedAt) }
        hydration = session.food.hydration
        energy = session.energy
        energyHistory = session.energyHistory
        preview = session.previewContent
    }

    func report(_ selection: Date) -> FitnessReport {
        let date = calendar.startOfDay(for: selection)
        let sets = training[date, default: []].sorted { $0.draft.finishedAt < $1.draft.finishedAt }
        return FitnessReport(date: date, sets: sets, watches: watches[date, default: []])
    }

    func day(_ selection: Date) -> Day {
        let date = calendar.startOfDay(for: selection)
        let current = date == today
        let food = meals[date, default: []]
        var events = training[date, default: []].map { record in
            Event(id: record.draft.setID, time: record.draft.finishedAt,
                  title: Exercise.recordTitle(for: record.draft.exerciseID),
                  value: "\(record.confirmedReps) 次", meal: false)
        }
        events += food.map {
            Event(id: $0.id, time: $0.recordedAt, title: $0.title, value: $0.amount.energy + " 大卡", meal: true)
        }
        let water = hydration.amount(on: date, calendar: calendar)
        let consumed = energy == .sample && !current ? nil : energy.value(on: date)
        let sample = preview && date < today ? HealthSamples.reading(on: date, today: today) : nil
        let kcal = MealDiary.intake(food).kcal.map { Int($0.rounded()) }
        let workouts = watches[date, default: []]
        let watchEnergy = FitnessReport(date: date, sets: [], watches: workouts).watchEnergy
        let reading = useWatch ? (watchEnergy ?? (preview ? (consumed ?? sample?.energy) : nil))
            : (energy == .sample ? nil : consumed ?? energyHistory[date])
        return Day(date: date, energy: reading,
                   intake: current || !food.isEmpty ? kcal : sample?.intake,
                   water: current || water > 0 ? water : sample?.water,
                   events: events.sorted { $0.time < $1.time }, incomplete: food.contains { $0.base.kcal == nil },
                   watchSessions: workouts.count)
    }

    func series(_ days: Int, ending date: Date) -> [Day] {
        let end = min(today, calendar.startOfDay(for: date))
        return (0..<days).reversed().compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: end).map(day)
        }
    }
}
