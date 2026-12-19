import Foundation
import Testing
import TrainingCore

@Test func sessionHandshakeClockOffsetAndRoundTrip() throws {
    let sessionID = UUID()
    let issued = try Date.ISO8601FormatStyle(timeZone: .gmt).parse("2026-12-18T08:00:00Z")
    let handshake = SessionHandshake(
        protocolVersion: 1,
        sessionID: sessionID,
        initiator: .phone,
        activityType: "traditionalStrengthTraining",
        issuedAtUTC: issued,
        senderClockUnixMs: 1_797_580_800_000
    )

    #expect(handshake.estimatedClockOffsetMs(receiverUnixMs: 1_797_580_801_250) == 1_250)
    #expect(handshake.estimatedClockOffsetMs(receiverUnixMs: 1_797_580_798_500) == -1_500)
    #expect(abs(handshake.estimatedClockSkewSeconds(receiverUnixMs: 1_797_580_801_250) - 1.25) < 0.0001)

    let data = try JSONEncoder().encode(handshake)
    let decoded = try JSONDecoder().decode(SessionHandshake.self, from: data)
    #expect(decoded == handshake)
}

@Test func watchContextSnapshotControlCommandsAndRepliesRoundTrip() throws {
    let sessionID = UUID()
    let now = try Date.ISO8601FormatStyle(timeZone: .gmt).parse("2026-12-18T08:10:00Z")
    let restUntil = try Date.ISO8601FormatStyle(timeZone: .gmt).parse("2026-12-18T08:11:00Z")

    let snapshot = WatchContextSnapshot(
        schema: 1,
        sessionID: sessionID,
        phaseRaw: "running",
        elapsedMs: 600_000,
        isPaused: false,
        heartRateBPM: 132.5,
        activeKcal: 84.2,
        lastConfirmedReps: 8,
        restUntilUTC: restUntil,
        wearSide: .left,
        requestedTelemetryHz: 50,
        actualTelemetryHz: 49.7,
        updatedAtUTC: now
    )
    let decodedSnapshot = try WatchContextSnapshot.decode(try snapshot.encoded())
    #expect(decodedSnapshot == snapshot)

    let handshake = SessionHandshake(
        sessionID: sessionID,
        initiator: .watch,
        issuedAtUTC: now,
        senderClockUnixMs: 1_797_581_400_000
    )
    let commands: [WatchControlCommand] = [
        .status,
        .pause,
        .resume,
        .end,
        .proposeLink(handshake),
        .confirmLink(handshake),
        .unlink(sessionID: sessionID),
        .skipRest(sessionID: sessionID),
        .extendRest(sessionID: sessionID, seconds: 30)
    ]
    for command in commands {
        let decoded = try WatchControlCommand.decode(try command.encoded())
        #expect(decoded == command)
    }

    let reply = WatchControlReply(
        schema: 1,
        ok: true,
        sessionID: sessionID,
        phaseRaw: "paused",
        elapsedMs: 615_000,
        isPaused: true,
        linkedSessionID: sessionID,
        errorCode: nil,
        repliedAtUnixMs: 1_797_581_415_000
    )
    let decodedReply = try WatchControlReply.decode(try reply.encoded())
    #expect(decodedReply == reply)

    #expect(ConnectivityKeys.eventUserInfoKey == "lymmaEvent")
    #expect(ConnectivityKeys.controlMessageKey == "lymmaControl")
    #expect(ConnectivityKeys.contextMirrorKey == "lymmaContext")
}
