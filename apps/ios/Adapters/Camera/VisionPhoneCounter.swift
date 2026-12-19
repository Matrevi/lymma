import Foundation
import TrainingCore
#if canImport(AVFoundation) && canImport(Vision)
import AVFoundation
import CoreVideo
import ImageIO
import Vision
#endif

/// 姿态帧输入流事件（支持测试替身与真实 AVFoundation + Vision 注入，兼容下肢深蹲与上肢哑铃）。
enum PoseStreamEvent: Sendable, Equatable {
    case frame(PoseFrame2D)
    case upperBodyFrame(UpperBodyPoseFrame2D)
    case interrupted(String)
    case failed(TrainingFailure)
}

protocol PoseFrameSource: Sendable {
    func start(frontCamera: Bool) async -> AsyncStream<PoseStreamEvent>
    func stop() async
}

/// 手机端相机与姿态计次适配器（C1 + P1 4 大哑铃动作统一调度）。
/// 负责权限边界、代号隔离（丢弃停止后的迟到帧）、状态机驱动、纠偏提示流及草稿冻结。
actor VisionPhoneCounter: PhoneEnhancedCounter {
    private enum ActiveEngine: Sendable {
        case squat(SquatRepEngine)
        case dumbbell(DumbbellRepEngine)

        var completedReps: Int {
            switch self {
            case .squat(let engine): return engine.completedReps
            case .dumbbell(let engine): return engine.completedReps
            }
        }

        var repSummaries: [RepEvaluationSummary] {
            switch self {
            case .squat(let engine): return engine.repSummaries
            case .dumbbell(let engine): return engine.repSummaries
            }
        }
    }

    private let source: any PoseFrameSource
    private let now: @Sendable () -> Date

    private var generation: UInt64 = 0
    private var activeEngine: ActiveEngine = .squat(SquatRepEngine())
    private var preferredWorkingSide: WorkingSide?
    private var userReportedDiscomfort = false
    private var linkedSessionID: UUID?
    private var latestWatchWristSample: (sample: WristPoseSample, receivedAt: Date)?
    private let maxWristSampleAgeSeconds: TimeInterval = 1.5
    private var activeExerciseID: String?
    private var activeExerciseVersion: Int = 1
    private var activeSetID: UUID?
    private var frozenDraft: SetDraft?
    private var continuation: AsyncStream<CounterState>.Continuation?
    private var cueContinuations: [UUID: AsyncStream<CoachingCue>.Continuation] = [:]
    private var feedTask: Task<Void, Never>?

    init(
        source: any PoseFrameSource,
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        self.source = source
        self.now = now
    }

    #if canImport(AVFoundation) && canImport(Vision)
    init(now: @escaping @Sendable () -> Date = { .now }) {
        self.source = AVFoundationVisionPoseSource()
        self.now = now
    }
    #endif

    /// 显式绑定或解绑已确认的跨端会话 ID（保持 `PhoneCounter` 协议零破坏兼容）。
    /// 绑定后新生成的草稿会携带该 `sessionID`，确认落盘时可自动生成给手表的同步事件。
    func bindSession(_ sessionID: UUID?) {
        linkedSessionID = sessionID
    }

    /// 注入来自 Apple Watch LiveLink 的最新腕部相对姿态摘要（超过 1.5 s 自动失效，避免陈旧样本误判）。
    func updateLiveWristSample(_ sample: WristPoseSample, receivedAt: Date? = nil) {
        latestWatchWristSample = (sample, receivedAt ?? now())
    }

    /// 清空已缓存的腕部姿态摘要（例如用户解绑手表或清除佩戴侧设置时）。
    func clearLiveWristSample() {
        latestWatchWristSample = nil
    }

    /// 设置工作侧（前后摄切换不改变此设置；切换工作侧时清除当前半次与旧校准）。
    func setWorkingSide(_ side: WorkingSide?) {
        preferredWorkingSide = side
        if case .dumbbell(let current) = activeEngine {
            var rebuilt = DumbbellRepEngine(kind: current.kind, workingSide: side ?? current.kind.defaultSide, config: current.config)
            rebuilt.setUserReportedDiscomfort(userReportedDiscomfort)
            activeEngine = .dumbbell(rebuilt)
        }
    }

    /// 标记或解除用户不适自评：不适时立即停止激励与纠偏提示（深蹲与哑铃统一生效）。
    func setUserReportedDiscomfort(_ discomfort: Bool) {
        userReportedDiscomfort = discomfort
        switch activeEngine {
        case .squat(var current):
            current.setUserReportedDiscomfort(discomfort)
            activeEngine = .squat(current)
        case .dumbbell(var current):
            current.setUserReportedDiscomfort(discomfort)
            activeEngine = .dumbbell(current)
        }
    }

    /// 订阅当前训练组的实时纠偏短提示流（可接 `SpeechCueSpeaker` 端侧离线播报）。
    func coachingCues() -> AsyncStream<CoachingCue> {
        let token = UUID()
        let (stream, cont) = AsyncStream<CoachingCue>.makeStream(bufferingPolicy: .bufferingNewest(4))
        cueContinuations[token] = cont
        cont.onTermination = { [weak self] _ in
            Task { await self?.removeCueSubscriber(token) }
        }
        return stream
    }

    /// 获取本组已完成且可评价的逐次复盘摘要（用于复盘展示与落盘）。
    func latestRepSummaries() -> [RepEvaluationSummary] {
        activeEngine.repSummaries
    }

    func start(exerciseID: String, frontCamera: Bool) async -> AsyncStream<CounterState> {
        await stopCurrentSession()

        generation &+= 1
        let currentGeneration = generation

        let (stream, newContinuation) = AsyncStream<CounterState>.makeStream(
            bufferingPolicy: .bufferingNewest(1)
        )

        guard let definition = ExerciseCatalog.definition(for: exerciseID),
              definition.supportsCameraCounter else {
            newContinuation.yield(.failed(.invalidInput))
            newContinuation.finish()
            return stream
        }

        if definition.id == ExerciseCatalog.bodyweightSquatID {
            var squatEngine = SquatRepEngine()
            squatEngine.setUserReportedDiscomfort(userReportedDiscomfort)
            activeEngine = .squat(squatEngine)
        } else if let dumbbellKind = DumbbellRepEngine.Kind(rawValue: definition.id) {
            var dumbbellEngine = DumbbellRepEngine(
                kind: dumbbellKind,
                workingSide: preferredWorkingSide ?? dumbbellKind.defaultSide
            )
            dumbbellEngine.setUserReportedDiscomfort(userReportedDiscomfort)
            activeEngine = .dumbbell(dumbbellEngine)
        } else {
            newContinuation.yield(.failed(.invalidInput))
            newContinuation.finish()
            return stream
        }

        activeExerciseID = definition.id
        activeExerciseVersion = definition.version
        activeSetID = UUID()
        frozenDraft = nil
        continuation = newContinuation

        // 订阅即先发送当前快照
        newContinuation.yield(.calibrating)

        let rawStream = await source.start(frontCamera: frontCamera)
        newContinuation.onTermination = { [weak self] _ in
            Task { await self?.handleStreamTerminated(generation: currentGeneration) }
        }

        feedTask = Task { [weak self] in
            for await event in rawStream {
                guard let self else { break }
                let keepGoing = await self.handle(event, generation: currentGeneration)
                if !keepGoing { break }
            }
            await self?.handleSourceEnded(generation: currentGeneration)
        }

        return stream
    }

    func finishSet() async {
        guard continuation != nil, let exerciseID = activeExerciseID else { return }
        let draft = makeOrReuseDraft(exerciseID: exerciseID)
        frozenDraft = draft
        continuation?.yield(.review(draft))
    }

    func resume(setID: UUID) async {
        guard let frozen = frozenDraft, frozen.setID == setID else { return }
        activeSetID = setID
        frozenDraft = nil
        switch activeEngine {
        case .squat(var engine):
            engine.resumeAfterReview()
            activeEngine = .squat(engine)
        case .dumbbell(var engine):
            engine.resumeAfterReview()
            activeEngine = .dumbbell(engine)
        }
        continuation?.yield(.calibrating)
    }

    func stop() async {
        await stopCurrentSession()
    }

    #if canImport(AVFoundation) && canImport(Vision)
    func currentPreviewSession() -> AVCaptureSession? {
        (source as? AVFoundationVisionPoseSource)?.activePreviewSession()
    }
    #endif

    private func handle(_ event: PoseStreamEvent, generation eventGeneration: UInt64) -> Bool {
        guard eventGeneration == generation, let continuation else { return false }

        switch event {
        case .failed(let failure):
            continuation.yield(.failed(failure))
            continuation.finish()
            self.continuation = nil
            return false

        case .interrupted(let reason):
            switch activeEngine {
            case .squat(var engine):
                engine.interrupt()
                activeEngine = .squat(engine)
            case .dumbbell(var engine):
                engine.interrupt()
                activeEngine = .dumbbell(engine)
            }
            continuation.yield(.paused(completed: activeEngine.completedReps, reason: reason))
            return true

        case .frame(let frame):
            guard frozenDraft == nil, case .squat(var engine) = activeEngine else { return true }
            let update = engine.process(frame)
            activeEngine = .squat(engine)
            if let cue = engine.latestCue {
                for subscriber in cueContinuations.values {
                    subscriber.yield(cue)
                }
            }
            emitStateUpdate(update, to: continuation)
            return true

        case .upperBodyFrame(let frame):
            guard frozenDraft == nil, case .dumbbell(var engine) = activeEngine else { return true }
            let enrichedFrame: UpperBodyPoseFrame2D
            if frame.wrist == nil, let liveWrist = freshWatchWristSample() {
                enrichedFrame = UpperBodyPoseFrame2D(
                    timestampMs: frame.timestampMs,
                    personCount: frame.personCount,
                    leftArm: frame.leftArm,
                    rightArm: frame.rightArm,
                    torso: frame.torso,
                    wrist: liveWrist,
                    benchElbowFlareDegrees: frame.benchElbowFlareDegrees
                )
            } else {
                enrichedFrame = frame
            }
            let update = engine.process(enrichedFrame)
            activeEngine = .dumbbell(engine)
            if let cue = update.cue {
                for subscriber in cueContinuations.values {
                    subscriber.yield(cue)
                }
            }
            emitStateUpdate(update.state, to: continuation)
            return true
        }
    }

    private func emitStateUpdate(_ update: RepEngineUpdate, to continuation: AsyncStream<CounterState>.Continuation) {
        switch update {
        case .calibrating:
            continuation.yield(.calibrating)
        case .counting(let reps):
            continuation.yield(.counting(reps))
        case .paused(let completed, let reason):
            continuation.yield(.paused(completed: completed, reason: reason))
        case .suggestReview:
            if let exerciseID = activeExerciseID {
                let draft = makeOrReuseDraft(exerciseID: exerciseID)
                frozenDraft = draft
                continuation.yield(.review(draft))
            }
        }
    }

    private func makeOrReuseDraft(exerciseID: String) -> SetDraft {
        let id = activeSetID ?? UUID()
        activeSetID = id
        return SetDraft(
            setID: id,
            sessionID: linkedSessionID,
            exerciseID: exerciseID,
            exerciseVersion: activeExerciseVersion,
            finishedAt: now(),
            detectedReps: activeEngine.completedReps
        )
    }

    private func removeCueSubscriber(_ token: UUID) {
        cueContinuations[token] = nil
    }

    private func freshWatchWristSample() -> WristPoseSample? {
        guard let cached = latestWatchWristSample else { return nil }
        let age = now().timeIntervalSince(cached.receivedAt)
        guard age >= 0, age <= maxWristSampleAgeSeconds else {
            return nil
        }
        return cached.sample
    }

    private func handleStreamTerminated(generation terminatedGeneration: UInt64) async {
        guard terminatedGeneration == generation else { return }
        await stopCurrentSession()
    }

    private func handleSourceEnded(generation endedGeneration: UInt64) {
        guard endedGeneration == generation else { return }
        continuation?.finish()
        continuation = nil
    }

    private func stopCurrentSession() async {
        generation &+= 1
        feedTask?.cancel()
        feedTask = nil
        continuation?.finish()
        continuation = nil
        frozenDraft = nil
        activeSetID = nil
        activeExerciseID = nil
        await source.stop()
    }
}

