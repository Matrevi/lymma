import AVFoundation
import SwiftUI
import TrainingCore

struct LiveCameraCoachView: View {
    let counter: VisionPhoneCounter
    let speaker: SpeechCueSpeaker?
    let journal: any PhoneJournal
    let watchNotice: String
    let didSave: (SavedSet) -> Void
    let ending: PhoneWorkoutEnding
    let bridge: (any PhoneWatchBridge)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var size
    @State var muted: Bool
    @State private var discomfort = false
    @State private var completedReps = 0
    @State private var exercise: Exercise?
    @State private var status = "请让全身入镜，完成一次动作"
    @State private var feedbackText: String?
    @State private var feedbackGeneration: UInt64 = 0
    @State private var feedbackClearTask: Task<Void, Never>?
    @State private var overlay: PoseOverlaySnapshot2D = .empty()
    @State private var showSkeleton = true
    @State private var failure: String?
    @State private var preview: AVCaptureSession?
    @State private var review: ReviewRequest?
    @State private var confirmingEnd = false
    @State private var resumeID: UUID?
    @State private var endingAfterReview = false
    @State private var saved = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let preview {
                LiveCameraPreviewLayer(session: preview).ignoresSafeArea()
            }
            if showSkeleton, !overlay.joints.isEmpty {
                PoseSkeletonOverlayView(snapshot: overlay)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            LinearGradient(colors: [.black.opacity(0.76), .clear, .black.opacity(0.85)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 16) {
                ViewThatFits(in: .vertical) {
                    panel
                    ScrollView { panel }
                }
                // 计数和提示换行时，退出位置与确认框保持稳定。
                controls
            }
            .padding(22)
        }
        .foregroundStyle(.white)
        .interactiveDismissDisabled()
        .task { await observe() }
        .task {
            let overlays = await counter.poseOverlays()
            for await snapshot in overlays {
                guard !Task.isCancelled else { break }
                overlay = snapshot
            }
        }
        .onChange(of: phase) {
            Task { await counter.setBackgrounded(phase == .background) }
        }
        .onDisappear {
            clearFeedback()
            Task {
                await counter.stop()
                await speaker?.stop()
            }
        }
        .sheet(item: presentedReview, onDismiss: afterReview) { request in
            ReviewSheet(request: request, journal: journal, lastSet: endingAfterReview,
                        resume: endingAfterReview ? nil : { resumeID = request.draft.setID },
                        endWorkout: endingAfterReview ? nil : CameraWorkoutEndButton(
                            ending: ending, bridge: bridge, camera: counter, finishCamera: finishCamera
                        )) { item in
                saved = true
                didSave(item)
            }
        }
    }

    // 确认期间自动核对可能已经冻结末组。保留同一份草稿，等用户作出选择再展示。
    private var presentedReview: Binding<ReviewRequest?> {
        Binding(get: { confirmingEnd ? nil : review }, set: { review = $0 })
    }

    private var panel: some View {
        VStack(spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text(exercise?.title ?? "自动识别动作").font(.title2.bold())
                    Text("前置相机 · 仅在本机处理").font(.subheadline)
                }
                Spacer()
                HStack(spacing: 10) {
                    Button {
                        showSkeleton.toggle()
                    } label: {
                        Image(systemName: showSkeleton ? "figure.stand" : "eye.slash")
                            .frame(width: 44, height: 44)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .accessibilityLabel(showSkeleton ? "隐藏 2D 骨架" : "显示 2D 骨架")
                    .accessibilityIdentifier("toggleSkeletonOverlay")

                    Button {
                        muted.toggle()
                        Task { await speaker?.setMuted(muted) }
                    } label: {
                        Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .frame(width: 44, height: 44)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .accessibilityLabel(muted ? "取消静音" : "静音")
                }
            }
            Label(ending.notice ?? watchNotice, systemImage: "applewatch")
                .font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
            if failure == nil {
                overlayStatusBadge
            }
            if let feedbackText {
                Label(feedbackText, systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(Color(red: 0.16, green: 0.68, blue: 0.36), in: .rect(cornerRadius: 16))
                    .accessibilityIdentifier("liveCameraCue")
            }
            Spacer(minLength: 16)
            if saved {
                Label("已保存，下一组将自动识别", systemImage: "checkmark.circle.fill")
                    .font(.headline).accessibilityIdentifier("cameraSaved")
            }
            if completedReps > 0 {
                Text("\(completedReps) 次")
                    .font(.system(size: 70, weight: .bold, design: .rounded))
                    .monospacedDigit().foregroundStyle(Palette.sun)
            }
            Text(failure ?? status).font(.headline).multilineTextAlignment(.center)
            if failure == nil && completedReps > 0 {
                Button("核对本组") { Task { await counter.finishSet() } }
                    .buttonStyle(PrimaryAction()).disabled(ending.busy)
                    .accessibilityIdentifier("reviewCameraSet")
            }
        }
    }

    private var controls: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
        return layout {
            CameraWorkoutEndButton(ending: ending, bridge: bridge, camera: counter, finishCamera: finishCamera,
                                   onConfirmationChange: { confirmingEnd = $0 })
                .disabled(endingAfterReview)
            if !size.isAccessibilitySize { Spacer(minLength: 0) }
            if failure == nil {
                Button(discomfort ? "恢复提示" : "略感不适，暂停提示") {
                    discomfort.toggle()
                    if discomfort { clearFeedback() }
                    Task {
                        await counter.setUserReportedDiscomfort(discomfort)
                        await speaker?.setUserReportedDiscomfort(discomfort)
                    }
                }.frame(minHeight: 44)
            }
        }
    }

