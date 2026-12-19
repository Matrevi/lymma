import Charts
import MotionKit
import SwiftUI
import WatchKit

// MARK: - 配色（黄橙规范，腕上黑底，见 docs/specs/warm-palette.md）

enum LymmaColor {
    static let sun = Color(red: 1.0, green: 0.796, blue: 0.180)          // 日光黄 #FFCB2E 主按钮
    static let honey = Color(red: 1.0, green: 0.647, blue: 0.122)        // 蜜橙 #FFA51F 按下反馈
    static let ink = Color(red: 0.129, green: 0.122, blue: 0.110)        // 墨黑 #211F1C 按钮上的字
    static let heart = Color(red: 1.0, green: 0.420, blue: 0.525)        // 心率 #FF6B86
    static let rest = Color(red: 0.471, green: 0.710, blue: 1.0)         // 组间休息 #78B5FF
    static let cream = Color(red: 1.0, green: 0.953, blue: 0.769)        // 奶油黄 #FFF3C4 粒子
    static let saved = Color(red: 0.384, green: 0.863, blue: 0.635)      // 已保存 / 完成 #62DCA2
    static let caution = Color(red: 1.0, green: 0.667, blue: 0.4)        // 需调整 #FFAA66
    static let danger = Color(red: 1.0, green: 0.510, blue: 0.478)       // 保存失败 #FF827A
    static let brandPony = Color(red: 0.965, green: 0.698, blue: 0.302)  // 官方深色小马 #F6B24D
    static let brandMane = Color(red: 0.808, green: 0.667, blue: 1.0)    // 官方深色淡紫发带 #CEAAFF
    static let brandCream = Color(red: 1.0, green: 0.882, blue: 0.647)   // 官方奶油口鼻/内耳 #FFE1A5
    static let brandEye = Color(red: 0.224, green: 0.125, blue: 0.243)   // 官方深紫瞳色 #39203E
    static let brandWordmark = Color(red: 1.0, green: 0.980, blue: 0.941) // 官方暖白字标 #FFFAF0
    static let secondaryText = Color.white.opacity(0.7)
    static let fill = Color.white.opacity(0.15)
}

/// 玻璃质感的表面：白色渐变底加顶部受光的细描边，卡片与次要按钮共用。只用白色透明度，不引入新色相。
enum LymmaSurface {
    static let buttonFill = LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.08)], startPoint: .top, endPoint: .bottom)
    static let cardFill = LinearGradient(colors: [Color.white.opacity(0.13), Color.white.opacity(0.05)], startPoint: .top, endPoint: .bottom)
    static let edge = LinearGradient(colors: [Color.white.opacity(0.28), Color.white.opacity(0.05)], startPoint: .top, endPoint: .bottom)
}

/// 卡片：圆角 18 的玻璃面。
struct LymmaCard<Content: View>: View {
    var padding: CGFloat = 10
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(LymmaSurface.cardFill))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(LymmaSurface.edge, lineWidth: 1))
    }
}

/// 主按钮：日光黄底加顶部奶油黄高光、底部蜜橙暗部和细描边，墨黑字；按下变纯蜜橙并轻微缩放回弹。
struct LymmaPrimaryButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(LymmaColor.ink)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background {
                if configuration.isPressed {
                    Capsule().fill(LymmaColor.honey)
                } else {
                    Capsule().fill(LymmaColor.sun)
                        .overlay(Capsule().fill(LinearGradient(
                            colors: [LymmaColor.cream.opacity(0.45), .clear, LymmaColor.honey.opacity(0.35)],
                            startPoint: .top, endPoint: .bottom)))
                        .overlay(Capsule().strokeBorder(LinearGradient(
                            colors: [LymmaColor.cream.opacity(0.9), LymmaColor.honey.opacity(0.4)],
                            startPoint: .top, endPoint: .bottom), lineWidth: 1))
                }
            }
            .opacity(isEnabled ? 1 : 0.55)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// 破坏性主按钮：警戒珊瑚红实底配墨黑字（静态对比度 6.81∶1），用于确认结束并保存。
struct LymmaDestructiveButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(LymmaColor.ink)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Capsule().fill(configuration.isPressed ? LymmaColor.danger.opacity(0.82) : LymmaColor.danger))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.28), lineWidth: 1))
            .opacity(isEnabled ? 1 : 0.5)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// 次要按钮：玻璃面加细描边，白字（或传入前景色）；按下提亮。
struct LymmaSecondaryButtonStyle: ButtonStyle {
    var foreground: Color = .white
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Capsule().fill(configuration.isPressed ? AnyShapeStyle(Color.white.opacity(0.28)) : AnyShapeStyle(LymmaSurface.buttonFill)))
            .overlay(Capsule().strokeBorder(LymmaSurface.edge, lineWidth: 1))
            .opacity(isEnabled ? 1 : 0.55)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// 紧凑胶囊按钮：用于指标页下方的单行快捷控制（完成本组 / 跳过休息）。
struct LymmaCompactPillButtonStyle: ButtonStyle {
    var foreground: Color = .white
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.footnote.weight(.semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(Capsule().fill(configuration.isPressed ? AnyShapeStyle(Color.white.opacity(0.28)) : AnyShapeStyle(LymmaSurface.buttonFill)))
            .overlay(Capsule().strokeBorder(LymmaSurface.edge, lineWidth: 1))
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.5)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// 开始页的模式行：左侧图标圆片，中间模式名，右侧小箭头。
struct ModeRowLabel: View {
    let mode: WorkoutMode
    let primary: Bool

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(primary ? LymmaColor.ink.opacity(0.14) : LymmaColor.sun.opacity(0.18))
                Image(systemName: mode.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(primary ? LymmaColor.ink : LymmaColor.sun)
            }
            .frame(width: 30, height: 30)
            Text(mode.title)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.bold))
                .foregroundStyle(primary ? LymmaColor.ink.opacity(0.55) : LymmaColor.secondaryText)
        }
        .padding(.horizontal, 8)
    }
}

// MARK: - 品牌标题

/// 开始页顶部的品牌标题：官方深色 Lymma 小马标志 + 字标。字母逐个弹入，高光定时扫过；
/// 减弱动态效果或 Always-On 时静态显示。
/// 官方字标的一个字母（取自 `assets/brand/lymma-wordmark-dark.svg` 的矢量路径，斜体）。
/// 5 个字母叠在同一个 1250 × 330 的坐标系里，各自带着自己的水平偏移，所以可以逐个做动画。
struct LymmaGlyph: Shape {
    let index: Int

    func path(in rect: CGRect) -> Path {
        let letter = LymmaLaunchTimeline.wordmarkLetters[index]
        let sx = rect.width / 1250.0
        let sy = rect.height / 330.0
        let skew = tan(-15.0 * Double.pi / 180.0)
        return LymmaLaunchTimeline.buildPath(letter.cmds) { x, y in
            let px = x + letter.baseX
            return CGPoint(x: rect.minX + (px + skew * y + 85.0) * sx, y: rect.minY + (y + 4.0) * sy)
        }
    }
}

/// 开始页顶部的品牌标题：官方小马标志 + 官方斜体字标。
/// 进入时小马放大淡入、字母逐个落下，之后金色高光定时扫过字标；减弱动态效果或 Always-On 时静态显示。
struct LymmaWordmark: View {
    @Environment(\.isLuminanceReduced) private var lowPower
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var shine: CGFloat = -0.6

    private var animated: Bool { !reduceMotion && !lowPower }
    private let wordmarkHeight: CGFloat = 24
    private var wordmarkWidth: CGFloat { wordmarkHeight * 1250.0 / 330.0 }