#if canImport(AVFoundation) && canImport(Vision)
/// 720p 串行相机采集 + Vision 2D 姿态提取（仅保留最新帧、>= 80 ms 推理节流）。
final class AVFoundationVisionPoseSource: NSObject, PoseFrameSource, @unchecked Sendable {
    private let queue = DispatchQueue(label: "org.lymma.camera.vision", qos: .userInitiated)
    private let minimumIntervalNs: UInt64 = 80_000_000 // 80 ms

    private let sessionLock = NSLock()
    private var session: AVCaptureSession?
    private var continuation: AsyncStream<PoseStreamEvent>.Continuation?

    func activePreviewSession() -> AVCaptureSession? {
        sessionLock.lock()
        defer { sessionLock.unlock() }
        return session
    }
    private var interruptionObservers: [NSObjectProtocol] = []
    private var startTimeNs: UInt64 = 0
    private var lastInferenceNs: UInt64 = 0
    private var isFrontCamera: Bool = false

    deinit {
        for observer in interruptionObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func start(frontCamera: Bool) async -> AsyncStream<PoseStreamEvent> {
        let (stream, cont) = AsyncStream<PoseStreamEvent>.makeStream(
            bufferingPolicy: .bufferingNewest(1)
        )

        let authorized = await ensureCameraAuthorization()
        guard authorized else {
            cont.yield(.failed(.denied))
            cont.finish()
            return stream
        }

        queue.async { [weak self] in
            self?.configureAndStart(frontCamera: frontCamera, continuation: cont)
        }
        return stream
    }

    func stop() async {
        await withCheckedContinuation { done in
            queue.async { [weak self] in
                self?.teardown()
                done.resume()
            }
        }
    }

    private func ensureCameraAuthorization() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .video)
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    private func configureAndStart(
        frontCamera: Bool,
        continuation: AsyncStream<PoseStreamEvent>.Continuation
    ) {
        teardown()
        self.continuation = continuation
        self.isFrontCamera = frontCamera
        self.startTimeNs = DispatchTime.now().uptimeNanoseconds
        self.lastInferenceNs = 0

        let position: AVCaptureDevice.Position = frontCamera ? .front : .back
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let input = try? AVCaptureDeviceInput(device: device) else {
            continuation.yield(.failed(.unavailable))
            continuation.finish()
            self.continuation = nil
            return
        }

        let captureSession = AVCaptureSession()
        captureSession.beginConfiguration()
        if captureSession.canSetSessionPreset(.hd1280x720) {
            captureSession.sessionPreset = .hd1280x720
        }
        guard captureSession.canAddInput(input) else {
            captureSession.commitConfiguration()
            continuation.yield(.failed(.unavailable))
            continuation.finish()
            self.continuation = nil
            return
        }
        captureSession.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
        ]
        output.setSampleBufferDelegate(self, queue: queue)
        guard captureSession.canAddOutput(output) else {
            captureSession.commitConfiguration()
            continuation.yield(.failed(.unavailable))
            continuation.finish()
            self.continuation = nil
            return
        }
        captureSession.addOutput(output)
        captureSession.commitConfiguration()

