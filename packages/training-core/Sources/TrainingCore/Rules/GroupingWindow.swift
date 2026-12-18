/// 仅判断是否可展示待核对预览，不负责写入或启动正式休息。
public struct GroupingWindow: Sendable {
    public enum Sample: Sendable { case completedRep, moving, still, signalLost }

    private var hasRep = false
    private var stillSince: Int64?
    private var previous: Int64?

    public init() {}

    public mutating func reset() { self = Self() }

    public mutating func update(_ sample: Sample, at milliseconds: Int64) -> Bool {
        defer { previous = milliseconds }
        guard milliseconds >= 0, milliseconds >= (previous ?? 0) else {
            stillSince = nil
            return false
        }
        switch sample {
        case .completedRep:
            hasRep = true
            stillSince = milliseconds
        case .moving, .signalLost:
            stillSince = nil
        case .still:
            guard hasRep else { return false }
            if let stillSince { return milliseconds - stillSince >= 4500 }
            stillSince = milliseconds
        }
        return false
    }
}