    var body: some View {
        HStack(spacing: 8) {
            LymmaPonyMark(size: 32, animated: animated)
                .scaleEffect(appeared || !animated ? 1 : 0.3)
                .opacity(appeared || !animated ? 1 : 0)
                .animation(animated ? .spring(response: 0.5, dampingFraction: 0.6) : nil, value: appeared)
            wordmark
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Lymma")
        .accessibilityAddTraits(.isHeader)
        .onAppear { appeared = true }
        // 视图消失时任务自动取消，不在后台继续
        .task(id: animated) {
            guard animated else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3.5))
                shine = -0.6
                withAnimation(.easeInOut(duration: 1.0)) { shine = 1.6 }
                try? await Task.sleep(for: .seconds(1.1))
            }
        }
    }

    /// 5 个字母叠放，各自带入场动画。
    private var glyphs: some View {
        ZStack {
            ForEach(0..<LymmaLaunchTimeline.wordmarkLetters.count, id: \.self) { i in
                LymmaGlyph(index: i)
                    .fill(LymmaColor.brandWordmark, style: FillStyle(eoFill: true))
                    .offset(y: appeared || !animated ? 0 : -8)
                    .opacity(appeared || !animated ? 1 : 0)
                    .animation(animated ? .spring(response: 0.45, dampingFraction: 0.6).delay(0.2 + Double(i) * 0.06) : nil,
                               value: appeared)
            }
        }
        .frame(width: wordmarkWidth, height: wordmarkHeight)
    }

    private var wordmark: some View {
        glyphs
            .overlay {
                if animated {
                    GeometryReader { g in
                        LinearGradient(colors: [.clear, LymmaColor.brandPony, .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: g.size.width * 0.4)
                            .offset(x: g.size.width * shine)
                    }
                    .mask(ZStack {
                        ForEach(0..<LymmaLaunchTimeline.wordmarkLetters.count, id: \.self) { i in
                            LymmaGlyph(index: i).fill(Color.white, style: FillStyle(eoFill: true))
                        }
                    })
                    .allowsHitTesting(false)
                }
            }
    }
}

// MARK: - 开始

struct StartView: View {
    @EnvironmentObject private var workout: WorkoutManager
    @Environment(\.isLuminanceReduced) private var lowPower
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    /// 光晕层要等开始页布局稳定后再插入：若它恰好在淡入动画的事务里插入，首次布局会被动画成一块错位的黄色胶囊
    @State private var glowReady = false

    private var animated: Bool { !reduceMotion && !lowPower }

    /// 开始页上显示的模式：只有力量训练和跑步。自由运动的数据定义和深链保留，但开始页不再给入口。
    static let visibleModes: [WorkoutMode] = WorkoutMode.all.filter { $0.id != "free" }

