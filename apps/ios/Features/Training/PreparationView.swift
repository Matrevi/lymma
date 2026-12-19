import AVFoundation
import SwiftUI
import TrainingCore

struct PreparationView: View {
    let entry: PlanEntry
    let start: (Exercise) -> Void
    @Environment(FrontendSession.self) private var session
    @Environment(\.phoneRuntime) private var runtime
    @Environment(\.dynamicTypeSize) private var size
    @State private var demo = false
    @State var front = false

    private var canRunLiveCamera: Bool {
        runtime != nil && entry.exercise.cameraExerciseID != nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ExercisePhoto(exercise: entry.exercise).aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: 350)
                    .clipShape(.rect(cornerRadius: 20))
                    .frame(maxWidth: .infinity)
                Text(entry.exercise.title).font(.largeTitle.bold())
                Text("\(entry.sets) 组 × \(entry.reps) 次 · \(entry.exercise.region)")
                    .foregroundStyle(Palette.muted)
                Divider()
                Picker("演示机位", selection: $front) {
                    Text("前置").tag(true)
                    Text("后置").tag(false)
                }.adaptiveSegments(size)
                Button(canRunLiveCamera ? "开始相机计次与纠偏" : "预览相机计次") { demo = true }
                    .buttonStyle(PrimaryAction())
                    .accessibilityIdentifier("previewCamera")
                HStack {
                    Button("手动记录") { start(entry.exercise) }
                    Spacer()
                    if session.cart.entries.contains(where: { $0.exercise == entry.exercise }) {
                        NavigationLink("查看计划车", value: PhoneRoute.cart)
                    } else {
                        Button("加入计划车") { session.cart.entries.append(entry) }
                    }
                }.frame(minHeight: 44)
                DemoNotice(text: entry.exercise.journalID == nil
                    ? "预览不会打开相机或写入日记。"
                    : "相机仅供预览。手动记录可保存到本机。")
                Text("动作要点").font(.title2.bold())
                ForEach(Array(entry.exercise.cues.enumerated()), id: \.offset) { index, text in
                    Label(text, systemImage: "\(index + 1).circle")
                }
            }.padding(20)
        }
        .navigationTitle("动作准备")
        .fullScreenCover(isPresented: $demo) {
            if let runtime, let exerciseID = entry.exercise.cameraExerciseID {
                LiveCameraCoachView(
                    exercise: entry.exercise,
                    exerciseID: exerciseID,
                    front: front,
                    muted: session.preferences.startMuted,
                    runtime: runtime
                )
            } else {
                CameraPreview(exercise: entry.exercise, front: front, muted: session.preferences.startMuted)
            }
        }
    }
}

/// 仅呈现静态合成状态，不能调用 PhoneJournal。
private struct CameraPreview: View {
    let exercise: Exercise
    let front: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var state = Phase.counting
    @Environment(\.dynamicTypeSize) private var size
    @State var muted = false
    @State private var review = false
    @State private var input = "7"

    private enum Phase { case counting, paused, pending, resumed }
    private var completed: Int { state == .pending || state == .resumed ? 7 : 6 }

