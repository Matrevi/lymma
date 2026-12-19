import Testing
import SwiftUI
@testable import LymmaPhone

private func solarDay(_ zone: String, _ month: Int, _ day: Int, year: Int = 2026) throws -> RoomSolarDay {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: zone))
    let date = try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)))
    return RoomSolarDay(date: date, timeZone: calendar.timeZone)
}

@Test func daylightFollowsTheSeasonsInBothHemispheres() throws {
    let june = try solarDay("Asia/Shanghai", 6, 21)
    let december = try solarDay("Asia/Shanghai", 12, 21)
    #expect(june.halfDay - december.halfDay > 3_600)
    #expect(try solarDay("Australia/Sydney", 6, 21).halfDay < solarDay("Australia/Sydney", 12, 21).halfDay)
    let leapDay = try solarDay("Asia/Kathmandu", 2, 29, year: 2024)
    #expect((5.5...6.1).contains(leapDay.halfDay / 3_600))
    #expect(try solarDay("Arctic/Longyearbyen", 6, 21).halfDay == 43_200)
    #expect(try solarDay("Arctic/Longyearbyen", 12, 21).halfDay == 0)
    let fallback = RoomSolarDay(date: june.noon, timeZone: .gmt)
    #expect(fallback.halfDay.isFinite && fallback.halfDay > 6 * 3_600)
}

@Test func clockShiftIsAppliedOnceAndTheSunStaysOnTheCorrectDate() throws {
    func localMinutes(_ zone: String, _ month: Int, _ day: Int) throws -> Int {
        let solar = try solarDay(zone, month, day)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        #expect(calendar.component(.day, from: solar.noon) == day)
        return calendar.component(.hour, from: solar.noon) * 60 + calendar.component(.minute, from: solar.noon)
    }
    let pacific = "America/Los_Angeles"
    #expect(try (58...62).contains(localMinutes(pacific, 3, 8) - localMinutes(pacific, 3, 7)))
    #expect(try (58...62).contains(localMinutes(pacific, 10, 31) - localMinutes(pacific, 11, 1)))
    #expect(try (730...760).contains(localMinutes("Pacific/Kiritimati", 6, 21)))
    #expect(try (705...730).contains(localMinutes("Asia/Shanghai", 6, 21)))
    #expect(try (710...740).contains(localMinutes("Asia/Kathmandu", 6, 21)))
}

@Test func sunriseNoonAndSunsetUseElapsedDaylight() throws {
    let day = try solarDay("Asia/Shanghai", 3, 20)
    func at(_ fraction: Double) -> RoomSunlight {
        day.lighting(at: day.noon.addingTimeInterval(fraction * day.halfDay))
    }
    #expect(at(-1.3).base == .night && at(1.3).progress == nil)
    #expect(at(-1.04).overlay == .sunset && at(-1.04).progress == nil)
    #expect(at(0).base == .day && at(0).progress == 0.5)
    #expect(at(0.97).overlay == .sunset && at(0.97).mix > 0.5)
    let east = try #require(at(-0.5).sun)
    let noon = try #require(at(0).sun)
    let west = try #require(at(0.5).sun)
    #expect(east.x < noon.x && noon.x < west.x)
    #expect(noon.y < east.y && noon.y < west.y)
    #expect(abs((at(0.5).progress ?? 0) - 0.75) < 0.0001)
    let dark = try solarDay("Arctic/Longyearbyen", 12, 21)
    #expect(dark.lighting(at: dark.noon) == RoomSunlight(base: .night))
    let polar = try solarDay("Arctic/Longyearbyen", 6, 21)
    #expect(polar.lighting(at: polar.noon.addingTimeInterval(-41_000)).base == .day)
}

@MainActor @Test func roomShowsSunOnlyThroughTheWindow() throws {
    let mask = try #require(RoomBackdrop.skyMask?.cgImage)
    #expect(mask.width == 1024 && mask.height == 1024)
    let day = try solarDay("Asia/Shanghai", 3, 20)
    let lens = RoomProjection(size: CGSize(width: 360, height: 360))
    for (fraction, name) in [(-1.2, "night"), (-0.75, "morning"), (0, "noon"), (0.84, "evening"), (1.06, "dusk")] {
        let sky = day.lighting(at: day.noon.addingTimeInterval(fraction * day.halfDay))
        let moment = MochiRoomMoment(sky: sky, activity: .mat)
        let image = try #require(moment.backdrop)
        let view = RoomCharacter(room: nil, lens: lens, moment: moment, yaw: 0)
            .background { RoomBackdrop(sky: sky, lens: lens, image: image) }
            .clipped()
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        Attachment.record(try #require(renderer.uiImage?.pngData()), named: "Lymma-sun-" + name + ".png")
        if let sun = sky.sun {
            #expect(lens.furniture(at: lens.point(sun)) == .window)
        }
    }
}
