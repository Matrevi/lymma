import Foundation
import Testing
import TrainingCore

private func fixture() throws -> Data {
    let url = try #require(Bundle.module.url(forResource: "set-confirmed-v1", withExtension: "json",
                                             subdirectory: "Fixtures/Sync"))
    return try Data(contentsOf: url)
}

private let session = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!

@Test func roundTripMatchesOtherDevice() throws {
    let data = try fixture()
    let event = try TrainingEvent.decode(data, for: session)
    #expect(event.payload.confirmedReps == 8)
    #expect(event.payload.restUntilUTC?.timeIntervalSince(event.recordedAtUTC) == 51)
    let original = try JSONSerialization.jsonObject(with: data) as? NSDictionary
    let result = try JSONSerialization.jsonObject(with: event.encoded()) as? NSDictionary
    #expect(original != nil && original == result)
    #expect(throws: TrainingFailure.self) { try TrainingEvent.decode(data, for: UUID()) }
}

@Test func rejectInvalidEnvelope() throws {
    let raw = String(decoding: try fixture(), as: UTF8.self)
    for (key, change) in [("schema", "2"), ("confirmedReps", "0"), ("sequence", "0"),
                          ("revision", "-1"), ("exerciseVersion", "0"), ("elapsedMs", "-1")] {
        let modified = raw.replacingOccurrences(of: "\"\(key)\": [0-9]+",
            with: "\"\(key)\": \(change)", options: .regularExpression)
        #expect(throws: (any Error).self) { try TrainingEvent.decode(Data(modified.utf8), for: session) }
    }
    for (from, to) in [("phone", "watch"), ("setConfirmed", "other"), ("09Z", "09+00:00")] {
        let modified = raw.replacingOccurrences(of: from, with: to)
        #expect(throws: (any Error).self) { try TrainingEvent.decode(Data(modified.utf8), for: session) }
    }
}
