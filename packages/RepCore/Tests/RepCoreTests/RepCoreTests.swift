import Foundation
import Testing
import RepCore

private func sequence(_ angles: [Double?], spacing: Double = 0.2) -> SquatCounter {
    var counter = SquatCounter()
    for (index, angle) in angles.enumerated() {
        counter.observe(angle: angle, at: Double(index) * spacing)
    }
    return counter
}

@Test func angleUsesConfidenceAndGeometry() throws {
    let knee = Joint(x: 0, y: 0, confidence: 1)
    let foot = Joint(x: 0, y: -1, confidence: 1)
    let hip = Joint(x: -1, y: 0, confidence: 0.9)
    let leg = Leg(hip: hip, knee: knee, ankle: foot)
    #expect(abs(try #require(leg.kneeAngle) - 90) < 0.001)
    #expect(Leg(hip: hip, knee: knee, ankle: knee).kneeAngle == nil)
    let hidden = Joint(x: 1, y: 1, confidence: 0.3)
    #expect(Leg(hip: hidden, knee: knee, ankle: foot).kneeAngle == nil)
}

@Test func twoFullCycles() {
    let result = sequence([170, 170, 125, 95, 95, 90, 162, 163, 160, 99, 97, 166, 167])
    #expect(result.count == 2)
    #expect(result.phase == .standing)
}

@Test func rejectPartialAndJitter() {
    #expect(sequence([90, 90, 175, 175]).count == 0)
    #expect(sequence([170, 170, 110, 103, 108, 162, 162]).count == 0)
    #expect(sequence([170, 170, 90, 90, 170, 170], spacing: 0.13).count == 0)
}

@Test(arguments: [nil, -30, 200, .nan] as [Double?])
func interruptionsDiscardHalfReps(bad: Double?) {
    #expect(sequence([160, 160, 100, 100, bad, 160, 160]).count == 0)
}

@Test func timeGapResetsOnlyInFlightRep() {
    var counter = sequence([170, 170, 100, 100, 165, 165, 100, 100])
    counter.observe(angle: 170, at: 4.1)
    counter.observe(angle: 170, at: 4.3)
    #expect(counter.count == 1)
    #expect(counter.phase == .standing)
}

@Test func correctedSetRoundTripsAndPrivateFieldsStayLocal() throws {
    let set = try #require(TrainingSet(detectedReps: 7, confirmedReps: 8))
    let data = try JSONEncoder().encode(set)
    #expect(try JSONDecoder().decode(TrainingSet.self, from: data) == set)
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let payload = try encoder.encode(SetSummary(set))
    let json = try #require(JSONSerialization.jsonObject(with: payload) as? [String: Any])
    #expect(Set(json.keys) == ["schema", "id", "exercise", "finishedAt", "reps"])
    #expect(json["reps"] as? Int == 8)
    #expect(SetSummary(set).id == set.id)
}

@Test func manualSetRange() {
    #expect(TrainingSet(detectedReps: nil, confirmedReps: 1) != nil)
    #expect(TrainingSet(detectedReps: nil, confirmedReps: 0) == nil)
    #expect(TrainingSet(detectedReps: -1, confirmedReps: 3) == nil)
    #expect(TrainingSet(detectedReps: nil, confirmedReps: 1000) == nil)
}
