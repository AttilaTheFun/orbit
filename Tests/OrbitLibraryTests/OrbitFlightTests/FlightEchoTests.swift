import ShakerGeometry
import ShakerWorld
import Testing
@testable import OrbitLibrary

@Test func joiningFromZeroKeepsTheRouteAndTuningButLeavesControlsToThePilot() throws {
    let world = Expedition(clock: .init(.manual)) { SolarSystem() }
    var log = FlightLog()
    log.start(world, guided: false, trials: true, settings: [
        .init(property: .jumpSpeed, value: 7, planet: .meadow),
        .init(property: .gravity, value: 4.25, planet: .frost)
    ])
    let opening = world.state
    world.advance(.init(action: true))
    for _ in 1..<(Flight.tickRate / 2 - 1) { world.advance(.init()) }
    #expect(!FlightLink(recording: world.recording, start: 0).canRace)
    world.advance(.init())
    let link = try FlightLink.read(FlightLink.fragment(world.recording, start: 0))
    #expect(link.canRace)
    #expect(link.start == 0)
    try world.load(link.recording)
    world.seek(to: link.recording.firstPilotTick)
    #expect(world.tick == 3)
    #expect(world.state == opening)
    #expect(world.state.countermelody != nil)
    #expect(world.state.jumpSpeed == 7)
    let echo = try #require(FlightEcho(world))
    let original = world.branch()
    #expect(echo.start == 3)
    #expect(original.input(at: 3)?.action == true)
    #expect(world.recording.input(at: 3) == nil)
}

@Test func openingNeverSkipsIdleOrMixedInput() {
    for input in [FlightInput(), .init(jump: true, overtones: 1),
                  .init(move: [1, 0], countermelody: true),
                  .init(action: true, tune: .init(property: .gravity, value: 4.25, planet: .frost))] {
        let world = Expedition(clock: .init(.manual)) { SolarSystem() }
        world.advance(input)
        world.advance(.init(tune: .init(property: .jumpSpeed, value: 7, planet: .meadow)))
        #expect(world.recording.firstPilotTick == 0)
    }
}

private func frostTake(wait: Int = 0) throws -> Expedition {
    let world = Expedition(clock: .init(.manual)) { SolarSystem() }
    for _ in 0..<wait { world.advance(.init()) }
    world.advance(.init(jump: true))
    for _ in 0..<360 where world.state.ground == nil { world.advance(.init()) }
    try #require(world.state.ground == .frost)
    return world
}

@Test func echoReportsOneSignedSplitWhenBothPilotsHaveLanded() throws {
    for (originalWait, wait) in [(240, 0), (0, 240), (0, 0), (0, 2_400)] {
        let world = try frostTake(wait: originalWait)
        let oldLanding = world.tick
        world.seek(to: 0)
        let echo = try #require(FlightEcho(world))
        _ = world.branch()
        // A look ahead and back in Theater must not reveal a future result.
        if originalWait > wait {
            _ = echo.sample(at: oldLanding)
            _ = echo.sample(at: 0)
        }
        var landing: Int?
        var splits: [FlightEcho.Split] = []
        var reported: Int?
        for _ in 0..<(max(wait, originalWait) + 360) {
            world.advance(.init(jump: world.tick == wait))
            if landing == nil && world.state.ground == .frost { landing = world.tick }
            if let split = echo.advancePlayer(world.state, at: world.tick) {
                splits.append(split)
                reported = world.tick
            }
            if world.tick.isMultiple(of: 13) { _ = echo.sample(at: world.tick) }
        }
        let arrival = try #require(landing)
        let delta = arrival - oldLanding
        #expect(delta.signum() == (wait - originalWait).signum())
        if delta > 10 * Flight.tickRate {
            #expect(splits.isEmpty)
        } else {
            #expect(splits == [.init(planet: .frost, delta: delta)])
            #expect(reported == max(arrival, oldLanding))
        }
    }
}

@Test func echoCountsTheRetryTimeButSkipsTheWrongWorldAndReset() throws {
    let world = try frostTake()
    let prior = world.tick
    world.seek(to: 0)
    let echo = try #require(FlightEcho(world))
    _ = world.branch()
    var results: [FlightEcho.Split] = []
    func fly(_ input: FlightInput) {
        world.advance(input)
        if let result = echo.advancePlayer(world.state, at: world.tick) { results.append(result) }
    }
    fly(.init(jump: true))
    for _ in 0..<600 where world.state.ground == nil { fly(.init(move: [1, 0])) }
    try #require(world.state.ground == .tide)
    fly(.init(reset: true))
    #expect(world.state.ground == .meadow && results.isEmpty)
    fly(.init(jump: true))
    for _ in 0..<360 where world.state.ground == nil { fly(.init()) }
    try #require(world.state.ground == .frost)
    #expect(results == [.init(planet: .frost, delta: world.tick - prior)])
}