    var body: some View {
        NavigationStack {
            // 内容在屏幕正中间；上下对称各留 38 点，右上角的系统时间在上面那一行
            FitCenter(top: 38, bottom: 38) {
                VStack(spacing: 10) {
                    LymmaWordmark()
                    if let err = workout.errorMessage {
                        // 开始失败的提示放在标题下面、按钮上面
                        Label(err, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(LymmaColor.danger)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    ForEach(Array(Self.visibleModes.enumerated()), id: \.element.id) { index, mode in
                        modeButton(mode, primary: index == 0)
                            .opacity(appeared ? 1 : 0)
                            .offset(y: appeared || !animated ? 0 : 16)
                            .animation(animated ? .spring(response: 0.5, dampingFraction: 0.8).delay(Double(index) * 0.06) : nil,
                                       value: appeared)
                    }
                }
                .padding(.horizontal, 10)
            }
            // 隐藏导航栏，内容位置完全由 FitCenter 决定
            .toolbar(.hidden, for: .navigationBar)
            .navigationTitle("")
        }
        .tint(LymmaColor.sun)
        .task { await workout.requestAuthorization() }
        .onAppear { appeared = true }
        .task {
            try? await Task.sleep(for: .milliseconds(900))
            glowReady = true
        }
    }

    /// 第一项（力量训练）是同屏唯一的主按钮，其余为次要按钮。
    @ViewBuilder private func modeButton(_ mode: WorkoutMode, primary: Bool) -> some View {
        let button = Button {
            guard workout.acceptsStartTap else { return }
            Task { await workout.start(mode: mode) }
        } label: {
            ModeRowLabel(mode: mode, primary: primary)
        }
        .disabled(workout.phase == .starting)
        if primary {
            // 光晕放在独立的背景层里，并用 phaseAnimator 只驱动阴影的强弱。
            // 不能用 .animation(repeatForever) 包住按钮或这一层：它会把首次布局的尺寸变化也变成无限循环动画，
            // 按钮会被压成一根窄条（模拟器里看到过）。
            button.buttonStyle(LymmaPrimaryButtonStyle())
                .background {
                    if animated && glowReady {
                        Capsule()
                            .fill(LymmaColor.sun)
                            .phaseAnimator([false, true]) { view, bright in
                                view.shadow(color: LymmaColor.sun.opacity(bright ? 0.5 : 0.15), radius: bright ? 10 : 4)
                            } animation: { _ in
                                .easeInOut(duration: 1.6)
                            }
                            // 开始页可能在 withAnimation 里插入（启动动画过渡时）：不让这一层继承外面的动画，
                            // 否则它的首次布局会被动画成一块错位的黄色胶囊。
                            .transaction { $0.animation = nil }
                    }
                }
        } else {
            button.buttonStyle(LymmaSecondaryButtonStyle())
        }
    }
}

// MARK: - 训练中（横向翻页：控制 / 指标）

struct SessionView: View {
    @EnvironmentObject private var workout: WorkoutManager
    @State private var page = 1

    /// 是否在导航栏右上角显示训练总用时：仅力量训练的休息页将心率与总用时移到屏幕中间，
    /// 其余页面（含休息期间滑到控制页）保持右上角显示。
    static func showsToolbarTotalElapsed(page: Int, kind: SessionKind, stage: TrainingStage) -> Bool {
        !(page == 1 && kind == .motion && stage == .resting)
    }

    /// 力量训练休息页在导航栏左右放入透明非交互占位，使 watchOS 将系统时钟居中于顶部正中平直边下方，
    /// 避免系统时钟回到默认右上角并与屏幕边缘倒计时线的右上圆角重叠。
    static func centersSystemClockInToolbar(page: Int, kind: SessionKind, stage: TrainingStage) -> Bool {
        !showsToolbarTotalElapsed(page: page, kind: kind, stage: stage)
    }

    var body: some View {
        let showToolbarTotal = Self.showsToolbarTotalElapsed(page: page, kind: workout.kind, stage: workout.trainingStage)
        let centerClock = Self.centersSystemClockInToolbar(page: page, kind: workout.kind, stage: workout.trainingStage)
        // 放进导航栈，非休息页右上角放训练总用时；休息页以对称透明非交互占位让系统时钟居中于顶部正中，
        // 既不在右上角重复显示黄色总用时，也避免白色系统时钟压在倒计时线右上圆角上。
        NavigationStack {
            TabView(selection: $page) {
                ControlsPage().tag(0)
                if workout.kind == .route {
                    RunMetricsPage().tag(1)
                } else {
                    MetricsPage().tag(1)
                }
            }
            .tabViewStyle(.page)
            .toolbar {
                if centerClock {
                    ToolbarItem(placement: .topBarLeading) {
                        Text(" ")
                            .font(.footnote)
                            .opacity(0)
                            .accessibilityHidden(true)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Text(" ")
                            .font(.footnote)
                            .opacity(0)
                            .accessibilityHidden(true)
                    }
                } else if showToolbarTotal {
                    ToolbarItem(placement: .topBarTrailing) { TotalElapsedBadge(page: page) }
                }
            }
        }
    }
}

/// 休息页居中的心率：读数白色，缺测或 Always-On 腕落时显示「—」，不显示 0。
struct RestHeartBadge: View {
    @EnvironmentObject private var workout: WorkoutManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isLuminanceReduced) private var lowPower

    var body: some View {
        let showRate = !lowPower && workout.heartRate > 0
        HStack(spacing: 3) {
            HeartBeatIcon(bpm: lowPower ? 0 : workout.heartRate, animated: !reduceMotion && !lowPower)
                .font(.footnote)
            Text(showRate ? "\(Int(workout.heartRate))" : "—")
                .font(.footnote.monospacedDigit().weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(showRate ? "心率 \(Int(workout.heartRate)) 次每分" : "心率暂无读数")
    }
}

/// 休息页居中的训练总用时（不含暂停），与心率并排在剩余时间上方，与倒计时共用同一每秒时钟。
struct RestElapsedBadge: View {
    let elapsed: TimeInterval

    var body: some View {
        let text = MetricsPage.clock(elapsed)
        HStack(spacing: 3) {
            Image(systemName: "clock")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(LymmaColor.sun)
            Text(text)
                .font(.footnote.monospacedDigit().weight(.semibold))
                .foregroundStyle(LymmaColor.sun)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("训练总用时")
        .accessibilityValue(text)
    }
}

/// 非休息页右上角的训练总用时（不含暂停），每秒刷新。
struct TotalElapsedBadge: View {
    @EnvironmentObject private var workout: WorkoutManager
    var page: Int = 1

    var body: some View {
        if SessionView.showsToolbarTotalElapsed(page: page, kind: workout.kind, stage: workout.trainingStage) {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let text = MetricsPage.clock(workout.elapsed(at: ctx.date))
                Text(text)
                    .font(.footnote.monospacedDigit().weight(.semibold))
                    .foregroundStyle(LymmaColor.sun)
                    .accessibilityLabel("训练总用时")
                    .accessibilityValue(text)
            }
        }
    }
}

struct ControlsPage: View {
    @EnvironmentObject private var workout: WorkoutManager
    @Environment(\.isLuminanceReduced) private var lowPower
    @State private var confirmingEnd = false
    @State private var pausePending = false

    var body: some View {
        Group {
            if lowPower {
                aodStatusView
            } else {
                FitCenter(top: 38, bottom: 26) {
                    VStack(spacing: 8) {
                        Button {
                            guard !pausePending, workout.phase == .running || workout.phase == .paused else { return }
                            pausePending = true
                            workout.togglePause()
                        } label: {
                            if pausePending {
                                Label("切换中…", systemImage: "ellipsis")
                            } else {
                                Label(workout.phase == .paused ? "继续" : "暂停",
                                      systemImage: workout.phase == .paused ? "play.fill" : "pause.fill")
                            }
                        }
                        .buttonStyle(LymmaPrimaryButtonStyle())
                        .disabled(workout.phase == .finishing || pausePending)

                        if workout.kind == .motion {
                            if workout.canCompleteSetManually {
                                Button {
                                    workout.completeCurrentSetManually()
                                } label: {
                                    Label("完成本组", systemImage: "checkmark.circle")
                                }
                                .buttonStyle(LymmaSecondaryButtonStyle())
                                .disabled(workout.phase == .finishing)
                            } else if workout.canEndRestManually {
                                Button {
                                    workout.endRestManually()
                                } label: {
                                    Label("开始下一组", systemImage: "forward.fill")
                                }
                                .buttonStyle(LymmaSecondaryButtonStyle(foreground: LymmaColor.rest))
                                .disabled(workout.phase == .finishing)
                            }
                        }

                        Button {
                            confirmingEnd = true
                        } label: {
                            Label("结束", systemImage: "xmark")
                        }
                        .buttonStyle(LymmaSecondaryButtonStyle(foreground: LymmaColor.danger))
                        .disabled(workout.phase == .finishing)

                        if workout.phase == .finishing {
                            ProgressView("保存中…").tint(LymmaColor.sun)
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
        .sheet(isPresented: $confirmingEnd) {
            EndWorkoutConfirmSheet(isPresented: $confirmingEnd)
        }
        .onChange(of: workout.phase) { _, newPhase in
            pausePending = false
            if newPhase != .running && newPhase != .paused {
                confirmingEnd = false
            }
        }
        .task(id: pausePending) {
            guard pausePending else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled {
                pausePending = false
            }
        }
    }

    /// 腕落低亮度时隐藏操作按钮，仅保留必要状态与计时，防止误触。
    private var aodStatusView: some View {
        VStack(spacing: 6) {
            Text(workout.modeTitle)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(LymmaColor.sun)
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(MetricsPage.clock(workout.elapsed(at: ctx.date)))
                    .font(.system(.title2, design: .rounded).monospacedDigit().weight(.bold))
                    .foregroundStyle(.white)
            }
            Text(workout.phase == .paused ? "已暂停" : workout.phase == .finishing ? "保存中…" : "训练中")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(workout.phase == .paused ? LymmaColor.caution : LymmaColor.secondaryText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal)
    }
}

/// 结束训练二次确认弹窗：展示模式、已用时长与简要统计，防止出汗误触直接结束整场训练。
struct EndWorkoutConfirmSheet: View {
    @EnvironmentObject private var workout: WorkoutManager
    @Environment(\.isLuminanceReduced) private var lowPower
    @Binding var isPresented: Bool
    @State private var submitting = false

    private var summaryLine: String {
        if workout.kind == .motion {
            let activeSets = workout.completedSetsCount + (workout.displayedRepsInSet > 0 ? 1 : 0)
            return "\(workout.live.repCount) 次 · \(activeSets) 组"
        }
        return String(format: "%.2f 公里", workout.runDistance / 1000)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                LymmaCard(padding: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 4) {
                            Image(systemName: workout.kind == .route ? "figure.run" : "dumbbell.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(LymmaColor.sun)
                            Text(workout.modeTitle)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(LymmaColor.sun)
                                .lineLimit(1)
                        }
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            Text(MetricsPage.clock(workout.elapsed(at: ctx.date)))
                                .font(.system(.title3, design: .rounded).monospacedDigit().weight(.bold))
                                .foregroundStyle(.white)
                        }
                        Text(summaryLine)
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(LymmaColor.secondaryText)
                    }
                }
                .accessibilityElement(children: .combine)

                if !lowPower {
                    Button(role: .destructive) {
                        guard !submitting else { return }
                        submitting = true
                        isPresented = false
                        workout.end()
                    } label: {
                        Label("结束并保存", systemImage: "checkmark.circle.fill")
                    }
                    .buttonStyle(LymmaDestructiveButtonStyle())
                    .disabled(submitting || workout.phase == .finishing)

                    Button(role: .cancel) {
                        isPresented = false
                    } label: {
                        Label("继续训练", systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(LymmaSecondaryButtonStyle())
                    .disabled(submitting)
                }
            }
            .padding(.horizontal, 4)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onChange(of: workout.phase) { _, newPhase in
            if newPhase != .running && newPhase != .paused {
                isPresented = false
            }
        }
    }
}

// MARK: - 自绘图标

/// 哑铃：一根杆加两侧各两片杠铃片。
struct DumbbellShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width, h = rect.height, cy = rect.midY
        func bar(_ x: Double, _ width: Double, _ height: Double) {
            let r = min(width * w, height * h) * 0.35
            p.addRoundedRect(in: CGRect(x: rect.minX + x * w, y: cy - height * h / 2, width: width * w, height: height * h),
                             cornerSize: CGSize(width: r, height: r))
        }
        bar(0.20, 0.60, 0.14)                        // 杆
        bar(0.10, 0.14, 0.78); bar(0.76, 0.14, 0.78)  // 内侧大片
        bar(0.00, 0.10, 0.46); bar(0.90, 0.10, 0.46)  // 外侧小片
        return p
    }
}

/// 对勾，可用 trim 做“画出来”的动画。
struct CheckShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + rect.width * 0.10, y: rect.minY + rect.height * 0.55))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.38, y: rect.minY + rect.height * 0.82))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.92, y: rect.minY + rect.height * 0.20))
        return p
    }
}