    private var cameraAndCount: some View {
        let layout = size.isAccessibilitySize
            ? AnyLayout(HStackLayout(spacing: 12))
            : AnyLayout(VStackLayout(spacing: 14))
        return layout {
            ExercisePhoto(exercise: exercise).aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: size.isAccessibilitySize ? 156 : 340)
                .scaleEffect(x: front ? -1 : 1, y: 1)
                .clipShape(.rect(cornerRadius: 24))
                .overlay(alignment: .topTrailing) {
                    Button { muted.toggle() } label: {
                        Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                            .frame(width: 44, height: 44)
                            .actionSurface(in: Circle(), interactive: true, overPhoto: true)
                    }
                    .buttonStyle(.plain)
                    .environment(\.colorScheme, .dark)
                    .accessibilityLabel(muted ? "取消静音" : "静音")
                    .accessibilityIdentifier("previewMute")
                    .padding(12)
                }
            HStack(alignment: .firstTextBaseline) {
                Text("\(completed)")
                    .font(.system(size: 112, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(Palette.sun)
                Text("次").font(.title2.bold())
            }.accessibilityElement(children: .combine)
            .accessibilityLabel("\(exercise.title)，第 1 组，已完成 \(completed) 次")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 14) {
                    HStack {
                        Text(exercise.title).font(.title.bold())
                        Text("第 1 组")
                        Spacer()
                    }
                    Text(front ? "预览 · 前置" : "预览 · 后置").font(.subheadline)
                    cameraAndCount
                    Group {
                        switch state {
                        case .counting, .resumed: Text("正在计次")
                        case .paused:
                            Label("已暂停计数，画面中有多人", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(Color(red: 1, green: 0.67, blue: 0.4))
                        case .pending: Text("待核对 · 已停顿 5 秒")
                        }
                    }.font(.headline).multilineTextAlignment(.center)
                    Button {
                        switch state {
                        case .counting: state = .paused
                        case .paused: state = .pending
                        case .pending: state = .resumed
                        case .resumed: state = .counting
                        }
                    } label: {
                        Group {
                            switch state {
                            case .counting: Text("模拟多人入镜")
                            case .paused: Text("模拟恢复并完成第 7 次")
                            case .pending: Text("继续本组")
                            case .resumed: Text("重新演示")
                            }
                        }.frame(minHeight: 44)
                    }
                }
            }
            let actions = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
            actions {
                Button { dismiss() } label: {
                    Text("退出").frame(minWidth: 44, minHeight: 52)
                        .padding(.horizontal, 12)
                        .actionSurface(interactive: true)
                }
                .buttonStyle(.plain)
                .environment(\.colorScheme, .dark)
                Button("结束并核对") {
                    input = String(completed)
                    review = true
                }.buttonStyle(PrimaryAction())
            }.padding(.vertical, 12)
        }
        .padding(.horizontal, 20)
        .foregroundStyle(.white).tint(.white).background(Palette.ink.ignoresSafeArea())
        .sheet(isPresented: $review) {
            NavigationStack {
                ScrollView {
                    VStack(spacing: 22) {
                        Text("\(exercise.title) · 相机识别 \(completed) 次")
                        Text("实际完成次数").font(.headline)
                        RepInput(input: $input)
                        DemoNotice(text: "本次核对不会写入日记。")
                        Button("结束演示") { dismiss() }.buttonStyle(PrimaryAction())
                    }.padding(20)
                }
                .navigationTitle("核对次数").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("返回") { review = false } }
            }.tint(.primary)
        }
    }
}

/// 真机实时视频计次与姿势纠正界面（接入 `VisionPhoneCounter` + `SpeechCueSpeaker` + `LocalJournal`）。
private struct LiveCameraCoachView: View {
    let exercise: Exercise
    let exerciseID: String
    let front: Bool
    let runtime: PhoneWatchRuntime

    @Environment(\.dismiss) private var dismiss
    @State private var muted: Bool
    @State private var discomfort = false
    @State private var completedReps = 0
    @State private var statusText = "正在校准站姿…"
    @State private var activeCueText: String?
    @State private var failureMessage: String?
    @State private var previewSession: AVCaptureSession?
    @State private var reviewRequest: ReviewRequest?

    init(exercise: Exercise, exerciseID: String, front: Bool, muted: Bool, runtime: PhoneWatchRuntime) {
        self.exercise = exercise
        self.exerciseID = exerciseID
        self.front = front
        self.runtime = runtime
        _muted = State(initialValue: muted)
    }