    private var overlayStatusBadge: some View {
        let icon: String
        let text: String
        let tint: Color
        if !showSkeleton {
            icon = "eye.slash"
            text = "2D 骨架已隐藏（仍在检测）"
            tint = .white.opacity(0.75)
        } else if overlay.observedJointCount > 0 {
            icon = "checkmark.circle.fill"
            text = "2D 骨架已锁定 · \(overlay.observedJointCount)/\(PoseOverlaySnapshot2D.totalTrackedJoints) 关节"
            tint = Color(red: 0.25, green: 0.86, blue: 0.46)
        } else {
            icon = "figure.stand"
            text = "2D 骨架等待入镜"
            tint = .white.opacity(0.75)
        }
        return Label(text, systemImage: icon)
            .font(.caption.weight(.medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.55), in: Capsule())
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("poseOverlayStatus")
    }

    private func showFormCorrect() {
        guard !discomfort, review == nil else { return }
        feedbackText = "姿势正确"
        feedbackGeneration &+= 1
        let currentGen = feedbackGeneration
        feedbackClearTask?.cancel()
        feedbackClearTask = Task {
            try? await Task.sleep(for: .milliseconds(2_500))
            guard !Task.isCancelled, feedbackGeneration == currentGen else { return }
            feedbackText = nil
        }
        Task { _ = await speaker?.announce("姿势正确") }
    }

    private func clearFeedback() {
        feedbackGeneration &+= 1
        feedbackClearTask?.cancel()
        feedbackClearTask = nil
        feedbackText = nil
    }