/// 粒子飞散：从中心向外散开并淡出。`progress` 0→1 由外部动画驱动。颜色只取色板。
struct BurstDots: View, Animatable {
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private static let colors = [LymmaColor.sun, LymmaColor.honey, LymmaColor.cream, LymmaColor.saved]
    private static let count = 14

    var body: some View {
        ZStack {
            ForEach(0..<Self.count, id: \.self) { i in
                let angle = Double(i) / Double(Self.count) * 2 * .pi + Double(i % 3) * 0.08
                let reach = 40 + 22 * CGFloat(i % 3)
                Circle()
                    .fill(Self.colors[i % Self.colors.count])
                    .frame(width: i % 2 == 0 ? 6 : 4, height: i % 2 == 0 ? 6 : 4)
                    .offset(x: cos(angle) * reach * progress, y: sin(angle) * reach * progress)
                    .scaleEffect(1 - 0.6 * progress)
                    .opacity(progress <= 0 ? 0 : 1 - progress)
            }
        }
        .allowsHitTesting(false)
    }
}

/// 扩散的光环：`trigger` 每变化一次扩散一圈并淡出。
struct PulseRing: View {
    let color: Color
    let trigger: Int
    var maxScale: Double = 1.7
    var lineWidth: Double = 3

    private struct Frame { var scale = 0.6; var opacity = 0.0 }

    var body: some View {
        Circle()
            .stroke(color, lineWidth: lineWidth)
            .keyframeAnimator(initialValue: Frame(), trigger: trigger) { content, f in
                content.scaleEffect(f.scale).opacity(f.opacity)
            } keyframes: { _ in
                KeyframeTrack(\.scale) {
                    LinearKeyframe(0.6, duration: 0.001)
                    CubicKeyframe(maxScale, duration: 0.6)
                }
                KeyframeTrack(\.opacity) {
                    LinearKeyframe(0.8, duration: 0.001)
                    CubicKeyframe(0, duration: 0.6)
                }
            }
            .allowsHitTesting(false)
    }
}

/// 心形按真实心率节拍搏动（周期 = 60 / 心率）；没有心率或不能动画时保持静止。
struct HeartBeatIcon: View {
    let bpm: Double
    let animated: Bool

    @ViewBuilder var body: some View {
        let icon = Image(systemName: "heart.fill").foregroundStyle(LymmaColor.heart)
        if animated, bpm > 0 {
            let beat = 60 / min(max(bpm, 40), 200)
            icon.phaseAnimator([false, true]) { view, phase in
                view.scaleEffect(phase ? 1.22 : 1.0)
            } animation: { phase in
                phase ? .easeOut(duration: beat * 0.28) : .easeIn(duration: beat * 0.72)
            }
        } else {
            icon
        }
    }
}

/// 一组结束的完成图标：圆环画满，哑铃弹出，对勾画出，粒子飞散。
/// `animated == false`（减弱动态效果）时直接显示最终状态，没有粒子。
struct SetCompleteBadge: View {
    let set: CompletedSet
    let animated: Bool
    @State private var ring: CGFloat
    @State private var check: CGFloat
    @State private var pop: Bool
    @State private var burst: CGFloat = 0

    init(set: CompletedSet, animated: Bool) {
        self.set = set
        self.animated = animated
        _ring = State(initialValue: animated ? 0 : 1)
        _check = State(initialValue: animated ? 0 : 1)
        _pop = State(initialValue: !animated)
    }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(LymmaColor.fill, lineWidth: 6)
                Circle().trim(from: 0, to: ring)
                    .stroke(LymmaColor.saved, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if animated { BurstDots(progress: burst) }
                DumbbellShape()
                    .fill(LymmaColor.sun)
                    .frame(width: 42, height: 22)
                    .scaleEffect(pop ? 1 : 0.2)
                    .opacity(pop ? 1 : 0)
                    .offset(y: -9)
                CheckShape()
                    .trim(from: 0, to: check)
                    .stroke(LymmaColor.saved, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                    .frame(width: 20, height: 18)
                    .offset(y: 15)
            }
            .frame(width: 84, height: 84)
            Text("第\(set.number)组完成").font(.headline).foregroundStyle(.white)
            Text("\(set.reps)次")
                .font(.system(.title3, design: .rounded).monospacedDigit().weight(.semibold))
                .foregroundStyle(LymmaColor.sun)
        }
        .onAppear {
            guard animated else { return }
            withAnimation(.easeOut(duration: 0.6)) { ring = 1 }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.55).delay(0.1)) { pop = true }
            withAnimation(.easeOut(duration: 0.35).delay(0.5)) { check = 1 }
            withAnimation(.easeOut(duration: 0.9).delay(0.45)) { burst = 1 }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("第\(set.number)组完成，\(set.reps)次")
    }
}

/// 细进度条：跑步页表示离目标的进度；`glow` 时尾部带发光头。
struct RestBar: View {
    let progress: Double   // 0...1
    var color: Color = LymmaColor.rest
    var glow = false
    var body: some View {
        GeometryReader { g in
            let w = max(4, g.size.width * progress)
            ZStack(alignment: .leading) {
                Capsule().fill(LymmaColor.fill)
                Capsule().fill(color).frame(width: w)
                if glow {
                    Circle().fill(Color.white).frame(width: 6, height: 6)
                        .shadow(color: color, radius: 4)
                        .offset(x: max(0, w - 6))
                }
            }
        }
        .frame(height: 6)
    }
}

/// 起点在上方正中、顺时针一圈的圆角矩形路径。
/// 不用 `ContainerRelativeShape`：它在模拟器与真机上的圆角不一致，真机上四个角会伸出屏幕。
struct PerimeterPath: Shape {
    var cornerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = min(cornerRadius, rect.width / 2, rect.height / 2)
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        p.addRelativeArc(center: CGPoint(x: rect.maxX - r, y: rect.minY + r), radius: r,
                         startAngle: .degrees(-90), delta: .degrees(90))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        p.addRelativeArc(center: CGPoint(x: rect.maxX - r, y: rect.maxY - r), radius: r,
                         startAngle: .degrees(0), delta: .degrees(90))
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addRelativeArc(center: CGPoint(x: rect.minX + r, y: rect.maxY - r), radius: r,
                         startAngle: .degrees(90), delta: .degrees(90))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        p.addRelativeArc(center: CGPoint(x: rect.minX + r, y: rect.minY + r), radius: r,
                         startAngle: .degrees(180), delta: .degrees(90))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
        return p
    }
}

/// 沿屏幕边缘一圈的日光黄发光倒计时线：满圈从屏幕上方正中开始顺时针，倒数时从上方正中顺时针一点点“吃掉”，
/// 剩余的那一段终点停在上方正中。倒数全程保持日光黄，走到 0 后整圈填满并变已保存绿。
struct ScreenPerimeterLine: View {
    /// 剩余比例 1...0
    let progress: Double
    let color: Color
    let animated: Bool

    private let lineWidth: CGFloat = 7
    /// 线的外缘离屏幕边缘的距离：给表盘圆角和发光留余量，避免真机上被裁
    static let edgeInset: CGFloat = 5
    /// 圆角半径占屏幕宽度的比例：取偏大值，四个角宁可圆一点也不能伸出屏幕
    static let cornerRatio: CGFloat = 0.30

