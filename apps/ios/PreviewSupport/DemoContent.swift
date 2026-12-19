#if DEBUG
import UIKit

extension PhoneContent {
    /// 独立会话没有 UserDefaults、照片目录或持久日记。
    static func demo(preferences: PhonePreferences, now: Date = .now) -> PhoneContent {
        let session = FrontendSession(previewContent: true)
        session.preferences = preferences
        session.nickname = PhoneIdentity.demo.name
        session.joinedCircles = [.running, .strength]
        let space = PersonalSpace()
        try? space.setSignature("跑步看风景，力量训练看进步。")
        try? space.replace(.avatar, with: UIImage(named: "lymma-mochi-portrait")?.pngData())
        let journal = JournalStub(records: trainingSamples(now), failFirstSave: false)
        return PhoneContent(journal: journal, session: session, space: space)
    }

    private static func trainingSamples(_ now: Date) -> [SavedSet] {
        let calendar = SportDates.calendar
        let today = calendar.startOfDay(for: now)
        let days: [Int: [Exercise]] = [
            2: [.press, .pushUp, .raise],
            4: [.jack, .rope],
            5: [.row, .curl],
            7: [.highKnees, .calf, .crunch]
        ]
        var sets: [SavedSet] = []
        for offset in 1...240 {
            guard let date = calendar.date(byAdding: .day, value: -offset, to: today),
                  let exercises = days[calendar.component(.weekday, from: date)] else { continue }
            let week = offset / 7
            if offset > 7 && (offset % 13 == 0 || week % 11 == 7) { continue }
            for (index, exercise) in exercises.enumerated() {
                let hour = week.isMultiple(of: 2) ? 7 : 18
                guard let time = calendar.date(bySettingHour: hour, minute: 10 + index * 8, second: 0, of: date)
                else { continue }
                let reps = (exercise == .rope ? 60 : 8) + (week * 5 + index * 3) % 11
                let draft = SetDraft(setID: UUID(), sessionID: nil, exerciseID: "demo." + exercise.id,
                                     exerciseVersion: 1, finishedAt: time, detectedReps: nil)
                sets.append(SavedSet(draft: draft, confirmedReps: reps, revision: 1, restUntil: nil))
            }
        }
        return sets.sorted { $0.draft.finishedAt > $1.draft.finishedAt }
    }
}
#endif
