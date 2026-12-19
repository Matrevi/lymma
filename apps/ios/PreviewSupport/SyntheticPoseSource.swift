#if DEBUG
import Foundation
import TrainingCore

/// 只供隔离日记的真机界面测试使用，经过与前置相机相同的自动识别和草稿流程。
actor SyntheticPoseSource: PoseFrameSource {
    static var testCounter: VisionPhoneCounter? {
        guard ProcessInfo.processInfo.arguments.contains("-test-synthetic-pose") else { return nil }
        return VisionPhoneCounter(source: SyntheticPoseSource())
    }

    private var continuation: AsyncStream<PoseStreamEvent>.Continuation?

    func start(frontCamera: Bool) async -> AsyncStream<PoseStreamEvent> {
        let (stream, sender) = AsyncStream<PoseStreamEvent>.makeStream()
        continuation = sender
        let knee = PosePoint2D(x: 0.5, y: 0.4, confidence: 0.95)
        let ankle = PosePoint2D(x: 0.5, y: 0.1, confidence: 0.95)
        for (index, angle) in [170.0, 170, 130, 95, 92, 135, 168, 170].enumerated() {
            let radians = angle * .pi / 180
            let hip = PosePoint2D(x: 0.5 + 0.3 * sin(radians), y: 0.4 - 0.3 * cos(radians), confidence: 0.95)
            let time = Int64(index * 150)
            let leg = LegLandmarks2D(hip: hip, knee: knee, ankle: ankle)
            sender.yield(.pose(PoseFrame2D(timestampMs: time, personCount: 1, left: leg, right: nil),
                               UpperBodyPoseFrame2D(timestampMs: time, personCount: 1)))
        }
        return stream
    }

    func stop() async {
        continuation?.finish()
        continuation = nil
    }
}
#endif
