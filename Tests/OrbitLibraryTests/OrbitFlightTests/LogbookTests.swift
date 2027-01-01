import Foundation
import ShakerWorld
import Testing
@testable import OrbitLibrary

@MainActor @Test func orbitCopiesKeepIndependentCheckpointsAndTheOriginalContinue() throws {
    let suite = "OrbitTests-" + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let installed = "1:12:20:1"
    let copy = "1:13:20:1"
    let replacement = "1:13:20:2" // Same device and inode, new birth time.
    let key = "orbit-lost-chord-log-v1"
    let world = World(clock: .init(.manual)) { SolarSystem() }
    world.advance(.init(jump: true))
    let earlier = world.recording
    let bytes = try FlightArchive(earlier).data()
    let previous = "1\nMeadow\n" + String(decoding: bytes, as: UTF8.self)
    defaults.set(previous, forKey: key)

    let book = Logbook(directory: copy, builtIn: installed, defaults: defaults)
    var log = book.load()
    #expect(log.last == nil && !log.unlocked)
    log.start(world, guided: false, trials: false)
    for input in FlightTour.inputs {
        world.advance(input)
        if log.capture(world, watching: false, save: { book.save($0) }) { break }
    }
    try #require(log.location == "Frost")
    let newer = world.recording
    #expect(defaults.string(forKey: key) == previous)
    #expect(Logbook(directory: replacement, builtIn: installed, defaults: defaults).load().last == nil)
    var original = Logbook(directory: installed, builtIn: installed, defaults: defaults).load()
    #expect(original.unlocked && original.last == bytes)
    try original.resume(world)
    #expect(world.recording == earlier)
    var reopened = Logbook(directory: copy, builtIn: nil, defaults: defaults).load()
    try reopened.resume(world)
    #expect(world.recording == newer)
    #expect(Logbook(defaults: defaults).load().last == bytes)
}

@Test func beaconSurvivesRestartAndReplayCannotReplaceIt() throws {
    let live = World(clock: .init(.manual)) { SolarSystem() }
    var log = FlightLog()
    log.begin(live.state)
    for input in FlightTour.inputs {
        live.advance(input)
        if log.capture(live, watching: false) { break }
    }
    #expect(live.state.checkpoint == .frost)
    let original = live.state
    let bytes = try #require(log.last)
    let look = World(clock: .init(.manual)) { SolarSystem() }
    log.begin(look.state)
    for input in FlightTour.inputs {
        look.advance(input)
        _ = log.capture(look, watching: true)
    }
    #expect(log.last == bytes)
    #expect(log.location == "Frost")
    #expect(log.unlocked)
    var cold = FlightLog(take: log.last, unlocked: log.unlocked, location: log.location)
    try cold.resume(look)
    #expect(look.state == original)
    #expect(look.recording == live.recording)
    look.advance(FlightInput(jump: true))
    #expect(look.tick == live.tick + 1)
    #expect(look.state != original && live.state == original)
}

@Test func damagedLocalReplayLeavesCurrentWorldAlone() {
    let live = World(clock: .init(.manual)) { SolarSystem() }
    live.advance(.init(jump: true))
    let state = live.state
    var broken = FlightLog(take: Data("short take".utf8), unlocked: true, location: "Frost")
    #expect(throws: (any Error).self) { try broken.resume(live) }
    #expect(live.state == state)
    #expect(FlightLog(take: Data(repeating: 0, count: 920_000), unlocked: false, location: "Tide").last == nil)
}