    /// 边缘线与双层柔光共用同一色板颜色：倒数用日光黄，到 0 及超时切为已保存绿。
    static func color(for tone: RestCountdown.LineTone) -> Color {
        switch tone {
        case .active: LymmaColor.sun
        case .reached: LymmaColor.saved
        }
    }

    /// 路径起点就在上方正中，所以剩余的一段永远是 `[1 - 剩余, 1]`，不需要绕回。
    static func segment(progress: Double) -> (from: Double, to: Double)? {
        let p = min(1, max(0, progress))
        return p > 0 ? (1 - p, 1) : nil
    }

    var body: some View {
        GeometryReader { geo in
            let inset = Self.edgeInset + lineWidth / 2
            let rect = CGRect(origin: .zero, size: geo.size).insetBy(dx: inset, dy: inset)
            let radius = max(8, geo.size.width * Self.cornerRatio - inset)
            let shape = PerimeterPath(cornerRadius: radius)
            ZStack {
                shape.path(in: rect).stroke(Color.white.opacity(0.12), lineWidth: lineWidth)
                if let seg = Self.segment(progress: progress) {
                    shape.path(in: rect)
                        .trim(from: seg.from, to: seg.to)
                        .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                        .shadow(color: color.opacity(0.85), radius: animated ? 6 : 0)
                        .shadow(color: color.opacity(0.5), radius: animated ? 12 : 0)
                }
            }
        }
        .animation(animated ? .linear(duration: 1) : nil, value: progress)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 组进度小胶囊：每完成一组一枚实心，当前组为描边（训练中轻微呼吸）。最多 8 枚，超过显示 +N。
struct SetPills: View {
    let done: Int
    let current: Bool
    let animated: Bool
    private let maxShown = 8
    /// 超过上限时只画 7 枚，给 "+N" 留位置
    private let overflowShown = 7

    private struct Pill: View {
        let isCurrent: Bool
        let animated: Bool

        @ViewBuilder var body: some View {
            let shape = Capsule()
            if isCurrent {
                let outline = shape.strokeBorder(LymmaColor.sun, lineWidth: 1.5).frame(width: 8, height: 14)
                if animated {
                    outline.phaseAnimator([1.0, 0.4]) { v, o in v.opacity(o) } animation: { _ in .easeInOut(duration: 0.9) }
                } else {
                    outline
                }
            } else {
                shape.fill(LymmaColor.sun).frame(width: 8, height: 14)
            }
        }
    }

    var body: some View {
        let total = done + (current ? 1 : 0)
        let shown = total > maxShown ? overflowShown : total
        if total > 0 {
            HStack(spacing: 3) {
                ForEach(0..<shown, id: \.self) { i in
                    // 超过上限时最后一枚画出来的是已完成的，当前组计入 "+N"
                    Pill(isCurrent: current && i == total - 1, animated: animated)
                }
                if total > maxShown {
                    Text("+\(total - overflowShown)")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(LymmaColor.sun)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .accessibilityHidden(true)
        }
    }
}

/// 背景氛围光：只用色板内的颜色，不透明度不超过 22%，不影响文字对比度。
enum TrainingStage { case ready, lifting, resting }

extension WorkoutManager {
    /// 本组已计到次数为训练中；否则处于休息态为休息中；否则在组内为训练中，都不是为准备中。
    var trainingStage: TrainingStage {
        if displayedRepsInSet > 0 { return .lifting }
        if isInRest { return .resting }
        return live.inSet ? .lifting : .ready
    }
}

struct StageGlow: View {
    let stage: TrainingStage

    var body: some View {
        ZStack {
            glow(LymmaColor.sun, on: stage == .lifting)
            glow(LymmaColor.rest, on: stage == .resting)
        }
        .animation(.smooth(duration: 0.9), value: stage)
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }

    private func glow(_ color: Color, on: Bool) -> some View {
        RadialGradient(colors: [color.opacity(0.22), color.opacity(0)], center: .top, startRadius: 0, endRadius: 200)
            .opacity(on ? 1 : 0)
    }
}

// MARK: - 健身指标页

/// 健身指标页：状态、心率、第几组第几次；组间显示心率与休息时间。
struct MetricsPage: View {
    @EnvironmentObject private var workout: WorkoutManager
    @Environment(\.isLuminanceReduced) private var lowPower
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var badge: CompletedSet?

    /// 状态：本组已计到次数为训练中；否则处于休息态为休息中；否则在组内为训练中，都不是为准备中。
    private var stage: TrainingStage { workout.trainingStage }

    /// Always-On 或减弱动态效果时不做动画。
    private var animated: Bool { !reduceMotion && !lowPower }

    private var stageTransition: AnyTransition {
        animated ? AnyTransition(.blurReplace.combined(with: .scale(0.92))) : .opacity
    }

    var body: some View {
        ZStack {
            if !lowPower { StageGlow(stage: stage) }
            if stage == .resting, !lowPower { restPerimeter.transition(.opacity) }
            content
                .allowsHitTesting(badge == nil)
            if let badge, !lowPower {
                SetCompleteBadge(set: badge, animated: !reduceMotion)
                    .id(badge.id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.opacity(0.97))
                    .transition(.opacity)
                    .onTapGesture { self.badge = nil }
            }
        }
        .onChange(of: workout.completedSet) { _, new in
            guard let new, !lowPower else { return }
            withAnimation(.easeOut(duration: 0.2)) { badge = new }
        }
        .task(id: badge?.id) {
            guard badge != nil else { return }
            try? await Task.sleep(for: .seconds(2.2))
            if !Task.isCancelled { withAnimation(.easeIn(duration: 0.25)) { badge = nil } }
        }
    }

    @ViewBuilder private var content: some View {
        if stage == .resting {
            // 休息：屏幕边缘一圈是日光黄倒计时线，中间纵向排布「心率 + 总用时」、剩余时间和跳过按钮；
            // 导航栏不放角标，系统时间回到默认右上角。
            FitCenter(top: 38, bottom: 26) { restCenter }
                .transition(stageTransition)
        } else {
            trainingContent
        }
    }

    private var trainingContent: some View {
        // 居中并整体缩放贴合：底部的「完成本组」按钮不会再被屏幕边缘和页面小圆点挤掉
        FitCenter(top: 38, bottom: 26) {
            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        statusRow(paused: workout.phase == .paused)
                        Spacer(minLength: 4)
                        SetPills(done: workout.completedSetsCount, current: stage == .lifting, animated: animated)
                    }
                    heartRow
                    switch stage {
                    case .lifting:
                        liftingBlock
                            .transition(stageTransition)
                    case .resting:
                        EmptyView()   // 休息有自己的整页布局（restCenter），不会走到这里
                    case .ready:
                        ReadyHero(paused: workout.phase == .paused, animated: animated)
                            .transition(stageTransition)
                    }
                }
                .animation(animated ? .smooth(duration: 0.45) : .easeInOut(duration: 0.2), value: stage)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)

                // 快捷手动干预放在合并读屏容器外，确保 VoiceOver 可独立聚焦且不吞掉按钮点按
                if !lowPower, workout.phase != .finishing {
                    if workout.canCompleteSetManually {
                        Button {
                            workout.completeCurrentSetManually()
                        } label: {
                            Label("完成本组", systemImage: "checkmark.circle")
                        }
                        .buttonStyle(LymmaCompactPillButtonStyle(foreground: LymmaColor.sun))
                        .frame(maxWidth: .infinity, alignment: .center)
                    } else if workout.canEndRestManually {
                        Button {
                            workout.endRestManually()
                        } label: {
                            Label("跳过休息", systemImage: "forward.fill")
                        }
                        .buttonStyle(LymmaCompactPillButtonStyle(foreground: LymmaColor.rest))
                        .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
            }
            .padding(.horizontal)
        }
    }

    /// 第N组 + 次数。每计一次：数字滚动并弹一下，哑铃弹跳（没有扩散的光环）。
    private var liftingBlock: some View {
        let reps = workout.displayedRepsInSet
        return VStack(alignment: .leading, spacing: 2) {
            Text("第\(workout.completedSetsCount + 1)组")
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .foregroundStyle(.white)
                .contentTransition(animated ? .numericText() : .identity)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "dumbbell.fill")
                    .font(.title3)
                    .foregroundStyle(LymmaColor.sun)
                    .symbolEffect(.bounce, options: .nonRepeating, value: animated ? reps : 0)
                Text("第").foregroundStyle(LymmaColor.secondaryText)
                Text("\(reps)")
                    .font(.system(size: 52, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .contentTransition(animated ? .numericText() : .identity)
                    .animation(animated ? .snappy : nil, value: reps)
                    .keyframeAnimator(initialValue: 1.0, trigger: animated ? reps : 0) { content, scale in
                        content.scaleEffect(scale)
                    } keyframes: { _ in
                        KeyframeTrack {
                            SpringKeyframe(1.14, duration: 0.12)
                            SpringKeyframe(1.0, duration: 0.35, spring: .bouncy)
                        }
                    }
                Text("次").foregroundStyle(LymmaColor.secondaryText)
            }
            .font(.title3)
        }
    }

    /// 休息页主数字颜色：倒数保持白色，到 0 及超时切为已保存绿。
    static func restDigitColor(for tone: RestCountdown.DigitTone) -> Color {
        switch tone {
        case .active: .white
        case .reached: LymmaColor.saved
        }
    }

    /// 休息页中间内容的标准行高预算（点）：常规字号下 42mm / 46mm 表盘均无需缩放，
    /// 且倒计时跨越 0 秒切为 `+分:秒` 时行高不变，杜绝界面跳动。
    static let restMetaHeight: CGFloat = 20
    static let restDigitHeight: CGFloat = 54
    static let restVerticalSpacing: CGFloat = 6
    static let restButtonHeight: CGFloat = 44
    static let restEstimatedHeight: CGFloat =
        restMetaHeight + restDigitHeight + restButtonHeight + restVerticalSpacing * 2

    /// 沿屏幕边缘的倒计时线：独立的全屏叠层，不参与内容布局。
    private var restPerimeter: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let countdown = RestCountdown(elapsed: workout.restElapsed(at: ctx.date), target: workout.restTargetSeconds)
            ScreenPerimeterLine(
                progress: countdown.reached ? 1 : countdown.progress,
                color: ScreenPerimeterLine.color(for: countdown.lineTone),
                animated: animated && workout.phase != .paused)
        }
        .ignoresSafeArea()
    }