    var body: some View {
        ZStack {
            if let previewSession {
                LiveCameraPreviewLayer(session: previewSession)
                    .ignoresSafeArea()
            } else {
                Palette.ink.ignoresSafeArea()
            }

            LinearGradient(
                colors: [.black.opacity(0.65), .clear, .black.opacity(0.75)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(exercise.title).font(.title2.bold())
                        Text(front ? "前置摄像头 · 实时姿态纠偏" : "后置摄像头 · 实时姿态纠偏")
                            .font(.caption).foregroundStyle(.white.opacity(0.8))
                    }
                    Spacer()
                    Button {
                        muted.toggle()
                        Task { await runtime.speaker.setMuted(muted) }
                    } label: {
                        Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .frame(width: 44, height: 44)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .accessibilityLabel(muted ? "取消静音" : "静音")
                }

                if let activeCueText {
                    Label(activeCueText, systemImage: "figure.strengthtraining.traditional")
                        .font(.headline)
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.sun, in: .rect(cornerRadius: 16))
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .accessibilityIdentifier("liveCameraCue")
                }

                Spacer()

                VStack(spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(completedReps)")
                            .font(.system(size: 108, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Palette.sun)
                        Text("次").font(.title2.bold())
                    }
                    Text(failureMessage ?? statusText)
                        .font(.headline)
                        .foregroundStyle(failureMessage == nil ? .white : Color(red: 1, green: 0.67, blue: 0.4))
                        .multilineTextAlignment(.center)
                }

                HStack(spacing: 12) {
                    Button {
                        Task {
                            await runtime.counter.stop()
                            await runtime.speaker.stop()
                            dismiss()
                        }
                    } label: {
                        Text("退出").frame(minWidth: 68, minHeight: 52)
                            .padding(.horizontal, 12)
                            .background(.ultraThinMaterial, in: .rect(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)

                    Button {
                        discomfort.toggle()
                        Task {
                            await runtime.counter.setUserReportedDiscomfort(discomfort)
                            await runtime.speaker.setUserReportedDiscomfort(discomfort)
                            if discomfort { activeCueText = nil }
                        }
                    } label: {
                        Label(discomfort ? "已静音纠偏" : "略感不适", systemImage: discomfort ? "hand.raised.fill" : "hand.raised")
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 52)
                            .padding(.horizontal, 12)
                            .background(.ultraThinMaterial, in: .rect(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)

                    Button("结束并核对") {
                        Task { await runtime.counter.finishSet() }
                    }
                    .buttonStyle(PrimaryAction())
                }
            }
            .padding(20)
            .foregroundStyle(.white)
        }
        .task {
            await runtime.speaker.setMuted(muted)
            let stateStream = await runtime.counter.start(exerciseID: exerciseID, frontCamera: front)
            let cueStream = await runtime.counter.coachingCues()

            async let previewBind: Void = { @MainActor in
                guard let source = await runtime.counter.previewSource() else { return }
                for _ in 0..<12 {
                    guard !Task.isCancelled else { return }
                    if let active = source.activePreviewSession() {
                        previewSession = active
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(120))
                }
            }()

            async let cueLoop: Void = {
                for await cue in cueStream {
                    if Task.isCancelled { break }
                    await MainActor.run {
                        withAnimation(.snappy(duration: 0.25)) {
                            activeCueText = cue.spokenText
                        }
                    }
                    _ = await runtime.speaker.present(cue)
                }
            }()

            async let stateLoop: Void = {
                for await state in stateStream {
                    if Task.isCancelled { break }
                    await MainActor.run {
                        switch state {
                        case .calibrating:
                            statusText = "正在校准，请保持全身主要关节在画面内"
                        case .counting(let reps):
                            completedReps = reps
                            statusText = "正在实时计次与姿态监测"
                        case .paused(let reps, let reason):
                            completedReps = reps
                            statusText = Self.pauseText(reason)
                        case .review(let draft):
                            completedReps = draft.detectedReps ?? completedReps
                            reviewRequest = ReviewRequest(exercise: exercise, draft: draft)
                        case .failed(let failure):
                            failureMessage = failure == .denied
                                ? "未获得相机权限，请在系统设置中开启后重试。"
                                : "相机暂不可用，可返回使用手动记录。"
                        }
                    }
                }
            }()

            _ = await (previewBind, cueLoop, stateLoop)
        }
        .onDisappear {
            Task {
                await runtime.counter.stop()
                await runtime.speaker.stop()
            }
        }
        .sheet(item: $reviewRequest) { request in
            ReviewSheet(request: request, journal: runtime.journal) { _ in
                reviewRequest = nil
                dismiss()
            }
        }
    }

    private static func pauseText(_ reason: String) -> String {
        switch reason {
        case "multiplePeople": "已暂停计数：画面中检测到多人"
        case "noPerson": "已暂停计数：未检测到人体"
        case "lowConfidence": "已暂停计数：关键点遮挡或光线偏暗"
        case "trackingLost": "已暂停计数：画面追踪中断"
        default: "已暂停计数"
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
