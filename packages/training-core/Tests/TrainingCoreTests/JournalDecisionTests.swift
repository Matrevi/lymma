import Testing
@testable import TrainingCore

@Test func journalDecision() {
    let first = JournalWrite(expected: 0, operation: .confirm(8))
    let edit = JournalWrite(expected: 1, operation: .confirm(9))
    let remove = JournalWrite(expected: 2, operation: .delete)
    #expect(decideJournalWrite(last: nil, request: first) == .apply(1))
    #expect(decideJournalWrite(last: first, request: first) == .replay)
    #expect(decideJournalWrite(last: first, request: edit) == .apply(2))
    #expect(decideJournalWrite(last: first, request: .init(expected: 0, operation: .confirm(9))) == .conflict)
    #expect(decideJournalWrite(last: edit, request: first) == .conflict)
    #expect(decideJournalWrite(last: edit, request: remove) == .apply(3))
    #expect(decideJournalWrite(last: remove, request: remove) == .replay)
    #expect(decideJournalWrite(last: remove, request: edit) == .conflict)
    #expect(decideJournalWrite(last: remove, request: .init(expected: 3, operation: .confirm(8))) == .conflict)
    #expect(decideJournalWrite(last: nil, request: .init(expected: 0, operation: .confirm(0))) == .invalid)
    #expect(decideJournalWrite(last: nil, request: .init(expected: -1, operation: .confirm(1))) == .invalid)
    #expect(decideJournalWrite(last: nil, request: .init(expected: 0, operation: .delete)) == .conflict)
    let full = JournalWrite(expected: Int.max - 1, operation: .confirm(8))
    #expect(decideJournalWrite(last: full, request: full) == .replay)
    #expect(decideJournalWrite(last: full, request: .init(expected: Int.max, operation: .delete)) == .conflict)
}