        sessionLock.lock()
        self.session = captureSession
        sessionLock.unlock()
        installInterruptionObservers(for: captureSession)
        captureSession.startRunning()
    }

    private func installInterruptionObservers(for captureSession: AVCaptureSession) {
        let center = NotificationCenter.default
        let interrupted = center.addObserver(
            forName: AVCaptureSession.wasInterruptedNotification,
            object: captureSession,
            queue: nil
        ) { [weak self] notification in
            let reason = Self.interruptionReasonIdentifier(from: notification)
            self?.queue.async { [weak self] in
                guard let self, let continuation = self.continuation else { return }
                self.lastInferenceNs = 0
                continuation.yield(.interrupted(reason))
            }
        }
        let resumed = center.addObserver(
            forName: AVCaptureSession.interruptionEndedNotification,
            object: captureSession,
            queue: nil
        ) { [weak self] _ in
            self?.queue.async { [weak self] in
                self?.lastInferenceNs = 0
            }
        }
        interruptionObservers = [interrupted, resumed]
    }

    private static func interruptionReasonIdentifier(from notification: Notification) -> String {
        #if os(iOS)
        if let raw = notification.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int,
           let reason = AVCaptureSession.InterruptionReason(rawValue: raw) {
            switch reason {
            case .sensitiveContentMitigationActivated:
                return "cameraInterrupted"
            case .videoDeviceNotAvailableInBackground:
                return "cameraBackgrounded"
            case .audioDeviceInUseByAnotherClient:
                return "audioDeviceInUse"
            case .videoDeviceInUseByAnotherClient:
                return "cameraInUseByAnotherClient"
            case .videoDeviceNotAvailableWithMultipleForegroundApps:
                return "cameraUnavailableMultitasking"
            case .videoDeviceNotAvailableDueToSystemPressure:
                return "cameraSystemPressure"
            @unknown default:
                return "cameraInterrupted"
            }
        }
        #endif
        return "cameraInterrupted"
    }

    private func teardown() {
        for observer in interruptionObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        interruptionObservers.removeAll()
        sessionLock.lock()
        let activeSession = session
        session = nil
        sessionLock.unlock()
        activeSession?.stopRunning()
        continuation?.finish()
        continuation = nil
    }
}

