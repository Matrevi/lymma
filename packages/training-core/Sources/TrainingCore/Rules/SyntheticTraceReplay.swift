import Foundation

/// `.mtrace.jsonl` 合成轨迹头信息（首行固定元数据，对齐 `docs/architecture.md`）。
public struct SyntheticTraceHeader: Sendable, Codable, Equatable {
    public let format: String
    public let exerciseID: String
    public let ruleVersion: Int
    public let side: WorkingSide
    public let unit: String
    public let scenario: String
    public let originUTC: String

    public init(
        format: String = "mtrace.v1",
        exerciseID: String,
        ruleVersion: Int = 1,
        side: WorkingSide = .right,
        unit: String = "normalized_2d",
        scenario: String,
        originUTC: String
    ) {
        self.format = format
        self.exerciseID = exerciseID
        self.ruleVersion = ruleVersion
        self.side = side
        self.unit = unit
        self.scenario = scenario
        self.originUTC = originUTC
    }
}

/// `.mtrace.jsonl` 逐行样本（单调时间偏移、来源、有效性、姿态帧与可选预期阶段）。
public struct SyntheticTraceSample: Sendable, Codable, Equatable {
    public let offsetMs: Int64
    public let source: String
    public let valid: Bool
    public let squatFrame: PoseFrame2D?
    public let upperBodyFrame: UpperBodyPoseFrame2D?
    public let expectedPhase: String?

    public init(
        offsetMs: Int64,
        source: String = "synthetic",
        valid: Bool = true,
        squatFrame: PoseFrame2D? = nil,
        upperBodyFrame: UpperBodyPoseFrame2D? = nil,
        expectedPhase: String? = nil
    ) {
        self.offsetMs = offsetMs
        self.source = source
        self.valid = valid
        self.squatFrame = squatFrame
        self.upperBodyFrame = upperBodyFrame
        self.expectedPhase = expectedPhase
    }
}

public struct SyntheticTraceDocument: Sendable, Equatable {
    public let header: SyntheticTraceHeader
    public let samples: [SyntheticTraceSample]

    public init(header: SyntheticTraceHeader, samples: [SyntheticTraceSample]) {
        self.header = header
        self.samples = samples
    }
}

public struct SyntheticReplayReport: Sendable, Equatable {
    public let exerciseID: String
    public let completedReps: Int
    public let triggeredCues: [CoachingCueID]
    public let suggestedReview: Bool
    public let processedSamples: Int

    public init(
        exerciseID: String,
        completedReps: Int,
        triggeredCues: [CoachingCueID],
        suggestedReview: Bool,
        processedSamples: Int
    ) {
        self.exerciseID = exerciseID
        self.completedReps = completedReps
        self.triggeredCues = triggeredCues
        self.suggestedReview = suggestedReview
        self.processedSamples = processedSamples
    }
}

/// 合成回放校验错误：乱序、损坏或未知版本必须指出精确行号（1-based）并停止，绝不静默补零。
public enum TraceReplayError: Error, Sendable, Equatable {
    case emptyTrace
    case invalidHeader(line: Int)
    case unsupportedFormat(line: Int, format: String)
    case unsupportedExerciseOrVersion(line: Int, exerciseID: String, ruleVersion: Int)
    case malformedSample(line: Int)
    case nonMonotonicTimestamp(line: Int, previousMs: Int64, currentMs: Int64)
    case missingPayload(line: Int)
}

public enum SyntheticTraceReplay {
    public static let supportedFormat = "mtrace.v1"

    public static func parse(_ text: String) throws(TraceReplayError) -> SyntheticTraceDocument {
        let rawLines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        var nonEmptyLines: [(lineNumber: Int, content: String)] = []
        for (idx, line) in rawLines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                nonEmptyLines.append((idx + 1, trimmed))
            }
        }
        guard let first = nonEmptyLines.first else {
            throw .emptyTrace
        }

        let decoder = JSONDecoder()
        guard let headerData = first.content.data(using: .utf8),
              let header = try? decoder.decode(SyntheticTraceHeader.self, from: headerData) else {
            throw .invalidHeader(line: first.lineNumber)
        }
        guard header.format == supportedFormat else {
            throw .unsupportedFormat(line: first.lineNumber, format: header.format)
        }
        guard ExerciseCatalog.isSupported(header.exerciseID, version: header.ruleVersion) else {
            throw .unsupportedExerciseOrVersion(
                line: first.lineNumber,
                exerciseID: header.exerciseID,
                ruleVersion: header.ruleVersion
            )
        }

        var samples: [SyntheticTraceSample] = []
        var previousOffsetMs: Int64?

        for entry in nonEmptyLines.dropFirst() {
            guard let data = entry.content.data(using: .utf8),
                  let sample = try? decoder.decode(SyntheticTraceSample.self, from: data) else {
                throw .malformedSample(line: entry.lineNumber)
            }
            guard sample.offsetMs >= 0 else {
                throw .nonMonotonicTimestamp(line: entry.lineNumber, previousMs: previousOffsetMs ?? 0, currentMs: sample.offsetMs)
            }
            if let prev = previousOffsetMs, sample.offsetMs < prev {
                throw .nonMonotonicTimestamp(line: entry.lineNumber, previousMs: prev, currentMs: sample.offsetMs)
            }
            if sample.valid && sample.squatFrame == nil && sample.upperBodyFrame == nil {
                throw .missingPayload(line: entry.lineNumber)
            }
            previousOffsetMs = sample.offsetMs
            samples.append(sample)
        }

        return SyntheticTraceDocument(header: header, samples: samples)
    }

    /// 确定性执行合成回放：相同轨迹与规则版本重复执行产生完全一致的次数、提示次序与组边界。
    public static func replay(_ document: SyntheticTraceDocument) throws(TraceReplayError) -> SyntheticReplayReport {
        if document.header.exerciseID == ExerciseCatalog.bodyweightSquatID {
            var engine = SquatRepEngine()
            var suggestedReview = false
            for (idx, sample) in document.samples.enumerated() {
                let frame = sample.squatFrame ?? PoseFrame2D(
                    timestampMs: sample.offsetMs,
                    personCount: sample.valid ? 1 : 0,
                    left: nil,
                    right: nil
                )
                let update = engine.process(frame)
                if case .suggestReview = update {
                    suggestedReview = true
                }
                _ = idx
            }
            return SyntheticReplayReport(
                exerciseID: document.header.exerciseID,
                completedReps: engine.completedReps,
                triggeredCues: [],
                suggestedReview: suggestedReview,
                processedSamples: document.samples.count
            )
        }

        guard let kind = DumbbellRepEngine.Kind(rawValue: document.header.exerciseID) else {
            throw .unsupportedExerciseOrVersion(
                line: 1,
                exerciseID: document.header.exerciseID,
                ruleVersion: document.header.ruleVersion
            )
        }

        var engine = DumbbellRepEngine(kind: kind, workingSide: document.header.side)
        var cues: [CoachingCueID] = []
        var suggestedReview = false

        for sample in document.samples {
            let frame = sample.upperBodyFrame ?? UpperBodyPoseFrame2D(
                timestampMs: sample.offsetMs,
                personCount: sample.valid ? 1 : 0
            )
            let update = engine.process(frame)
            if let cue = update.cue {
                cues.append(cue.cueID)
            }
            if case .suggestReview = update.state {
                suggestedReview = true
            }
        }

        return SyntheticReplayReport(
            exerciseID: document.header.exerciseID,
            completedReps: engine.completedReps,
            triggeredCues: cues,
            suggestedReview: suggestedReview,
            processedSamples: document.samples.count
        )
    }
}
