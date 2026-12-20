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
    // 同一画面的上下肢一次投递，最新帧缓冲不会丢掉其中一半。
    case pose(PoseFrame2D, UpperBodyPoseFrame2D)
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
    private let source: any PoseFrameSource
    private let now: @Sendable () -> Date

    private var generation: UInt64 = 0
    private var backgrounded = false
    private var engine = AutomaticRepEngine()
    var recognizedExerciseID: String? { engine.exerciseID }
    private var userReportedDiscomfort = false
    private var coachingPausedInSet = false
    private var linkedSessionID: UUID?
    private var latestWatchWristSample: (sample: WristPoseSample, receivedAt: Date)?
    private let maxWristSampleAgeSeconds: TimeInterval = 1.5
    private var activeSetID: UUID?
    private var frozenDraft: SetDraft?
    private var pendingWorkoutEnd: Date?
    private var continuation: AsyncStream<CounterState>.Continuation?
    private var cueContinuations: [UUID: AsyncStream<CoachingCue>.Continuation] = [:]
    private var overlayContinuations: [UUID: AsyncStream<PoseOverlaySnapshot2D>.Continuation] = [:]
    private var latestOverlay: PoseOverlaySnapshot2D = .empty()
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

    func setUserReportedDiscomfort(_ discomfort: Bool) {
        userReportedDiscomfort = discomfort
        if discomfort {
            coachingPausedInSet = true
        }
        engine.setUserReportedDiscomfort(discomfort)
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

    /// 订阅实时 2D 关节点骨架叠加快照（仅驻留内存渲染，不落盘、不上传）。
    func poseOverlays() -> AsyncStream<PoseOverlaySnapshot2D> {
        let token = UUID()
        let (stream, cont) = AsyncStream<PoseOverlaySnapshot2D>.makeStream(bufferingPolicy: .bufferingNewest(1))
        overlayContinuations[token] = cont
        cont.yield(latestOverlay)
        cont.onTermination = { [weak self] _ in
            Task { await self?.removeOverlaySubscriber(token) }
        }
        return stream
    }

    /// 获取本组已完成且可评价的逐次复盘摘要（用于复盘展示与落盘）。
    func latestRepSummaries() -> [RepEvaluationSummary] {
        engine.repSummaries
    }

    func startAutomatic() async -> AsyncStream<CounterState> {
        await stopCurrentSession()
        let (stream, newContinuation) = AsyncStream<CounterState>.makeStream(bufferingPolicy: .bufferingNewest(1))
        guard !Task.isCancelled else {
            newContinuation.finish()
            return stream
        }
        generation &+= 1
        let currentGeneration = generation
        resetSet()
        continuation = newContinuation

        // 订阅即先发送当前快照
        newContinuation.yield(.calibrating)

        let rawStream = await source.start(frontCamera: true)
        guard generation == currentGeneration, !Task.isCancelled else {
            if generation == currentGeneration { await stopCurrentSession() }
            return stream
        }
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

    private func resetSet() {
        engine = AutomaticRepEngine()
        coachingPausedInSet = userReportedDiscomfort
        engine.setUserReportedDiscomfort(userReportedDiscomfort)
        activeSetID = UUID()
        frozenDraft = nil
        emitOverlay(.empty(imageAspectRatio: currentImageAspectRatio()))
    }

    func nextSet() {
        guard frozenDraft != nil, let continuation else { return }
        resetSet()
        continuation.yield(.calibrating)
    }

    func setBackgrounded(_ value: Bool) {
        backgrounded = value
        guard value, frozenDraft == nil else { return }
        engine.interrupt()
        emitOverlay(.empty(imageAspectRatio: currentImageAspectRatio()))
        continuation?.yield(.paused(completed: engine.completedReps, reason: "trackingLost"))
    }

    func finishSet() {
        guard let continuation, frozenDraft == nil, let draft = freezeCurrentSet() else { return }
        continuation.yield(.review(draft))
    }

    /// 从最终确认起暂停计次，不把等待手表回应时的新动作混入末组。
    func beginWorkoutEnd(at time: Date) {
        pendingWorkoutEnd = time
    }

    func cancelWorkoutEnd(at time: Date) {
        guard pendingWorkoutEnd == time else { return }
        pendingWorkoutEnd = nil
        if frozenDraft == nil { engine.interrupt() }
    }

    /// 在同一 actor 中核对最后一帧计数，避免界面还没收到首个计次时被当成空组关闭。
    func finishWorkout() async -> SetDraft? {
        if let draft = frozenDraft ?? freezeCurrentSet() {
            pendingWorkoutEnd = nil
            return draft
        }
        await stopCurrentSession()
        return nil
    }

    private func freezeCurrentSet() -> SetDraft? {
        guard let exerciseID = engine.exerciseID,
              let definition = ExerciseCatalog.definition(for: exerciseID),
              let setID = activeSetID, engine.completedReps > 0 else { return nil }
        emitOverlay(.empty(imageAspectRatio: currentImageAspectRatio()))
        let draft = SetDraft(setID: setID, sessionID: linkedSessionID, exerciseID: exerciseID,
                             exerciseVersion: definition.version, finishedAt: pendingWorkoutEnd ?? now(), detectedReps: engine.completedReps,
                             cameraReview: coachingPausedInSet ? nil : makeCleanCameraReview())
        frozenDraft = draft
        return draft
    }

    private func makeCleanCameraReview() -> CameraSetReview? {
        let summaries = engine.repSummaries.map {
            RepEvaluationSummary(
                repIndex: $0.repIndex,
                startMs: $0.startMs,
                peakMs: $0.peakMs,
                endMs: $0.endMs,
                concentricMs: $0.concentricMs,
                eccentricMs: $0.eccentricMs,
                triggeredCues: [],
                concentricVelocityMPS: $0.concentricVelocityMPS
            )
        }
        return CameraSetReview(summaries)
    }

    func resume(setID: UUID) {
        guard frozenDraft?.setID == setID else { return }
        frozenDraft = nil
        engine.resumeAfterReview()
        continuation?.yield(.calibrating)
    }

    func stop() async {
        await stopCurrentSession()
    }

    #if canImport(AVFoundation) && canImport(Vision)
    func previewSource() -> AVFoundationVisionPoseSource? {
        source as? AVFoundationVisionPoseSource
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
            guard frozenDraft == nil else { return true }
            engine.interrupt()
            emitOverlay(.empty(imageAspectRatio: currentImageAspectRatio()))
            continuation.yield(.paused(completed: engine.completedReps, reason: reason))
            return true

        case .pose(let legs, let frame):
            guard !backgrounded, frozenDraft == nil, pendingWorkoutEnd == nil else { return true }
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
            let update = engine.process(legs: legs, upper: enrichedFrame)
            // 仅做 2D 骨架节点检测，不输出实时错误纠偏提示，也不把关节点标为注意/预警色。
            let overlay = PoseOverlaySnapshot2D.from(
                legs: legs,
                upper: enrichedFrame,
                activeCue: nil,
                imageAspectRatio: currentImageAspectRatio()
            )
            emitOverlay(overlay)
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
            finishSet()
        }
    }

    private func removeCueSubscriber(_ token: UUID) {
        cueContinuations[token] = nil
    }

    private func removeOverlaySubscriber(_ token: UUID) {
        overlayContinuations[token] = nil
    }

    private func emitOverlay(_ snapshot: PoseOverlaySnapshot2D) {
        latestOverlay = snapshot
        for subscriber in overlayContinuations.values {
            subscriber.yield(snapshot)
        }
    }

    private func currentImageAspectRatio() -> Double {
        #if canImport(AVFoundation) && canImport(Vision)
        if let visionSource = source as? AVFoundationVisionPoseSource {
            return visionSource.currentOrientedAspectRatio()
        }
        #endif
        return PoseOverlaySnapshot2D.defaultPortraitAspectRatio
    }

    func freshWatchWristSample() -> WristPoseSample? {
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
        pendingWorkoutEnd = nil
        backgrounded = false
        engine = AutomaticRepEngine()
        emitOverlay(.empty(imageAspectRatio: currentImageAspectRatio()))
        await source.stop()
    }
}

