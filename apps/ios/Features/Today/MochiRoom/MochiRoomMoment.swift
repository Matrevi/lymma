import Foundation

enum RoomLight: String, CaseIterable {
    case day, sunset, night
}

enum RoomActivity: String, CaseIterable {
    case mat = "垫上待机"
    case stretch = "晨间伸展"
    case sleep = "睡觉"
    case weights = "举哑铃"
    case game = "坐在电脑前"
    case skip = "跳绳"
    case window = "看窗外"
}

/// 后端可以直接提供一组灯光和活动。时间表仅供无派发时的本地演示。
struct MochiRoomMoment: Hashable {
    let sky: RoomSunlight
    let activity: RoomActivity

    init(light: RoomLight, activity: RoomActivity) {
        self.init(sky: RoomSunlight(base: light), activity: activity)
    }

    init(sky: RoomSunlight, activity: RoomActivity) {
        self.sky = sky
        self.activity = activity
    }

    static func local(at date: Date, timeZone: TimeZone) -> Self {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let hour = calendar.component(.hour, from: date)
        let activity: RoomActivity = switch hour {
        case 7: .stretch
        case 8...11, 14...16: .mat
        case 12...13, 21: .game
        case 17...18: .weights
        case 19...20: .window
        default: .sleep
        }
        let day = RoomSolarDay(date: date, timeZone: timeZone)
        return Self(sky: day.lighting(at: date), activity: activity)
    }

    static func current(at date: Date, input: Self?, timeZone: TimeZone = .current) -> Self {
        if let input { return input }
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-test-journal"), let index = args.firstIndex(of: "-mochi-room-hour"),
           args.indices.contains(index + 1), let testHour = Int(args[index + 1]), (0...23).contains(testHour),
           let zone = TimeZone(identifier: "Asia/Shanghai") {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            let components = DateComponents(year: 2026, month: 3, day: 20, hour: testHour)
            if let sample = calendar.date(from: components) { return local(at: sample, timeZone: zone) }
        }
        #endif
        return local(at: date, timeZone: timeZone)
    }
}

/// 布景中心的正方形为单位坐标，四周各有 15% 出血。构图只随窗口尺寸改变。
struct RoomProjection: Equatable {
    let size: CGSize
    let side: CGFloat
    let standing: CGFloat

    init(size: CGSize) {
        self.size = size
        side = max(size.width, size.height / 1.3, 1)
        standing = min(size.height * 0.41, side * 0.455)
    }

    func point(_ unit: CGPoint) -> CGPoint {
        CGPoint(x: size.width / 2 + (unit.x - 0.5) * side,
                y: size.height / 2 + (unit.y - 0.5) * side)
    }

    func unit(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - size.width / 2) / side + 0.5,
                y: (point.y - size.height / 2) / side + 0.5)
    }

    var background: CGRect {
        CGRect(x: (size.width - side * 1.3) / 2, y: (size.height - side * 1.3) / 2,
               width: side * 1.3, height: side * 1.3)
    }

    func frame(for pose: MochiFrame, feet: CGPoint) -> CGRect {
        let height: CGFloat
        let ratio: CGFloat
        // 用地面纵深计算透视大小，步态和腾空偏移在这个变换之后叠加。
        let scale = max(0.64, min(1.04, 1 / (1 + 2.65 * (RoomActivity.mat.anchor.y - feet.y))))
        switch pose {
        case .sleep: (height, ratio) = (side * 0.194, 1.725)
        case .esports: (height, ratio) = (side * 0.382, 528.0 / 768.0)
        case .jump, .skip: (height, ratio) = (standing * scale / 0.96, 0.825)
        default: (height, ratio) = (standing * scale / 0.96, 0.75)
        }
        var foot = point(feet)
        if pose == .sleep { foot.y -= RoomActivity.sleep.bedHeight * side }
        return CGRect(x: foot.x - height * ratio / 2, y: foot.y - height * 0.98,
                      width: height * ratio, height: height)
    }

    func furniture(at point: CGPoint) -> RoomActivity? {
        let p = unit(point)
        let x = p.x, y = p.y
        if x > 0.04, x < 0.45, y > 0.218 - x * 0.39, y < 0.46 - x * 0.39 { return .window }
        if x > 0.68, x < 0.89, y > 0.835 - x * 0.17, y < 0.978 - x * 0.17 { return .skip }
        if x < 0.34, y > 0.607 - x * 0.34, y < 0.90 - x * 0.36 { return .game }
        if x < 0.50, y > 0.45 - x * 0.39, y < 0.695 - x * 0.39 { return .sleep }
        if x > 0.48, y > 0.18 + (x - 0.48) * 0.20, y < 0.535 + (x - 0.48) * 0.8 { return .weights }
        if x > 0.298, x < 0.68, y > 0.70, y < 0.937 { return .mat }
        return nil
    }
}
