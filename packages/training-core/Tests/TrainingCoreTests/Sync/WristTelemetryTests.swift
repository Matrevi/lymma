import Foundation
import Testing
import TrainingCore

private let telemetrySessionID = UUID(uuidString: "11111111-2222-4333-8444-555555555555")!

private func makeSample(monotonicMs: Int64, rx: Float = 0, ry: Float = 0, rz: Float = 0) -> WristMotionSample {
    WristMotionSample(
        monotonicMs: monotonicMs,
        qx: 0.1, qy: -0.2, qz: 0.3, qw: 0.92736185,
        rx: rx, ry: ry, rz: rz,
        ax: 0.05, ay: -0.15, az: 0.25,
        gx: 0.0, gy: -1.0, gz: 0.0
    )
}

@Test func wristTelemetryPacketWireFormatIsExact576BytesAndRoundTrips() throws {
    // 10 full samples at 50 Hz (20 ms spacing)
    let fullSamples: [WristMotionSample] = (0..<10).map { (idx: Int) in
        let ts = Int64(idx * 20)
        let rx = Float(idx * 10)
        let ry = -Float(idx * 5)
        return makeSample(monotonicMs: ts, rx: rx, ry: ry, rz: 3.5)
    }
    let fullPacket = WristTelemetryPacket(
        sessionID: telemetrySessionID,
        sequence: 7,
        firstSampleIndex: 60,
        flags: [.wristLeft, .calibrated],
        requestedRateHz: 50,
        actualRateDeciHz: 498,
        droppedPackets: 2,
        samples: fullSamples
    )
    let wire = try fullPacket.encoded()
    #expect(wire.count == 576)
    #expect(wire.count == WristTelemetryPacket.wireByteCount)

    // Verify magic "LWM1" and little-endian header bytes
    let bytes = [UInt8](wire)
    #expect(Array(bytes[0..<4]) == [0x4C, 0x57, 0x4D, 0x31])
    #expect(bytes[20] == 7 && bytes[21] == 0 && bytes[22] == 0 && bytes[23] == 0)
    #expect(bytes[24] == 60 && bytes[25] == 0 && bytes[26] == 0 && bytes[27] == 0)
    #expect(bytes[28] == 10)
    #expect(bytes[29] == WristTelemetryFlags([.wristLeft, .calibrated]).rawValue)
    #expect(bytes[30] == 50 && bytes[31] == 0)
    #expect(bytes[32] == UInt8(498 & 0xFF) && bytes[33] == UInt8(498 >> 8))
    #expect(bytes[34] == 2 && bytes[35] == 0)

    let decoded = try WristTelemetryPacket.decode(wire)
    #expect(decoded == fullPacket)
    #expect(decoded.actualRateHz == 49.8)

    // Partial packet (3 samples) must still be exact 576 bytes with zero-padded trailing 7 slots
    let partialSamples = (0..<3).map { idx in makeSample(monotonicMs: Int64(1000 + idx * 20), rx: 45) }
    let partial = WristTelemetryPacket(
        sessionID: telemetrySessionID,
        sequence: 8,
        firstSampleIndex: 70,
        flags: [.wristRight, .hasGapBefore],
        requestedRateHz: 50,
        actualRateDeciHz: 500,
        droppedPackets: 0,
        samples: partialSamples
    )
    let partialWire = try partial.encoded()
    #expect(partialWire.count == 576)
    let trailingStart = 36 + 3 * 54
    let trailingBytes = [UInt8](partialWire[trailingStart..<576])
    #expect(trailingBytes.allSatisfy { $0 == 0 })
    #expect(try WristTelemetryPacket.decode(partialWire) == partial)
}