    private func observe() async {
        await speaker?.setMuted(muted)
        await speaker?.setUserReportedDiscomfort(false)
        await counter.setUserReportedDiscomfort(false)
        let stream = await counter.startAutomatic()
        let source = await counter.previewSource()
        let previewBindTask = Task {
            for _ in 0..<15 {
                if Task.isCancelled { return }
                if let active = source?.activePreviewSession() {
                    preview = active
                    return
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        defer { previewBindTask.cancel() }
        for await state in stream {
            guard !Task.isCancelled else { return }
            if preview == nil { preview = source?.activePreviewSession() }
            switch state {
            case .calibrating:
                status = "请让全身入镜，完成一次动作"
            case .counting(let count):
                if exercise == nil { exercise = await recognizedExercise() }
                let didCompleteRep = count > completedReps
                completedReps = count
                saved = false
                status = "正在计次"
                if didCompleteRep {
                    showFormCorrect()
                }
            case .paused(let count, let reason):
                completedReps = count
                clearFeedback()
                status = switch reason {
                case "multiplePeople": "已暂停，请保持单人入镜"
                case "noPerson": "请站到镜头前"
                case "lowConfidence": "请保持关节清晰可见"
                default: "计次已暂停，请重新站稳"
                }
            case .review(let draft):
                guard let match = Exercise.allCases.first(where: { $0.cameraExerciseID == draft.exerciseID }) else {
                    failure = "未识别出动作，请重新开始。"
                    continue
                }
                review = ReviewRequest(exercise: match, draft: draft)
                clearFeedback()
                await speaker?.stop()
            case .failed(let error):
                clearFeedback()
                failure = error == .denied ? "请在系统设置中允许使用相机，手表可独立训练。"
                    : "相机暂不可用，请稍后重试。手表可独立训练。"
            }
        }
    }

    private func recognizedExercise() async -> Exercise? {
        guard let id = await counter.recognizedExerciseID else { return nil }
        return Exercise.allCases.first { $0.cameraExerciseID == id }
    }

    private func finishCamera() async {
        endingAfterReview = true
        clearFeedback()
        // 核对页已经拿到冻结草稿，保留用户修改的次数，保存或放弃后直接退出。
        guard review == nil else { return }
        await speaker?.stop()
        guard let draft = await counter.finishWorkout() else {
            dismiss()
            return
        }
        guard review == nil else { return }
        guard let match = Exercise.allCases.first(where: { $0.cameraExerciseID == draft.exerciseID }) else {
            endingAfterReview = false
            failure = "未能读取最后一组，请核对计次。"
            return
        }
        review = ReviewRequest(exercise: match, draft: draft)
    }

    private func afterReview() {
        if let resumeID {
            self.resumeID = nil
            endingAfterReview = false
            Task { await counter.resume(setID: resumeID) }
        } else if endingAfterReview {
            dismiss()
        } else {
            completedReps = 0
            exercise = nil
            Task { await counter.nextSet() }
        }
    }
}

private struct LiveCameraPreviewLayer: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewHostView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewHostView {
        let view = PreviewHostView()
        view.previewLayer.videoGravity = .resizeAspectFill
        view.previewLayer.session = session
        return view
    }

    func updateUIView(_ uiView: PreviewHostView, context: Context) {
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
        }
    }
}

/// 纯 2D 关节点与骨骼连线叠加层（绿：已观测，灰：低置信度/遮挡）。
private struct PoseSkeletonOverlayView: View {
    let snapshot: PoseOverlaySnapshot2D

    private static let observedColor = Color(red: 0.22, green: 0.85, blue: 0.45)
    private static let unknownColor = Color(white: 0.72, opacity: 0.65)

    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            let byKind = snapshot.jointsByKind()
            var projected: [PoseJointKind2D: CGPoint] = [:]
            projected.reserveCapacity(byKind.count)
            for (kind, joint) in byKind {
                let point = PoseOverlaySnapshot2D.project(
                    normalizedX: joint.x,
                    normalizedY: joint.y,
                    imageAspectRatio: snapshot.imageAspectRatio,
                    containerWidth: size.width,
                    containerHeight: size.height
                )
                projected[kind] = CGPoint(x: point.x, y: point.y)
            }

            for bone in PoseBoneConnection2D.standardSkeleton {
                guard let startJoint = byKind[bone.from],
                      let endJoint = byKind[bone.to],
                      let startPoint = projected[bone.from],
                      let endPoint = projected[bone.to] else { continue }
                var path = Path()
                path.move(to: startPoint)
                path.addLine(to: endPoint)

                if startJoint.status == .unknown || endJoint.status == .unknown {
                    context.stroke(
                        path,
                        with: .color(Self.unknownColor),
                        style: StrokeStyle(lineWidth: 2.0, lineCap: .round, dash: [5, 5])
                    )
                } else {
                    context.stroke(
                        path,
                        with: .color(Self.observedColor.opacity(0.85)),
                        style: StrokeStyle(lineWidth: 3.0, lineCap: .round)
                    )
                }
            }

            for joint in snapshot.joints {
                guard let center = projected[joint.kind] else { continue }
                if joint.status == .unknown {
                    let rect = CGRect(x: center.x - 3.5, y: center.y - 3.5, width: 7, height: 7)
                    context.fill(Path(ellipseIn: rect), with: .color(Self.unknownColor))
                } else {
                    let outerRect = CGRect(x: center.x - 6, y: center.y - 6, width: 12, height: 12)
                    context.fill(Path(ellipseIn: outerRect), with: .color(.black.opacity(0.6)))
                    let innerRect = CGRect(x: center.x - 4.2, y: center.y - 4.2, width: 8.4, height: 8.4)
                    context.fill(Path(ellipseIn: innerRect), with: .color(Self.observedColor))
                }
            }
        }
    }
}