    /// 休息页中间：「心率 + 训练总用时」一行在上 → 剩余时间大字居中 →「跳过休息」按钮在下。
    /// 按真实时钟算并自动扣除暂停时长，每秒同帧刷新；数字行锁定高度，跨越 0 秒不跳动。
    private var restCenter: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let countdown = RestCountdown(elapsed: workout.restElapsed(at: ctx.date), target: workout.restTargetSeconds)
            let totalElapsed = workout.elapsed(at: ctx.date)
            let countdownText = countdown.isOvertime
                ? "+" + MetricsPage.clock(countdown.overtime)
                : MetricsPage.clock(countdown.remaining)
            VStack(spacing: Self.restVerticalSpacing) {
                HStack(spacing: 6) {
                    RestHeartBadge()
                    Text("·")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(LymmaColor.secondaryText)
                        .accessibilityHidden(true)
                    RestElapsedBadge(elapsed: totalElapsed)
                }
                .frame(maxWidth: .infinity, minHeight: Self.restMetaHeight)

                Text(countdownText)
                    .font(.system(size: countdown.isOvertime ? 38 : 44, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Self.restDigitColor(for: countdown.digitTone))
                    .minimumScaleFactor(0.6).lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: Self.restDigitHeight)
                    .contentTransition(animated ? .numericText(countsDown: !countdown.reached) : .identity)
                    .animation(animated ? .smooth : nil, value: Int(countdown.remaining + countdown.overtime))
                    .accessibilityLabel(countdown.isOvertime ? "休息已超时" : countdown.reached ? "休息已结束" : "休息剩余")
                    .accessibilityValue(countdownText)

                if !lowPower, workout.phase != .finishing, workout.canEndRestManually {
                    Button {
                        workout.endRestManually()
                    } label: {
                        Label("跳过休息", systemImage: "forward.fill")
                    }
                    .buttonStyle(LymmaSecondaryButtonStyle(foreground: LymmaColor.rest))
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 18)
            // 倒数到 0 时轻触一次（跟随“组结束轻触”开关）；只在从没到 0 变成到 0 的那一刻触发
            .onChange(of: countdown.reached) { _, reached in
                if reached, workout.hapticOnSetEnd { WKInterfaceDevice.current().play(.notification) }
            }
        }
    }

    /// 状态：文字 + 图标 + 颜色，不只靠颜色区分。
    private func statusRow(paused: Bool) -> some View {
        let (text, symbol, color): (String, String, Color) =
            paused ? ("已暂停", "pause.fill", LymmaColor.caution)
            : stage == .lifting ? ("训练中", "figure.strengthtraining.traditional", LymmaColor.sun)
            : stage == .resting ? ("休息中", "timer", LymmaColor.rest)
            : ("准备中", "figure.stand", LymmaColor.secondaryText)
        return HStack(spacing: 4) {
            Image(systemName: symbol)
                .contentTransition(animated ? .symbolEffect(.replace) : .identity)
            Text(text)
                .contentTransition(animated ? .opacity : .identity)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(color)
        .animation(animated ? .smooth(duration: 0.35) : nil, value: text)
    }

    /// 心率：读数白色，缺测显示「—」和「暂无读数」，不显示 0；腕落（AOD）时脱敏为「—」，抬腕立即恢复。
    private var heartRow: some View {
        HStack(spacing: 4) {
            HeartBeatIcon(bpm: lowPower ? 0 : workout.heartRate, animated: animated)
            if lowPower {
                Text("—").font(.system(.title3, design: .rounded).weight(.semibold)).foregroundStyle(.white)
                Text("次/分").font(.caption2).foregroundStyle(LymmaColor.secondaryText)
            } else if workout.heartRate > 0 {
                Text("\(Int(workout.heartRate))")
                    .font(.system(.title3, design: .rounded).monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white)
                    .contentTransition(animated ? .numericText() : .identity)
                    .animation(animated ? .smooth : nil, value: Int(workout.heartRate))
                Text("次/分").font(.caption2).foregroundStyle(LymmaColor.secondaryText)
            } else {
                Text("—").font(.system(.title3, design: .rounded).weight(.semibold)).foregroundStyle(.white)
                Text("暂无读数").font(.caption2).foregroundStyle(LymmaColor.secondaryText)
            }
        }
    }

    /// mm:ss；超过 1 小时用 h:mm:ss。
    static func clock(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60)
            : String(format: "%02d:%02d", s / 60, s % 60)
    }
}

/// 跑步：用时、已跑距离、当前配速，以及离目标的距离（iPhone 设定了目标时）。
struct RunMetricsPage: View {
    @EnvironmentObject private var workout: WorkoutManager
    @Environment(\.isLuminanceReduced) private var lowPower
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var animated: Bool { !reduceMotion && !lowPower }

    var body: some View {
        ZStack {
            if !lowPower { StageGlow(stage: workout.phase == .paused ? .ready : .lifting) }
            runContent
        }
    }

