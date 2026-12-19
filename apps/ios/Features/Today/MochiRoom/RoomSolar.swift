import Foundation

/// 太阳只在白天出现。底图与墨驰共用同一条晨昏过渡曲线。
struct RoomSunlight: Hashable {
    let base: RoomLight
    var overlay: RoomLight?
    var mix: Double = 0
    var progress: Double?

    var sun: CGPoint? {
        guard let progress else { return nil }
        // 窗框沿左墙向右上方收窄。弧线高度相对窗台，坐标与家具、天空遮罩相同。
        let x = 0.087 + 0.300 * progress
        return CGPoint(x: x, y: 0.391 - 0.39 * x - 0.123 * sin(.pi * progress))
    }

    var shade: Double {
        func value(_ light: RoomLight) -> Double {
            switch light {
            case .night: -0.14
            case .sunset: -0.04
            case .day: 0
            }
        }
        return value(base) * (1 - mix) + value(overlay ?? base) * mix
    }
}

/// 装饰性的当地日照估计。仅用时区代表点，不读取设备位置。
struct RoomSolarDay {
    let noon: Date
    let halfDay: TimeInterval

    private static let locations: [String: (latitude: Double, longitude: Double)] = {
        guard let url = Bundle.main.url(forResource: "lymma-mochi-zones", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        var result: [String: (Double, Double)] = [:]
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            let fields = line.split(separator: "\t")
            guard fields.count == 3, let lat = Double(fields[1]), let lon = Double(fields[2]),
                  (-90...90).contains(lat), (-180...180).contains(lon) else { continue }
            result[String(fields[0])] = (lat, lon)
        }
        return result
    }()

    init(date: Date, timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let midday = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date
        let offset = Double(timeZone.secondsFromGMT(for: midday))
        let standard = offset - timeZone.daylightSavingTimeOffset(for: midday)
        let (latitude, longitude) = Self.locations[timeZone.identifier] ?? (35, standard / 240)

        // NOAA General Solar Position Calculations，正午的年角、均时差（分）与赤纬（弧度）。
        let ordinal = calendar.ordinality(of: .day, in: .year, for: midday) ?? 1
        let count = calendar.range(of: .day, in: .year, for: midday)?.count ?? 365
        let angle = 2 * Double.pi * Double(ordinal - 1) / Double(count)
        let equation = 229.18 * (0.000075 + 0.001868 * cos(angle) - 0.032077 * sin(angle)
                                 - 0.014615 * cos(2 * angle) - 0.040849 * sin(2 * angle))
        let declination = 0.006918 - 0.399912 * cos(angle) + 0.070257 * sin(angle)
            - 0.006758 * cos(2 * angle) + 0.000907 * sin(2 * angle)
            - 0.002697 * cos(3 * angle) + 0.00148 * sin(3 * angle)
        let lat = latitude * .pi / 180
        let cosine = (cos(90.833 * .pi / 180) - sin(lat) * sin(declination)) / (cos(lat) * cos(declination))
        halfDay = 43_200 * (acos(min(1, max(-1, cosine))) / .pi)
        // 从本地钟表 12 点换算，系统偏移已包含夏令时。跨日界线取最近的太阳正午。
        let minutes = (offset / 60 - 4 * longitude - equation).remainder(dividingBy: 1_440)
        noon = midday.addingTimeInterval(minutes * 60)
    }

    func lighting(at date: Date) -> RoomSunlight {
        guard halfDay > 0 else { return RoomSunlight(base: .night) }
        let delta = date.timeIntervalSince(noon).remainder(dividingBy: 86_400)
        let remaining = halfDay - abs(delta)
        let progress = 0.5 + delta / (2 * halfDay)
        if halfDay >= 43_200 { return RoomSunlight(base: .day, progress: progress) }
        let twilight = min(40 * 60, 43_200 - halfDay)
        let warm = min(75 * 60, halfDay)
        if remaining <= -twilight { return RoomSunlight(base: .night) }
        if remaining < 0 {
            return RoomSunlight(base: .night, overlay: .sunset, mix: 1 + remaining / twilight)
        }
        if remaining < warm {
            return RoomSunlight(base: .day, overlay: .sunset, mix: 1 - remaining / warm, progress: progress)
        }
        return RoomSunlight(base: .day, progress: progress)
    }
}