extension AVFoundationVisionPoseSource: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let continuation else { return }
        let nowNs = DispatchTime.now().uptimeNanoseconds
        if lastInferenceNs > 0 && nowNs &- lastInferenceNs < minimumIntervalNs {
            return
        }
        lastInferenceNs = nowNs

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let orientation: CGImagePropertyOrientation = isFrontCamera ? .leftMirrored : .right
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation, options: [:])
        let request = VNDetectHumanBodyPoseRequest()

        do {
            try handler.perform([request])
        } catch {
            return
        }

        let observations = request.results ?? []
        let elapsedMs = Int64((nowNs &- startTimeNs) / 1_000_000)

        var leftLeg: LegLandmarks2D?
        var rightLeg: LegLandmarks2D?
        var leftArm: ArmLandmarks2D?
        var rightArm: ArmLandmarks2D?
        var torso: TorsoLandmarks2D?
        if observations.count == 1, let body = observations.first,
           let points = try? body.recognizedPoints(.all) {
            leftLeg = Self.extractLeg(
                hip: points[.leftHip],
                knee: points[.leftKnee],
                ankle: points[.leftAnkle]
            )
            rightLeg = Self.extractLeg(
                hip: points[.rightHip],
                knee: points[.rightKnee],
                ankle: points[.rightAnkle]
            )
            leftArm = Self.extractArm(
                shoulder: points[.leftShoulder],
                elbow: points[.leftElbow],
                wrist: points[.leftWrist]
            )
            rightArm = Self.extractArm(
                shoulder: points[.rightShoulder],
                elbow: points[.rightElbow],
                wrist: points[.rightWrist]
            )
            torso = TorsoLandmarks2D(
                leftShoulder: Self.makePoint(points[.leftShoulder]),
                rightShoulder: Self.makePoint(points[.rightShoulder]),
                leftHip: Self.makePoint(points[.leftHip]),
                rightHip: Self.makePoint(points[.rightHip]),
                leftEar: Self.makePoint(points[.leftEar]),
                rightEar: Self.makePoint(points[.rightEar])
            )
        }

        let squatFrame = PoseFrame2D(
            timestampMs: elapsedMs,
            personCount: observations.count,
            left: leftLeg,
            right: rightLeg
        )
        let upperFrame = UpperBodyPoseFrame2D(
            timestampMs: elapsedMs,
            personCount: observations.count,
            leftArm: leftArm,
            rightArm: rightArm,
            torso: torso
        )
        continuation.yield(.frame(squatFrame))
        continuation.yield(.upperBodyFrame(upperFrame))
    }

    private static func makePoint(_ point: VNRecognizedPoint?) -> PosePoint2D? {
        guard let point else { return nil }
        return PosePoint2D(
            x: Double(point.location.x),
            y: Double(point.location.y),
            confidence: Double(point.confidence)
        )
    }

    private static func extractArm(
        shoulder: VNRecognizedPoint?,
        elbow: VNRecognizedPoint?,
        wrist: VNRecognizedPoint?
    ) -> ArmLandmarks2D? {
        guard let s = makePoint(shoulder), let e = makePoint(elbow), let w = makePoint(wrist) else {
            return nil
        }
        return ArmLandmarks2D(shoulder: s, elbow: e, wrist: w)
    }

    private static func extractLeg(
        hip: VNRecognizedPoint?,
        knee: VNRecognizedPoint?,
        ankle: VNRecognizedPoint?
    ) -> LegLandmarks2D? {
        guard let hip, let knee, let ankle else { return nil }
        return LegLandmarks2D(
            hip: PosePoint2D(x: Double(hip.location.x), y: Double(hip.location.y), confidence: Double(hip.confidence)),
            knee: PosePoint2D(x: Double(knee.location.x), y: Double(knee.location.y), confidence: Double(knee.confidence)),
            ankle: PosePoint2D(x: Double(ankle.location.x), y: Double(ankle.location.y), confidence: Double(ankle.confidence))
        )
    }
}
#endif