#if canImport(AVFoundation) && canImport(Vision)
/// 720p 串行相机采集 + Vision 2D 姿态提取（仅保留最新帧、>= 80 ms 推理节流）。
final class AVFoundationVisionPoseSource: NSObject, PoseFrameSource, @unchecked Sendable {
    private let queue = DispatchQueue(label: "org.lymma.camera.vision", qos: .userInitiated)
    private let minimumIntervalNs: UInt64 = 80_000_000 // 80 ms

    private let sessionLock = NSLock()
    private var requestID = UUID()
    private var session: AVCaptureSession?
    private var orientedAspectRatio: Double = PoseOverlaySnapshot2D.defaultPortraitAspectRatio
    private var continuation: AsyncStream<PoseStreamEvent>.Continuation?

    @MainActor func activePreviewSession() -> AVCaptureSession? {
        sessionLock.lock()
        defer { sessionLock.unlock() }
        return session
    }

    func currentOrientedAspectRatio() -> Double {
        sessionLock.withLock { orientedAspectRatio }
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

        let id = UUID()
        sessionLock.withLock { requestID = id }
        let authorized = await ensureCameraAuthorization()
        guard authorized else {
            cont.yield(.failed(.denied))
            cont.finish()
            return stream
        }

        queue.async { [weak self] in
            // 等待系统授权时可能已退出面板或已切换账号。
            guard let self, self.sessionLock.withLock({ self.requestID == id }) else {
                cont.finish()
                return
            }
            self.configureAndStart(frontCamera: frontCamera, continuation: cont)
        }
        return stream
    }

    func stop() async {
        sessionLock.withLock { requestID = UUID() }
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
        let rawWidth = CVPixelBufferGetWidth(pixelBuffer)
        let rawHeight = CVPixelBufferGetHeight(pixelBuffer)
        if rawWidth > 0 && rawHeight > 0 {
            let rotatedAspect = Double(rawHeight) / Double(rawWidth)
            sessionLock.withLock { orientedAspectRatio = rotatedAspect }
        }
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
        continuation.yield(.pose(squatFrame, upperFrame))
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
