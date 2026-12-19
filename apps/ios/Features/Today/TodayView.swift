import SwiftUI
import TrainingCore

struct TodayView: View {
    let today: Date
    let progress: WeekProgress?
    let isCurrent: Bool
    var enhancement: AvatarEnhancementSnapshot? = nil

    @Environment(FrontendSession.self) private var session
    @Environment(\.dynamicTypeSize) private var type

    @Environment(\.displayScale) private var scale
    @State private var voice = MochiVoice()

    private var resolvedMoment: MochiRoomMoment? {
        guard let decision = enhancement?.roomMoment else { return nil }
        let light: RoomLight = switch decision.light {
        case .day: .day
        case .sunset: .sunset
        case .night: .night
        }
        let activity: RoomActivity = switch decision.activity {
        case .mat: .mat
        case .stretch: .stretch
        case .sleep: .sleep
        case .weights: .weights
        case .game: .game
        case .skip: .skip
        case .window: .window
        }
        return MochiRoomMoment(light: light, activity: activity)
    }

    var body: some View {
        let plan = session.dayPlan(today, today: today, focus: progress?.focus)
        GeometryReader { geometry in
            let narrow = geometry.size.width < 380
            let inset: CGFloat = narrow ? 12 : 16
            let roomy = geometry.size.height >= 700
            let stacked = type >= .xLarge || geometry.size.width < 350
            let stageMinimum = min(geometry.size.width - inset * 2, geometry.size.height * 0.46)
            ScrollView {
                VStack(spacing: roomy ? 12 : 10) {
                    HomeHeader(today: today)
                    if session.preferences.character {
                        RoundedRectangle(cornerRadius: 32, style: .continuous)
                            .fill(Palette.group)
                            // 沿用原有小屋的可用高度，消息只在下面的操作区更新。
                            .frame(minHeight: max(0, stageMinimum), maxHeight: .infinity)
                            .overlay {
                                MochiViewer(isCurrent: isCurrent, input: resolvedMoment)
                                    .allowsHitTesting(!voice.capturing)
                            }
                            .overlay(alignment: .topLeading) {
                                if let enhancement {
                                    HStack(spacing: 6) {
                                        Image(systemName: enhancement.watchActiveMinutesToday > 0 ? "applewatch" : "bolt.fill")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(Palette.honey)
                                        Text(enhancement.watchActiveMinutesToday > 0
                                             ? "Lv.\(enhancement.growth.currentTier.rawValue) · 手表 \(enhancement.watchActiveMinutesToday) 分钟充能"
                                             : "Lv.\(enhancement.growth.currentTier.rawValue) · XP \(enhancement.growth.effectiveXP)")
                                            .font(.caption.weight(.semibold))
                                            .monospacedDigit()
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(.ultraThinMaterial, in: Capsule())
                                    .padding(12)
                                    .allowsHitTesting(false)
                                    .accessibilityIdentifier("mochi.enhancementBadge")
                                }
                            }
                            .clipShape(.rect(cornerRadius: 32))
                    }
                    MochiControls(chat: session.conversation, voice: voice, today: today,
                                  plan: plan, active: isCurrent)
                        // 旧面板在默认字号下占 242 / 238 pt 加三条物理像素分隔线。
                        .frame(minHeight: (roomy ? 242 : 238) + 3 / scale + (stacked ? 126 : 0))
                }
                .padding(.horizontal, inset).padding(.top, 4).padding(.bottom, 12)
                .frame(minHeight: geometry.size.height, alignment: .top)
            }
            .background(Palette.homeCanvas.ignoresSafeArea())
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

private struct HomeHeader: View {
    let today: Date
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .title) private var daySize: CGFloat = 40

    private var dateMark: some View {
        let calendar = Calendar(identifier: .gregorian)
        let day = calendar.component(.day, from: today)
        let month = calendar.component(.month, from: today)
        let weekday = today.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "zh_CN")))
        return HStack(spacing: 10) {
            Text(String(day))
                .font(.system(size: daySize, weight: .black, design: .rounded).italic())
                .kerning(-1.2)
                .padding(.horizontal, 3)
                .background(alignment: .bottom) {
                    // 斜切的短线与左侧字标同向，跨日只更新数字。
                    GeometryReader { geometry in
                        let w = geometry.size.width, h = geometry.size.height
                        Path { mark in
                            mark.move(to: CGPoint(x: 0, y: h))
                            mark.addLine(to: CGPoint(x: h / 2, y: h / 4))
                            mark.addLine(to: CGPoint(x: w, y: 0))
                            mark.addLine(to: CGPoint(x: w - h / 3, y: h / 2))
                            mark.closeSubpath()
                        }
                        .fill(.linearGradient(colors: [Palette.honey, Palette.sun],
                                              startPoint: .leading, endPoint: .trailing))
                    }
                    .frame(height: daySize * 0.28)
                }
                .rollingNumber(day)
            VStack(alignment: .trailing, spacing: 1) {
                Text("\(month)月")
                Text(weekday)
            }
            .font(.subheadline.bold())
        }
        .fixedSize()
    }

    var body: some View {
        let date = TrainingDates.homeLabel(today)
        HStack(spacing: 12) {
            BrandLockup()
                .frame(width: type.isAccessibilitySize ? 124 : 156)
                .accessibilityIdentifier("homeBrand")
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            ViewThatFits(in: .horizontal) {
                if !type.isAccessibilitySize { dateMark }
                Text(date.replacingOccurrences(of: " ", with: "\n"))
                    .lineLimit(2).minimumScaleFactor(0.6)
            }
            .font(.headline)
            .multilineTextAlignment(.trailing)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(date)
            .accessibilityIdentifier("homeDate")
        }
        .frame(minHeight: 46)
    }
}