    private var runContent: some View {
        FitCenter(top: 38, bottom: 26) {
            // 按真实时钟每秒刷新，不依赖定位数据
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let elapsed = workout.elapsed(at: ctx.date)
            let distance = workout.runDistance
            VStack(alignment: .leading, spacing: 3) {
                statusRow
                Text(MetricsPage.clock(elapsed))
                    .font(.system(.title2, design: .rounded).monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(String(format: "%.2f", distance / 1000))
                        .font(.system(size: 42, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(LymmaColor.sun)
                        .minimumScaleFactor(0.7).lineLimit(1)
                        .contentTransition(animated ? .numericText() : .identity)
                        .animation(animated ? .smooth : nil, value: Int(distance / 10))
                    Text("公里").font(.footnote).foregroundStyle(LymmaColor.secondaryText)
                }
                LymmaCard(padding: 8) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 4) {
                            Image(systemName: "speedometer").foregroundStyle(LymmaColor.honey)
                            Text(RouteAnalyzer.formatPace(workout.currentPace))
                                .font(.system(.body, design: .rounded).monospacedDigit().weight(.semibold))
                                .foregroundStyle(.white)
                            Text("/公里").font(.caption2).foregroundStyle(LymmaColor.secondaryText)
                        }
                        if let target = workout.runTargetMeters {
                            targetRow(target: target, distance: distance)
                        }
                    }
                }
                if gpsWeak(elapsed: elapsed) {
                    Label("GPS 信号弱", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2).foregroundStyle(LymmaColor.caution)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
            .accessibilityElement(children: .combine)
            }
        }
    }

