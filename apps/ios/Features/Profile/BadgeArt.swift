import SwiftUI

/// 个人页与编辑面板共用。数组第一项在最前，不把未获得的图案当成空位。
struct BadgeStack: View {
    let badges: [ProfileBadge]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var description: String {
        badges.isEmpty ? "暂未展示徽章" : badges.map(\.title).joined(separator: "、")
    }

    var body: some View {
        GeometryReader { proxy in
            let edge = min(proxy.size.width * 0.47, proxy.size.height)
            ZStack {
                if badges.isEmpty {
                    Image(systemName: "medal")
                        .resizable().scaledToFit().foregroundStyle(.secondary)
                        .frame(width: edge * 0.65, height: edge * 0.65)
                }
                ForEach(Array(badges.enumerated()), id: \.element) { index, badge in
                    let side: CGFloat = index == 0 ? 0 : index == 1 ? -1 : 1
                    let offset: CGFloat = badges.count == 2 ? (index == 0 ? 0.25 : -0.34) : side * 0.56
                    BadgeArt(badge: badge, earned: true)
                        .frame(width: edge * (index == 0 ? 1 : 0.82))
                        .rotationEffect(.degrees(side * 6))
                        .offset(x: offset * edge)
                        .zIndex(index == 0 ? 1 : 0)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: badges)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("主页徽章")
        .accessibilityValue(description)
    }
}

/// 在透明原图内叠加斜向反光。星标、外圈和角色仍用同一张设计原稿。
struct BadgeArt: View {
    let badge: ProfileBadge
    let earned: Bool
    var tilt: CGSize = .zero
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if let original = UIImage(named: badge.imageName) {
                let face = Image(uiImage: original).resizable().interpolation(.high)
                GeometryReader { proxy in
                    let side = min(proxy.size.width, proxy.size.height)
                    ZStack {
                        face.brightness(-0.34)
                            .offset(y: side * 0.018)
                        face.overlay {
                            if contrast != .increased {
                                reflection(side: side).mask(face)
                            }
                        }
                    }
                    .frame(width: side, height: side)
                    .compositingGroup()
                    .grayscale(earned ? 0 : 1)
                    .opacity(!earned && scheme == .dark && contrast != .increased ? 0.76 : 1)
                    .rotation3DEffect(.degrees(-tilt.height * 12), axis: (1, 0, 0), perspective: 0.55)
                    .rotation3DEffect(.degrees(tilt.width * 12), axis: (0, 1, 0), perspective: 0.55)
                    .shadow(color: .black.opacity(0.16), radius: side * 0.031,
                            x: -tilt.width * side * 0.03, y: side * (0.042 - tilt.height * 0.022))
                }
            } else {
                Image(systemName: "medal.fill").resizable().scaledToFit()
                    .foregroundStyle(earned ? Palette.amber : Palette.muted)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func reflection(side: CGFloat) -> some View {
        let location = 0.28 + tilt.width * 0.22 + tilt.height * 0.10
        return ZStack {
            LinearGradient(stops: [
                .init(color: .clear, location: location - 0.13),
                .init(color: .white.opacity(0.28), location: location),
                .init(color: .white.opacity(0.06), location: location + 0.045),
                .init(color: .clear, location: location + 0.13)
            ], startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().strokeBorder(
                LinearGradient(colors: [.white.opacity(0.85), .clear, .black.opacity(0.2)],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: max(1, side * 0.018)
            )
            .padding(side * 0.012)
        }
        .allowsHitTesting(false)
    }
}

struct InspectableBadge: View {
    let badge: ProfileBadge
    let earned: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState(resetTransaction: Transaction(animation: .snappy(duration: 0.32)))
    private var tilt = CGSize.zero

    var body: some View {
        let medal = BadgeArt(badge: badge, earned: earned, tilt: reduceMotion ? .zero : tilt)
            .contentShape(Circle())
        if reduceMotion {
            medal
        } else {
            medal.gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .global)
                    .updating($tilt) { value, tilt, _ in
                        tilt.width = min(1, max(-1, value.translation.width / 82))
                        tilt.height = min(1, max(-1, value.translation.height / 82))
                    }
            )
        }
    }
}
