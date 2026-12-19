import SwiftUI

extension RoomLight {
    var image: UIImage? {
        UIImage(named: "lymma-mochi-room-" + rawValue + ".jpg")
    }
}

extension MochiRoomMoment {
    var backdrop: UIImage? {
        sky.base.image ?? sky.overlay?.image ?? RoomLight.day.image ?? RoomLight.sunset.image ?? RoomLight.night.image
    }
}

/// 与深度图共用相机和四周出血。太阳只在天空内可见，树冠、窗框和室内不会被染亮。
struct RoomBackdrop: View {
    let sky: RoomSunlight
    let lens: RoomProjection
    let image: UIImage

    static let skyMask: UIImage? = {
        guard let mask = UIImage(named: "lymma-mochi-room-sky.png"),
              mask.size == CGSize(width: 1024, height: 1024),
              mask.cgImage?.colorSpace?.model == .monochrome else { return nil }
        return mask
    }()

    var body: some View {
        let side = lens.background.width
        Image(uiImage: image)
            .resizable()
            .frame(width: side, height: side)
            .overlay {
                if let glow = sky.overlay?.image {
                    Image(uiImage: glow).resizable().opacity(sky.mix)
                }
            }
            .overlay {
                if let sun = sky.sun, let mask = Self.skyMask {
                    let radius = lens.side * 0.024
                    ZStack {
                        Circle().fill(RadialGradient(
                            colors: [Color(red: 1, green: 0.86, blue: 0.47), .yellow.opacity(0.26), .yellow.opacity(0)],
                            center: .center, startRadius: radius * 0.72, endRadius: radius * 3.4
                        ))
                        .frame(width: radius * 7, height: radius * 7)
                        Circle()
                            .fill(LinearGradient(colors: [.white, Color(red: 1, green: 0.93, blue: 0.65)],
                                                 startPoint: .top, endPoint: .bottom))
                            .frame(width: radius * 2, height: radius * 2)
                    }
                    .position(x: (sun.x + 0.15) * lens.side, y: (sun.y + 0.15) * lens.side)
                    .mask { Image(uiImage: mask).resizable().luminanceToAlpha() }
                }
            }
            .allowsHitTesting(false)
    }
}
