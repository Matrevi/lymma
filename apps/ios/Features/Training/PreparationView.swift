import SwiftUI

struct PreparationView: View {
    let entry: PlanEntry
    let start: (Exercise) -> Void
    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var size
    @State private var demo = false
    @State var front = false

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
                Button("预览相机计次") { demo = true }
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
            CameraPreview(exercise: entry.exercise, front: front, muted: session.preferences.startMuted)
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