@Test func eclipseEchoFinishesOnMeadowFromAMidairBranch() throws {
    let world = Expedition(clock: .init(.manual)) { SolarSystem() }
    var departure: Int?
    for input in FlightTour.inputs {
        world.advance(input)
        if departure == nil, world.state.guided, world.state.goal == .eclipse { departure = world.tick }
        if departure != nil && world.state.ground == .meadow { break }
    }
    let start = try #require(departure)
    try #require(world.state.ground == .meadow)
    world.seek(to: start)
    let echo = try #require(FlightEcho(world))
    let take = world.branch()
    var results: [FlightEcho.Split] = []
    while let input = take.input(at: world.tick) {
        world.advance(input)
        if let split = echo.advancePlayer(world.state, at: world.tick) { results.append(split) }
    }
    #expect(results == [.init(planet: .meadow, delta: 0)])
}

@Test func echoKeepsTheOriginalJumpWhenThePlayerBranches() throws {
    let world = Expedition(clock: .init(.manual)) { SolarSystem() }
    #expect(FlightEcho(world) == nil)
    world.advance(.init(tune: .init(property: .jumpSpeed, value: 6)))
    for _ in 0..<40 { world.advance(.init()) }
    let start = world.tick
    let before = world.state
    world.advance(.init(jump: true, boost: 1.5, lift: 8))
    let takeoff = world.state
    for _ in 0..<30 { world.advance(.init()) }
    world.advance(.init(jump: true, airImpulse: 3))
    for _ in 0..<70 { world.advance(.init(move: [0.4, 0], turn: 0.5)) }
    let finish = world.state
    let take = world.recording
    #expect(FlightEcho(world) == nil)

    world.seek(to: start)
    let echo = try #require(FlightEcho(world))
    #expect(echo.start == start && echo.end == take.duration)
    #expect(world.state == before && world.recording == take)
    let original = world.branch()
    #expect(original == take)
    world.advance(.init(jump: true))
    #expect((takeoff.velocity - world.state.velocity).length > 2)
    let player = world.state
    let branch = world.recording

    #expect(echo.sample(at: start - 1) == nil)
    let first = try #require(echo.sample(at: start))
    #expect(first.position == before.position && first.trail == [before.position] && first.fade == 0)
    let lifted = try #require(echo.sample(at: start + 1))
    #expect(lifted.position == takeoff.position && lifted.up == takeoff.up)
    #expect(lifted.fade > 0 && lifted.fade < 1)
    #expect(echo.sample(at: start + 40)?.fade == 1)
    #expect(echo.sample(at: echo.end - 1)?.fade == lifted.fade)
    let last = try #require(echo.sample(at: echo.end))
    #expect(last.tick == take.duration && last.fade == 0)
    #expect(last.position == finish.position && last.up == finish.up && last.forward == finish.forward)
    #expect(echo.sample(at: echo.end + 1) == nil)
    #expect(world.state == player && world.recording == branch && world.tick == start + 1)
}

@Test func echoTrailUsesSimulationTicksAcrossSparseAndBackwardSeeks() throws {
    let world = Expedition(clock: .init(.manual)) { SolarSystem() }
    // Begin within a held control, after restoring a nonzero simulation tick.
    for _ in 0..<37 { world.advance(.init()) }
    world.restore(world.state)
    for _ in 0..<650 { world.advance(.init(turn: 0.3)) }
    world.seek(to: 50)
    let continuous = try #require(FlightEcho(world))
    let scrubbed = try #require(FlightEcho(world))
    let start = continuous.start
    var reference = [FlightEchoSample]()
    for tick in start...continuous.end {
        reference.append(try #require(continuous.sample(at: tick)))
    }
    let full = reference[120]
    #expect(full.trail.count == 12 && full.trail.last == full.position)
    #expect(full.trail.first == reference[60].position)
    for offset in [600, 510, 240, 0, 120, 120, 121, 490, 239, 599] {
        let actual = try #require(scrubbed.sample(at: start + offset))
        #expect(actual == reference[offset])
        world.seek(to: start + offset)
        #expect(actual.position == world.state.position && actual.forward == world.state.forward)
    }
}

@Test func echoTrailBreaksAtBeaconsAndRetriesEvenWhenSkippingTheResetTick() throws {
    let world = Expedition(clock: .init(.manual)) { SolarSystem() }
    for command in FlightTour.inputs.prefix(700) {
        world.advance(command)
        if world.state.checkpoint == .frost { break }
    }
    try #require(world.state.checkpoint == .frost)
    let bell = world.tick
    let beacon = world.state.position
    world.advance(.init(jump: true))
    for _ in 0..<75 { world.advance(.init()) }
    world.advance(.init(reset: true))
    let retry = world.tick
    let landing = world.state.position
    for _ in 0..<12 { world.advance(.init(reset: true)) }

    world.seek(to: bell - 20)
    let echo = try #require(FlightEcho(world))
    _ = world.branch()
    #expect(echo.sample(at: bell)?.trail == [beacon])
    let after = try #require(echo.sample(at: retry + 6))
    #expect(after.trail.first == landing && after.trail.count > 1)
    #expect(echo.sample(at: retry)?.trail == [landing])
    #expect(echo.sample(at: retry + 6) == after)
}