@Test func wristTelemetryUnitsGravityAndValidation() throws {
    let deg = WristMotionSample.radiansPerSecondToDegrees(Double.pi)
    #expect(abs(deg - 180.0) < 0.001)

    let sample = WristMotionSample(
        monotonicMs: 100,
        qx: 0, qy: 0, qz: 0, qw: 1,
        rx: 30, ry: 40, rz: 0,
        ax: 0, ay: 0, az: 0,
        gx: 0.5, gy: -1.0, gz: 0.25
    )
    #expect(abs(sample.angularSpeedDegPerSec - 50.0) < 0.0001)
    #expect(sample.gravityPackedX == 8192)
    #expect(sample.gravityPackedY == -16384)
    #expect(sample.gravityPackedZ == 4096)
    #expect(abs(sample.gravityG.x - 0.5) < 0.0001)

    // Reject empty or > 10 samples
    let emptyPacket = WristTelemetryPacket(sessionID: telemetrySessionID, sequence: 1, firstSampleIndex: 0, samples: [])
    #expect(throws: TrainingFailure.invalidInput) { _ = try emptyPacket.encoded() }

    let elevenSamples = (0..<11).map { makeSample(monotonicMs: Int64($0 * 20)) }
    let oversizedPacket = WristTelemetryPacket(sessionID: telemetrySessionID, sequence: 1, firstSampleIndex: 0, samples: elevenSamples)
    #expect(throws: TrainingFailure.invalidInput) { _ = try oversizedPacket.encoded() }

    // Reject NaN float
    let nanSample = WristMotionSample(
        monotonicMs: 0, qx: .nan, qy: 0, qz: 0, qw: 1,
        rx: 0, ry: 0, rz: 0, ax: 0, ay: 0, az: 0,
        gravityPackedX: 0, gravityPackedY: 0, gravityPackedZ: 0
    )
    let nanPacket = WristTelemetryPacket(sessionID: telemetrySessionID, sequence: 1, firstSampleIndex: 0, samples: [nanSample])
    #expect(throws: TrainingFailure.invalidInput) { _ = try nanPacket.encoded() }

    // Reject wrong byte size & wrong magic
    #expect(throws: TrainingFailure.invalidInput) { _ = try WristTelemetryPacket.decode(Data(repeating: 0, count: 575)) }
    let validWire = try WristTelemetryPacket(
        sessionID: telemetrySessionID, sequence: 1, firstSampleIndex: 0, samples: [sample]
    ).encoded()
    var badMagic = [UInt8](validWire)
    badMagic[3] = 0x32 // "LWM2"
    #expect(throws: TrainingFailure.invalidInput) { _ = try WristTelemetryPacket.decode(Data(badMagic)) }
}

@Test func wristTelemetryRingBufferDeduplicatesTracksGapsWithoutInterpolationAndBoundsCapacity() {
    var ring = WristTelemetryRingBuffer(capacity: 15, gapThresholdMs: 100, expectedSessionID: telemetrySessionID)
    #expect(ring.summary == .unavailable)

    // Wrong session rejected
    let wrongSession = WristTelemetryPacket(
        sessionID: UUID(), sequence: 1, firstSampleIndex: 0,
        samples: [makeSample(monotonicMs: 0, rx: 10)]
    )
    let acceptedWrong = ring.ingest(wrongSession)
    #expect(!acceptedWrong)
    #expect(ring.samples.isEmpty)

    // Packet 1: 10 samples @ 50 Hz (0...180 ms)
    let pkt1 = WristTelemetryPacket(
        sessionID: telemetrySessionID, sequence: 1, firstSampleIndex: 0,
        requestedRateHz: 50, actualRateDeciHz: 500, droppedPackets: 0,
        samples: (0..<10).map { makeSample(monotonicMs: Int64($0 * 20), rx: Float($0 * 10)) }
    )
    let accepted1 = ring.ingest(pkt1)
    #expect(accepted1)
    #expect(ring.samples.count == 10)
    let summary1 = ring.summary
    #expect(summary1.requestedRateHz == 50)
    #expect(abs((summary1.actualRateHz ?? 0) - 50.0) < 0.01)
    #expect(summary1.maxGapMs == 20)
    #expect(!summary1.hasGap)
    #expect(summary1.droppedPackets == 0)
    #expect(abs((summary1.peakAngularVelocityDegPerSec ?? 0) - 90.0) < 0.01)
    #expect(abs((summary1.currentAngularVelocityDegPerSec ?? 0) - 90.0) < 0.01)

    // Duplicate sequence 1 ignored
    let acceptedDup = ring.ingest(pkt1)
    #expect(!acceptedDup)
    #expect(ring.samples.count == 10)

    // Packet 3 arrives (sequence 2 lost in transit, 500 ms timestamp gap, sender reports 1 dropped)
    let pkt3 = WristTelemetryPacket(
        sessionID: telemetrySessionID, sequence: 3, firstSampleIndex: 20,
        flags: [.hasGapBefore], requestedRateHz: 50, actualRateDeciHz: 500, droppedPackets: 1,
        samples: (0..<10).map { makeSample(monotonicMs: Int64(680 + $0 * 20), rx: 120) }
    )
    let accepted3 = ring.ingest(pkt3)
    #expect(accepted3)
    // Bounded to capacity 15 — NO interpolated samples were inserted across the 500 ms gap!
    #expect(ring.samples.count == 15)
    #expect(ring.samples.first?.monotonicMs == 100)
    #expect(ring.samples.last?.monotonicMs == 860)
    let summary2 = ring.summary
    #expect(summary2.hasGap)
    #expect(summary2.maxGapMs == 500)
    #expect(summary2.droppedPackets == 2) // 1 sender + 1 sequence gap
    #expect(summary2.sampleCount == 20)
    #expect(abs((summary2.peakAngularVelocityDegPerSec ?? 0) - 120.0) < 0.01)
}