    private var statusRow: some View {
        let paused = workout.phase == .paused
        return HStack(spacing: 4) {
            Image(systemName: paused ? "pause.fill" : "figure.run")
                .symbolEffect(.pulse, options: .repeating, isActive: animated && !paused)
                .contentTransition(animated ? .symbolEffect(.replace) : .identity)
            Text(paused ? "已暂停" : "跑步中")
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(paused ? LymmaColor.caution : LymmaColor.sun)
        .animation(animated ? .smooth(duration: 0.35) : nil, value: paused)
    }

    @ViewBuilder private func targetRow(target: Double, distance: Double) -> some View {
        // 按距离判断，不必等管理器每秒一次的检查，到达的瞬间就显示「已达成」
        let reached = workout.goalReached || distance >= target
        VStack(alignment: .leading, spacing: 3) {
            RestBar(progress: min(1, distance / target), color: reached ? LymmaColor.saved : LymmaColor.sun, glow: animated)
                .animation(animated ? .linear(duration: 1) : nil, value: Int(distance))
                .background(
                    PulseRing(color: LymmaColor.saved, trigger: animated && reached ? 1 : 0, maxScale: 2.2, lineWidth: 2)
                        .frame(width: 36, height: 36), alignment: .trailing)
            if reached {
                Label("已达成 · 目标\(Self.kmText(target))公里", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(LymmaColor.saved)
                    .symbolEffect(.bounce, options: .nonRepeating, value: animated ? reached : false)
            } else {
                Text("离目标 \(String(format: "%.2f", max(0, target - distance) / 1000)) 公里")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
            }
        }
    }

    /// 超过 10 秒还没有定位点，或最近的定位精度差于 50 米。
    private func gpsWeak(elapsed: TimeInterval) -> Bool {
        guard elapsed > 10 else { return false }
        return workout.gpsAccuracy.map { $0 > 50 } ?? true
    }

    /// 目标公里数：整数不带小数，其余保留需要的位数（5、5.5、21.1）。
    static func kmText(_ meters: Double) -> String {
        String(format: "%g", (meters / 100).rounded() / 10)
    }
}

// MARK: - 总结

/// 训练完成标记：圆环先画满，对勾再画出。
struct CompletionMark: View {
    let animated: Bool
    @State private var ring: CGFloat
    @State private var check: CGFloat

    init(animated: Bool) {
        self.animated = animated
        _ring = State(initialValue: animated ? 0 : 1)
        _check = State(initialValue: animated ? 0 : 1)
    }

    var body: some View {
        ZStack {
            Circle().stroke(LymmaColor.fill, lineWidth: 4)
            Circle().trim(from: 0, to: ring)
                .stroke(LymmaColor.saved, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            CheckShape().trim(from: 0, to: check)
                .stroke(LymmaColor.saved, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                .frame(width: 20, height: 18)
        }
        .frame(width: 48, height: 48)
        .onAppear {
            guard animated else { return }
            withAnimation(.easeOut(duration: 0.6)) { ring = 1 }
            withAnimation(.easeOut(duration: 0.35).delay(0.45)) { check = 1 }
        }
        .accessibilityHidden(true)
    }
}

/// 复盘图表组件：总结页与本地历史详情页共用，保证柱状图与心率曲线视觉完全同源。
struct RecapChartView: View {
    static let maxBars = 12

    let recap: WorkoutRecap
    let bars: Int
    let reveal: CGFloat
    let animated: Bool

    var body: some View {
        if recap.kind == .motion {
            if recap.setReps.isEmpty { note("没有记录到动作") } else { setChart(recap) }
        } else if !recap.splitPaces.isEmpty {
            splitChart(recap)
        } else if recap.heartSeries.count >= 2 {
            heartChart(recap)
        } else {
            note("距离太短，没有生成图表")
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(LymmaColor.secondaryText)
            .frame(maxWidth: .infinity, minHeight: 60)
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.caption2).foregroundStyle(LymmaColor.secondaryText)
    }

    /// 力量：每组次数。柱子依次长出，柱顶标次数。
    private func setChart(_ r: WorkoutRecap) -> some View {
        let start = max(0, r.setReps.count - Self.maxBars)
        let items = Array(r.setReps.enumerated()).filter { $0.offset >= start }
        let top = Double(max(1, r.setReps.max() ?? 1)) * 1.3
        return VStack(alignment: .leading, spacing: 2) {
            caption("每组次数")
            Chart(items, id: \.offset) { item in
                let revealed = item.offset - start < bars
                BarMark(x: .value("组", "\(item.offset + 1)"), y: .value("次数", revealed ? item.element : 0),
                        width: .ratio(0.7))
                    .foregroundStyle(LymmaColor.sun)
                    .cornerRadius(3)
                    .annotation(position: .top, spacing: 2) {
                        Text("\(item.element)")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .opacity(revealed ? 1 : 0)
                    }
            }
            .chartYScale(domain: 0...top)
            .chartYAxis(.hidden)
            .chartXAxis { axisLabels }
            .frame(height: 52)
            .animation(animated ? .spring(response: 0.5, dampingFraction: 0.7) : nil, value: bars)
        }
    }

    /// 跑步：每公里速度（越高越快），最快的一段用日光黄。
    private func splitChart(_ r: WorkoutRecap) -> some View {
        let all = r.splitPaces.map { 3600 / $0 }
        let start = max(0, all.count - Self.maxBars)
        let items = Array(all.enumerated()).filter { $0.offset >= start }
        let best = all.indices.max { all[$0] < all[$1] }
        let top = (all.max() ?? 1) * 1.15
        return VStack(alignment: .leading, spacing: 2) {
            caption(r.splitPaces.min().map { "每公里速度 · 最快 \(RouteAnalyzer.formatPace($0))" } ?? "每公里速度")
            Chart(items, id: \.offset) { item in
                let revealed = item.offset - start < bars
                BarMark(x: .value("公里", "\(item.offset + 1)"), y: .value("速度", revealed ? item.element : 0),
                        width: .ratio(0.7))
                    .foregroundStyle(item.offset == best ? LymmaColor.sun : Color.white.opacity(0.35))
                    .cornerRadius(3)
            }
            .chartYScale(domain: 0...top)
            .chartYAxis(.hidden)
            .chartXAxis { axisLabels }
            .frame(height: 52)
            .animation(animated ? .spring(response: 0.5, dampingFraction: 0.7) : nil, value: bars)
        }
    }

    /// 没有分段时的替代：心率折线，自左向右画出。
    private func heartChart(_ r: WorkoutRecap) -> some View {
        let lo = (r.heartSeries.min() ?? 60) - 5
        let hi = (r.heartSeries.max() ?? 160) + 5
        let points = Array(r.heartSeries.enumerated())
        return VStack(alignment: .leading, spacing: 2) {
            caption("心率")
            Chart(points, id: \.offset) { item in
                LineMark(x: .value("时间", item.offset), y: .value("心率", item.element))
                    .foregroundStyle(LymmaColor.heart)
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                AreaMark(x: .value("时间", item.offset), y: .value("心率", item.element))
                    .foregroundStyle(LinearGradient(colors: [LymmaColor.heart.opacity(0.35), LymmaColor.heart.opacity(0)],
                                                    startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.catmullRom)
            }
            .chartYScale(domain: lo...hi)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: 52)
            .mask {
                GeometryReader { g in
                    Rectangle().frame(width: g.size.width * reveal)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var axisLabels: some AxisContent {
        AxisMarks { _ in
            AxisValueLabel().font(.system(size: 9)).foregroundStyle(LymmaColor.secondaryText)
        }
    }
}

/// 复盘指标卡组件：总结页与本地历史详情页共用。
struct RecapStatsView: View {
    let recap: WorkoutRecap
    @Environment(\.isLuminanceReduced) private var lowPower

    var body: some View {
        let hr = lowPower ? "—" : (recap.averageHeartRate.map { "\(Int($0)) 次/分" } ?? "—")
        LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 4) {
            if recap.kind == .motion {
                stat("dumbbell.fill", LymmaColor.sun, "\(recap.totalReps) 次 · \(recap.setReps.count) 组")
                stat("heart.fill", LymmaColor.heart, hr)
            } else {
                stat("figure.run", LymmaColor.sun, String(format: "%.2f 公里", recap.distanceMeters / 1000))
                stat("speedometer", LymmaColor.honey, "\(RouteAnalyzer.formatPace(recap.averagePace))/公里")
                stat("heart.fill", LymmaColor.heart, hr)
                if let target = recap.targetMeters, target > 0 {
                    if recap.goalReached {
                        stat("checkmark.circle.fill", LymmaColor.saved, "已达成")
                    } else {
                        stat("flag.checkered", .white, "完成 \(Int(min(1, recap.distanceMeters / target) * 100))%")
                    }
                }
            }
        }
    }

    /// 图标加数值（单位写在数值里）。
    private func stat(_ symbol: String, _ color: Color, _ value: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.caption2).foregroundStyle(color)
            Text(value)
                .font(.system(.footnote, design: .rounded).monospacedDigit().weight(.semibold))
                .foregroundStyle(.white)
                .minimumScaleFactor(0.7).lineLimit(1)
        }
    }
}

/// 训练结束后的图表总结：轻点屏幕任意位置退出，不需要点「完成」。
struct SummaryView: View {
    @EnvironmentObject private var workout: WorkoutManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isLuminanceReduced) private var lowPower

    // 动画进度（不能动画时直接用最终值，不会闪一帧空白）
    @State private var shownDuration: TimeInterval = 0
    @State private var barCount = 0
    @State private var lineReveal: CGFloat = 0
    @State private var rowsIn = false

    private var animated: Bool { !reduceMotion && !lowPower }

    var body: some View {
        ScrollView {
            Group {
                if let r = workout.recap {
                    content(r)
                        .task { await play(r) }
                } else {
                    VStack(spacing: 8) {
                        resultMark
                        Text(workout.saveResult?.complete == true ? "训练完成" : "训练结束").font(.headline).foregroundStyle(LymmaColor.sun)
                        hint
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal)
            .padding(.top, -14)   // 抵消导航区留白，让图表和数据行尽量在一屏内
            .frame(maxWidth: .infinity, minHeight: 190, alignment: .top)
            .contentShape(Rectangle())
            .onTapGesture { workout.dismissSummary() }
        }
        .contentShape(Rectangle())
        .onTapGesture { workout.dismissSummary() }
        // 整页是一个按钮：读屏朗读摘要，双击退出
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("训练总结，轻点退出")
        .accessibilityValue([workout.recap.map(Self.spokenSummary), workout.saveResult?.message].compactMap { $0 }.joined(separator: "，"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { workout.dismissSummary() }
    }

    @ViewBuilder private var resultMark: some View {
        if workout.saveResult?.complete == true {
            CompletionMark(animated: animated)
        } else {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(LymmaColor.caution)
        }
    }

    private var hint: some View {
        Text("轻点屏幕退出").font(.caption2).foregroundStyle(LymmaColor.secondaryText)
            .frame(maxWidth: .infinity)
    }

    // MARK: 内容

    private func content(_ r: WorkoutRecap) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                resultMark
                    .scaleEffect(0.62)
                    .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 0) {
                    Text(workout.saveResult?.complete == true ? "训练完成" : "训练结束").font(.footnote.weight(.semibold)).foregroundStyle(LymmaColor.sun)
                    Text(MetricsPage.clock(animated ? shownDuration : r.duration))
                        .font(.system(.title3, design: .rounded).monospacedDigit().weight(.bold))
                        .foregroundStyle(.white)
                        .contentTransition(animated ? .numericText() : .identity)
                }
                Spacer(minLength: 0)
            }
            if let result = workout.saveResult {
                Text(result.message)
                    .font(.caption2)
                    .foregroundStyle(result.complete ? LymmaColor.saved : LymmaColor.caution)
                    .fixedSize(horizontal: false, vertical: true)
            }
            LymmaCard(padding: 8) {
                RecapChartView(recap: r, bars: bars, reveal: reveal, animated: animated)
            }
            LymmaCard(padding: 8) {
                RecapStatsView(recap: r)
            }
                .opacity(rowsIn || !animated ? 1 : 0)
                .offset(y: rowsIn || !animated ? 0 : 8)
            hint
        }
    }

    private var bars: Int { animated ? barCount : .max }
    private var reveal: CGFloat { animated ? lineReveal : 1 }

    /// 读屏朗读的摘要。
    static func spokenSummary(_ r: WorkoutRecap) -> String {
        var parts = ["用时 \(MetricsPage.clock(r.duration))"]
        if r.kind == .motion {
            parts.append("\(r.setReps.count) 组，共 \(r.totalReps) 次")
        } else {
            parts.append(String(format: "距离 %.2f 公里", r.distanceMeters / 1000))
            if r.averagePace > 0 { parts.append("平均配速 \(RouteAnalyzer.formatPace(r.averagePace))每公里") }
            if r.targetMeters != nil { parts.append(r.goalReached ? "已达成目标" : "未达成目标") }
        }
        parts.append(r.averageHeartRate.map { "平均心率 \(Int($0))" } ?? "没有心率读数")
        return parts.joined(separator: "，")
    }

    // MARK: 动画编排

    private func play(_ r: WorkoutRecap) async {
        guard animated else { return }
        withAnimation(.smooth(duration: 1.0)) { shownDuration = r.duration }
        try? await Task.sleep(for: .milliseconds(450))
        withAnimation(.easeOut(duration: 1.0)) { lineReveal = 1 }
        withAnimation(.smooth(duration: 0.5).delay(0.5)) { rowsIn = true }
        let n = r.kind == .motion ? min(r.setReps.count, RecapChartView.maxBars) : min(r.splitPaces.count, RecapChartView.maxBars)
        for _ in 0..<n {
            barCount += 1
            try? await Task.sleep(for: .milliseconds(120))
        }
    }
}