@Test func exploreAndListenAfterDawnKeepTheTakeAndEarnedNotesThroughEncore() throws {
    let world = Expedition(clock: .init(.manual)) { SolarSystem() }
    var log = FlightLog()
    let notes: Set<PlanetID> = [.frost, .tide, .ember, .chime]
    world.advance(.init(overtones: Flight.mask(for: notes)))
    for input in FlightTour.inputs.dropFirst() {
        world.advance(input)
        if world.state.reachedDawn { break }
    }
    try #require(world.state.reachedDawn && world.state.canListen)
    let savedDawn = log.capture(world, watching: false)
    #expect(savedDawn)
    let saved = log.profile
    func menu(complete: Bool) -> FlightMenu {
        .pause(complete: complete, listen: world.state.canListen, issue: nil,
               theater: true, afterDawn: world.state.reachedDawn)
    }
    #expect(menu(complete: true).items.contains(.explore))
    #expect(menu(complete: false).items.contains(.listen))
    world.advance(.init(listen: true))
    try #require(world.state.trail?.planet == .meadow)
    let exploring = world.recording
    #expect(menu(complete: false).select(nil, step: -1) == .returnToDawn)
    #expect(menu(complete: true).select(nil, step: 1) == .encore)
    let savedExploration = log.capture(world, watching: false)
    #expect(!savedExploration)
    #expect(log.profile == saved && log.earned == notes)
    world.advance(log.opening(trials: false, encore: true))
    #expect(world.tick == exploring.duration + 1 && world.state.encores == 1)
    #expect(world.state.secrets == notes && world.state.trail == nil)
    #expect(!menu(complete: false).items.contains(.returnToDawn))
    let end = world.state
    world.seek(to: exploring.duration)
    #expect(world.state.trail?.planet == .meadow)
    world.seek(to: end.tick)
    #expect(world.state == end)
}

@Test func secondDawnCheckpointContainsTheClearedTrials() throws {
    let world = World(clock: .init(.manual)) { SolarSystem() }
    var log = FlightLog()
    log.begin(world.state)
    var saves = 0
    for input in FlightTour.countermelody {
        world.advance(input)
        if log.capture(world, watching: false) { saves += 1 }
    }
    #expect(saves >= 6 && saves < 20)
    try log.resume(world)
    #expect(world.state.won && world.state.dawn == 1)
    #expect(world.state.countermelody?.cleared.count == 6)
}

@Test func continueRestoresEachEarnedPlatePearlAndCrestWithoutSavingEveryHold() throws {
    let world = Expedition(clock: .init(.manual)) { SolarSystem() }
    var log = FlightLog()
    log.begin(world.state)
    var stored = ""
    var milestones = [PlanetID]()
    var heldTicks = 0, extraWrites = 0
    for input in FlightTour.countermelody {
        let before = world.state
        world.advance(input)
        var wrote = false
        _ = log.capture(world, watching: false) { candidate in
            stored = candidate.profile
            wrote = true
            return true
        }
        // Compare ticks within a single unfinished trial. Arriving at a
        // beacon or finishing a trial already saves the whole checkpoint.
        guard let id = world.state.trialWorld, id == before.trialWorld,
              let old = before.countermelody, let now = world.state.countermelody else { continue }
        guard old.ice.completed != now.ice.completed || old.current.completed != now.current.completed ||
              old.pulse.completed != now.pulse.completed else {
            if input.action { heldTicks += 1 }
            if wrote { extraWrites += 1 }
            continue
        }
        milestones.append(id)
        var cold = FlightLog(profile: stored)
        let copy = Expedition(clock: .init(.manual)) { SolarSystem() }
        try cold.resume(copy)
        #expect(copy.tick == world.tick)
        #expect(copy.state.trialRings == world.state.trialRings)
        _ = cold.capture(copy, watching: false) { _ in
            Issue.record("Continue wrote the same milestone again")
            return false
        }
    }
    #expect(milestones == [.frost, .frost, .tide, .chime, .chime])
    #expect(heldTicks > 300 && extraWrites == 0)
}

@Test func retryWritesTheFailedBeaconOnceEvenAfterFlyingFarther() throws {
    let world = Expedition(clock: .init(.manual)) { SolarSystem() }
    var log = FlightLog()
    log.start(world, guided: false, trials: false)
    var writes = 0
    var stored = ""
    func save(_ candidate: FlightLog) -> Bool {
        writes += 1
        if writes == 2 { return false }
        stored = candidate.profile
        return true
    }
    for input in FlightTour.inputs {
        world.advance(input)
        _ = log.capture(world, watching: false, save: save)
        if world.state.checkpoint == .tide { break }
    }
    try #require(world.state.checkpoint == .tide && writes == 2)
    #expect(log.saveIssue == .storage)
    #expect(log.location == "Frost" && log.profile == stored)
    let missed = world.recording
    for _ in 0..<120 {
        world.advance(.init())
        _ = log.capture(world, watching: false, save: save)
    }
    #expect(writes == 2)
    log.retry(save: save)
    log.retry(save: save)
    #expect(writes == 3 && log.saveIssue == nil && log.location == "Tide")
    var cold = FlightLog(profile: stored)
    try cold.resume(world)
    #expect(world.recording == missed)
}

