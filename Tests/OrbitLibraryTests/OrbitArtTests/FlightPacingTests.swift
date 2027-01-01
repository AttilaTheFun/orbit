import Testing
@testable import OrbitLibrary

@Test func guidedPacingUsesSubmissionIntervalsAndWaitsForTheLastCommand() throws {
    var clock = FlightPacing()
    var flight = Flight()
    clock.prepare(watching: false, complete: false)
    clock.submitted(at: 1, flight: flight, width: 10, height: 10, samples: 1)
    clock.prepare(watching: true, complete: false)
    clock.submitted(at: 5, flight: flight, width: 0, height: 100, samples: 4)
    clock.submitted(at: 8, flight: flight, width: 200, height: 100, samples: 4)
    clock.submitted(at: 8.015625, flight: flight, width: 200, height: 100, samples: 4)
    clock.completed(success: true)
    flight.step(.init())
    clock.submitted(at: 8.0625, flight: flight, width: 160, height: 80, samples: 4)
    clock.completed(success: true)
    clock.completed(success: true)
    for input in FlightTour.inputs.dropFirst() {
        flight.step(input)
        if flight.reachedDawn { break }
    }
    try #require(flight.reachedDawn)
    clock.prepare(watching: false, complete: true)
    clock.submitted(at: 52, flight: flight, width: 160, height: 80, samples: 1)
    #expect(clock.stopped)
    let waiting = clock.takeReport()
    #expect(waiting == nil)
    clock.completed(success: true)
    let result = clock.takeReport()
    let report = try #require(result)
    #expect(report.status == .complete)
    #expect(report.frames == 4 && report.gpuCompleted == 4)
    #expect(report.gpuPending == 0 && report.gpuErrors == 0)
    #expect(report.flightSeconds == 44)
    #expect(report.frameTicks == [0, 0, 1, flight.tick])
    #expect(report.intervalsMs == [15.625, 46.875, 43_937.5])
    #expect(report.won && report.failures == 0 && report.voices == 6)
    #expect(report.stages == ["launch", "dawn"])
    #expect(report.targets == [
        .init(frame: 0, tick: 0, width: 200, height: 100, samples: 4),
        .init(frame: 2, tick: 1, width: 160, height: 80, samples: 4),
        .init(frame: 3, tick: flight.tick, width: 160, height: 80, samples: 1),
    ])
    let second = clock.takeReport(expired: true)
    #expect(second == nil)
}

@Test func interruptedFlightDoesNotRestartOrSwallowFailedCompletions() throws {
    var clock = FlightPacing()
    clock.prepare(watching: true, complete: false)
    clock.submitted(at: 2, flight: Flight(), width: 10, height: 10, samples: 1)
    clock.prepare(watching: false, complete: false)
    clock.prepare(watching: true, complete: false)
    clock.submitted(at: 3, flight: Flight(), width: 10, height: 10, samples: 1)
    #expect(!clock.measuring && clock.stopped)
    var failed = clock
    var expired = clock
    clock.completed(success: true)
    let interrupted = clock.takeReport()
    let interruption = try #require(interrupted)
    #expect(interruption.status == .interrupted && interruption.frames == 1)
    failed.completed(success: false)
    let error = failed.takeReport()
    let failure = try #require(error)
    #expect(failure.status == .gpuError && failure.gpuErrors == 1 && failure.gpuCompleted == 0)
    let drained = expired.takeReport(expired: true)
    let timeout = try #require(drained)
    #expect(timeout.status == .drainTimeout && timeout.gpuPending == 1)
    expired.completed(success: true)
    let second = expired.takeReport()
    #expect(second == nil)
}

@Test func pacingEndsWhenTheWatchDoesNotReachDawn() throws {
    var clock = FlightPacing()
    clock.prepare(watching: true, complete: false)
    for time in [5.0, 120.0] {
        clock.submitted(at: time, flight: Flight(), width: 10, height: 10, samples: 1)
        clock.completed(success: true)
    }
    let result = clock.takeReport()
    let timeout = try #require(result)
    #expect(timeout.status == .timeout && timeout.flightSeconds == 115)
}
