import SwiftUI

struct PreparationView: View {
    let entry: PlanEntry
    let start: () -> Void
    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var size
    @State private var demo = false
    @State private var front = false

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
                if entry.exercise == .squat {
                    Label("侧面拍摄", systemImage: "viewfinder").font(.headline)
                    Text("让髋、膝和脚踝同时入镜。")
                    Picker("演示机位", selection: $front) {
                        Text("前置").tag(true)
                        Text("后置").tag(false)
                    }.adaptiveSegments(size)
                    DemoNotice(text: "相机计次仅演示，不打开相机。手动记录可保存到本机。")
                    Button("手动记录这一组", action: start).buttonStyle(PrimaryAction())
                    Button("预览相机计次") { demo = true }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .accessibilityIdentifier("previewCamera")
                } else {
                    DemoNotice(text: "哑铃动作可预览并编排计划，暂不写入本机日记。")
                    let added = session.cart.entries.contains { $0.exercise == entry.exercise }
                    if added {
                        NavigationLink("查看训练计划车", value: PhoneRoute.cart).buttonStyle(PrimaryAction())
                    } else {
                        Button("加入计划车") { session.cart.entries.append(entry) }.buttonStyle(PrimaryAction())
                    }
                }
                Text("动作要点").font(.title2.bold())
                ForEach(Array(entry.exercise.cues.enumerated()), id: \.offset) { index, text in
                    Label(text, systemImage: "\(index + 1).circle")
                }
            }.padding(20)
        }
        .navigationTitle("动作准备")
        .fullScreenCover(isPresented: $demo) { CameraPreview(front: front) }
    }
}

/// 仅呈现静态合成状态，不能调用 PhoneJournal。
private struct CameraPreview: View {
    let front: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var state = Phase.counting
    @State private var muted = false
    @State private var review = false
    @State private var input = "7"

    private enum Phase { case counting, paused, pending, resumed }
    private var completed: Int { state == .pending || state == .resumed ? 7 : 6 }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 14) {
                    HStack {
                        Text("徒手深蹲").font(.title.bold())
                        Text("第 1 组")
                        Spacer()
                        Button { muted.toggle() } label: {
                            Image(systemName: muted ? "speaker.slash" : "speaker.wave.2")
                                .frame(width: 44, height: 44)
                        }.accessibilityLabel(muted ? "取消静音" : "静音")
                    }
                    Text(front ? "合成演示 · 前置" : "合成演示 · 后置").font(.subheadline)
                    ExercisePhoto(exercise: .squat).aspectRatio(1, contentMode: .fit)
                        .frame(maxWidth: 340).scaleEffect(x: front ? -1 : 1, y: 1)
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(completed)")
                            .font(.system(size: 112, weight: .bold, design: .rounded))
                            .foregroundStyle(Palette.sun)
                        Text("次").font(.title2.bold())
                    }.accessibilityElement(children: .combine)
                    .accessibilityLabel("徒手深蹲，第 1 组，已完成 \(completed) 次")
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
            HStack(spacing: 16) {
                Button("退出") { dismiss() }.frame(minWidth: 44, minHeight: 44)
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
                        Text("合成示例 · 相机识别 \(completed) 次")
                        Text("实际完成次数").font(.headline)
                        RepInput(input: $input)
                        DemoNotice(text: "仅用于体验核对，不会写入训练记录或启动休息。")
                        Button("结束演示") { dismiss() }.buttonStyle(PrimaryAction())
                    }.padding(20)
                }
                .navigationTitle("核对次数").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("返回") { review = false } }
            }.tint(.primary)
        }
    }
}
