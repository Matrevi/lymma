import AVFoundation
import SwiftUI
import TrainingCore

struct LiveCameraCoachView: View {
    let counter: VisionPhoneCounter
    let speaker: SpeechCueSpeaker?
    let journal: any PhoneJournal
    let watchNotice: String
    let didSave: (SavedSet) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var size
    @State var muted: Bool
    @State private var discomfort = false
    @State private var completedReps = 0
    @State private var exercise: Exercise?
    @State private var status = "请让全身入镜，完成一次动作"
    @State private var cueText: String?
    @State private var failure: String?
    @State private var preview: AVCaptureSession?
    @State private var review: ReviewRequest?
    @State private var resumeID: UUID?
    @State private var confirmExit = false
    @State private var saved = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let preview {
                LiveCameraPreviewLayer(session: preview).ignoresSafeArea()
            }
            LinearGradient(colors: [.black.opacity(0.76), .clear, .black.opacity(0.85)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            ViewThatFits(in: .vertical) {
                panel
                ScrollView { panel }
            }
        }
        .foregroundStyle(.white)
        .interactiveDismissDisabled(completedReps > 0)
        .confirmationDialog("退出后，当前这组不会保存。", isPresented: $confirmExit, titleVisibility: .visible) {
            Button("退出计次", role: .destructive) { dismiss() }
            Button("继续训练", role: .cancel) {}
        }
        .task { await observe() }
        .task {
            let cues = await counter.coachingCues()
            for await cue in cues {
                guard !Task.isCancelled, !discomfort, review == nil else { continue }
                cueText = cue.spokenText
                _ = await speaker?.present(cue)
            }
        }
        .onChange(of: phase) {
            Task { await counter.setBackgrounded(phase == .background) }
        }
        .onDisappear {
            Task {
                await counter.stop()
                await speaker?.stop()
            }
        }
        .sheet(item: $review, onDismiss: afterReview) { request in
            ReviewSheet(request: request, journal: journal, resume: { resumeID = request.draft.setID }) { item in
                saved = true
                didSave(item)
            }
        }
    }

    private var panel: some View {
        VStack(spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text(exercise?.title ?? "自动识别动作").font(.title2.bold())
                    Text("前置相机 · 仅在本机处理").font(.subheadline)
                }
                Spacer()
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
            Label(watchNotice, systemImage: "applewatch")
                .font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
            if let cueText {
                Text(cueText).font(.headline).foregroundStyle(Palette.ink)
                    .padding().frame(maxWidth: .infinity)
                    .background(Palette.sun, in: .rect(cornerRadius: 16))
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
            if failure == nil {
                Button("结束并核对") { Task { await counter.finishSet() } }
                    .buttonStyle(PrimaryAction()).disabled(completedReps == 0)
                    .accessibilityIdentifier("reviewCameraSet")
            }
            let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
            layout {
                Button("退出计次") {
                    if completedReps > 0 { confirmExit = true } else { dismiss() }
                }.frame(minHeight: 44)
                Spacer(minLength: 0)
                if failure == nil {
                    Button(discomfort ? "恢复纠偏" : "略感不适，暂停纠偏") {
                        discomfort.toggle()
                        if discomfort { cueText = nil }
                        Task {
                            await counter.setUserReportedDiscomfort(discomfort)
                            await speaker?.setUserReportedDiscomfort(discomfort)
                        }
                    }.frame(minHeight: 44)
                }
            }
        }
        .padding(22)
    }

    private func observe() async {
        await speaker?.setMuted(muted)
        await speaker?.setUserReportedDiscomfort(false)
        await counter.setUserReportedDiscomfort(false)
        let stream = await counter.startAutomatic()
        let source = await counter.previewSource()
        for await state in stream {
            guard !Task.isCancelled else { return }
            if preview == nil { preview = source?.activePreviewSession() }
            switch state {
            case .calibrating:
                status = "请让全身入镜，完成一次动作"
            case .counting(let count):
                if exercise == nil { exercise = await recognizedExercise() }
                completedReps = count
                saved = false
                status = "正在计次"
            case .paused(let count, let reason):
                completedReps = count
                cueText = nil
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
                cueText = nil
                await speaker?.stop()
            case .failed(let error):
                failure = error == .denied ? "请在系统设置中允许使用相机，手表可独立训练。"
                    : "相机暂不可用，请稍后重试。手表可独立训练。"
            }
        }
    }

    private func recognizedExercise() async -> Exercise? {
        guard let id = await counter.recognizedExerciseID else { return nil }
        return Exercise.allCases.first { $0.cameraExerciseID == id }
    }

    private func afterReview() {
        if let resumeID {
            self.resumeID = nil
            Task { await counter.resume(setID: resumeID) }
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
