import Foundation
import Testing
import TrainingCore

private func encodeLine<T: Encodable>(_ value: T) throws -> String {
    let data = try JSONEncoder().encode(value)
    return String(decoding: data, as: UTF8.self)
}

@Test func syntheticTraceReplayIsDeterministicAndReportsExactLineErrors() throws {
    let header = SyntheticTraceHeader(
        exerciseID: "dumbbell_bicep_curl",
        ruleVersion: 1,
        side: .right,
        scenario: "curl_1rep_regression",
        originUTC: "2026-12-19T00:00:00Z"
    )

    func curlArm(_ elbowAngle: Double) -> ArmLandmarks2D {
        let s = PosePoint2D(x: 0.5, y: 0.7, confidence: 0.95)
        let e = PosePoint2D(x: 0.5, y: 0.5, confidence: 0.95)
        let rad = (Double.pi / 2.0) - (elbowAngle * .pi / 180.0)
        let w = PosePoint2D(x: e.x + 0.2 * cos(rad), y: e.y + 0.2 * sin(rad), confidence: 0.95)
        return ArmLandmarks2D(shoulder: s, elbow: e, wrist: w)
    }

    let samples: [SyntheticTraceSample] = [
        (0, 165.0), (200, 130.0), (500, 80.0), (800, 48.0), (1_100, 85.0), (1_500, 130.0), (1_900, 160.0)
    ].map { offset, ang in
        SyntheticTraceSample(
            offsetMs: offset,
            upperBodyFrame: UpperBodyPoseFrame2D(timestampMs: offset, personCount: 1, rightArm: curlArm(ang))
        )
    }

    let traceText = try ([try encodeLine(header)] + samples.map { try encodeLine($0) }).joined(separator: "\n")
    let doc = try SyntheticTraceReplay.parse(traceText)
    let firstReport = try SyntheticTraceReplay.replay(doc)
    let secondReport = try SyntheticTraceReplay.replay(doc)

    #expect(firstReport == secondReport)
    #expect(firstReport.completedReps == 1)
    #expect(firstReport.processedSamples == samples.count)

    // 乱序时间戳必须在精确行号（第 3 行）报错
    let outOfOrder = try [
        encodeLine(header),
        encodeLine(samples[1]),
        encodeLine(samples[0])
    ].joined(separator: "\n")
    #expect(throws: TraceReplayError.nonMonotonicTimestamp(line: 3, previousMs: 200, currentMs: 0)) {
        _ = try SyntheticTraceReplay.parse(outOfOrder)
    }

    // 损坏 JSON 必须在精确行号（第 2 行）报错
    let corrupt = try [encodeLine(header), "{not-valid-json"].joined(separator: "\n")
    #expect(throws: TraceReplayError.malformedSample(line: 2)) {
        _ = try SyntheticTraceReplay.parse(corrupt)
    }

    // 未知版本必须在第 1 行报错
    let badVersionHeader = SyntheticTraceHeader(
        exerciseID: "dumbbell_bicep_curl",
        ruleVersion: 99,
        side: .right,
        scenario: "bad_version",
        originUTC: "2026-12-19T00:00:00Z"
    )
    let badVersionTrace = try encodeLine(badVersionHeader)
    #expect(throws: TraceReplayError.unsupportedExerciseOrVersion(line: 1, exerciseID: "dumbbell_bicep_curl", ruleVersion: 99)) {
        _ = try SyntheticTraceReplay.parse(badVersionTrace)
    }
}