@Test func aLaterSaveOrANewFlightRetiresAnUnwrittenCheckpoint() throws {
    let world = Expedition(clock: .init(.manual)) { SolarSystem() }
    for restart in [false, true] {
        var log = FlightLog()
        log.start(world, guided: false, trials: false)
        for input in FlightTour.inputs {
            world.advance(input)
            guard log.capture(world, watching: false, save: { $0.location != "Frost" }) else { continue }
            if world.state.checkpoint == .frost {
                try #require(log.saveIssue == .storage && log.last == nil && log.location.isEmpty)
                if restart {
                    log.start(world, guided: true, trials: false)
                    break
                }
            }
            if world.state.checkpoint == .tide { break }
        }
        #expect(log.saveIssue == nil)
        #expect(log.location == (restart ? "" : "Tide"))
        log.retry { _ in Issue.record("An old retry replaced a newer flight"); return true }
    }
}

@Test func oversizedFlightWarnsWithoutWritingTheOldBeaconAgain() throws {
    let world = Expedition(clock: .init(.manual)) { SolarSystem() }
    var log = FlightLog()
    log.start(world, guided: false, trials: false)
    for input in FlightTour.inputs {
        world.advance(input)
        if log.last == nil { _ = log.capture(world, watching: false) }
        if world.state.checkpoint == .tide { break }
    }
    try #require(world.state.checkpoint == .tide && log.location == "Frost")
    let saved = try #require(log.last)
    // A device change every tick also exceeds the compact representation.
    for tick in 0..<10_000 {
        world.advance(.init(tool: tick.isMultiple(of: 2) ? .anchor : .repel))
    }
    let changed = log.capture(world, watching: false) { _ in
        Issue.record("A stale checkpoint was written again")
        return false
    }
    #expect(changed)
    #expect(log.saveIssue == .tooLarge)
    #expect(log.location == "Frost" && log.last == saved)
    log.retry { _ in Issue.record("An oversized flight cannot be retried"); return false }
}

@Test func oversizedTideCheckpointLeavesTheFailedFrostSaveAvailableForRetry() throws {
    let world = Expedition(clock: .init(.manual)) { SolarSystem() }
    var log = FlightLog()
    log.start(world, guided: false, trials: false)
    var refused: String?
    for input in FlightTour.inputs {
        world.advance(input)
        _ = log.capture(world, watching: false) { refused = $0.profile; return false }
        if world.state.objective == .pearl { break }
    }
    let frost = try #require(refused)
    try #require(world.state.objective == .pearl && log.saveIssue == .storage)

    // Fill the take before catching the pearl. The next beacon will not fit
    // even with packed controls, but Frost is still a valid checkpoint.
    for tick in 0..<10_000 {
        world.advance(.init(tool: tick.isMultiple(of: 2) ? .anchor : .repel))
    }
    var pilot = FlightTour()
    for _ in 0..<600 where world.state.checkpoint != .tide {
        world.advance(pilot.input(for: world.state))
    }
    try #require(world.state.checkpoint == .tide)
    _ = log.capture(world, watching: false) { _ in
        Issue.record("An oversized checkpoint triggered an automatic retry")
        return false
    }
    #expect(log.saveIssue == .storage && log.last == nil)
    log.retry { candidate in
        #expect(candidate.profile == frost)
        return true
    }
    #expect(log.saveIssue == .tooLarge && log.location == "Frost")
    #expect(log.profile == frost)
    try log.resume(world)
    #expect(world.state.checkpoint == .frost)
}
