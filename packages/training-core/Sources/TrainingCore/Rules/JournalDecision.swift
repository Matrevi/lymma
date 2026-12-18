public struct JournalWrite: Equatable, Sendable {
    public enum Operation: Equatable, Sendable {
        case confirm(Int)
        case delete
    }
    public let expected: Int
    public let operation: Operation

    public init(expected: Int, operation: Operation) {
        self.expected = expected
        self.operation = operation
    }
}

public enum JournalDecision: Equatable, Sendable {
    case apply(Int)
    case replay
    case invalid
    case conflict
}

public func decideJournalWrite(last: JournalWrite?, request: JournalWrite) -> JournalDecision {
    guard request.expected >= 0 else { return .invalid }
    if case .confirm(let n) = request.operation, n <= 0 { return .invalid }
    if let last {
        guard last.expected >= 0, last.expected < Int.max else { return .conflict }
        if last == request { return .replay }
        guard last.operation != .delete, last.expected + 1 == request.expected else {
            return .conflict
        }
    } else {
        guard request.expected == 0, request.operation != .delete else { return .conflict }
    }
    guard request.expected < Int.max else { return .conflict }
    return .apply(request.expected + 1)
}
