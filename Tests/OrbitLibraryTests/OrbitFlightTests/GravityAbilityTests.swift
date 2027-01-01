import Foundation
import ShakerGeometry
import ShakerWorld
import Testing
@testable import OrbitLibrary

@MainActor @Test func liftChangesOneTakeoffWithoutChangingTheInspectorOrTheForwardBoost() {
    var flight = Flight()
    flight.apply(.init(property: .jumpSpeed, value: 6))
    let jump = FlightInput(jump: true)
    var calls = 0
    @MainActor func press() -> FlightInput {
        flight.activatingJump(jump) { _, _, _, airborne, base in
            calls += 1
            #expect(airborne == 0 && base == 6)
            return (1.5, base + 2)
        }
    }
    let command = press()
    #expect(command == FlightInput(jump: true, boost: 1.5, lift: 8))
    var regular = flight
    regular.step(.init(jump: true, boost: 1.5))
    flight.step(command)
    #expect(flight.guided && flight.jumpSpeed == 6)
    #expect((flight.velocity - regular.velocity - regular.normal * 2).length < 0.001)
    #expect(press() == jump)
    #expect(calls == 1)
}

@MainActor @Test func invalidOrUnchangedLiftKeepsOrdinaryJumpsAndAirDashesIntact() {
    var flight = Flight()
    let jump = FlightInput(jump: true)
    for invalid: Float in [.nan, .infinity, 1.99, 14.01] {
        let input = flight.activatingJump(jump) { _, _, _, _, _ in (0, invalid) }
        #expect(input == jump)
        #expect(FlightInput(jump: true, lift: invalid).sanitized == jump)
    }
    let ordinary = flight.activatingJump(jump) { _, _, _, _, base in (0, base) }
    #expect(ordinary == jump)
    flight.step(ordinary)
    flight.step(.init())
    let dash = flight.activatingJump(jump) { _, _, _, _, _ in (3, 9) }
    #expect(dash == FlightInput(jump: true, airImpulse: 3))
    #expect(FlightInput(jump: true, airImpulse: 3, lift: 9).sanitized == dash)
    #expect(FlightInput(lift: 7).sanitized == FlightInput())
}

@Test func unusedLiftExpiresWithoutMovingThePilotInMidair() {
    var flight = Flight()
    flight.step(.init(jump: true))
    flight.step(.init())
    var normal = flight
    flight.step(.init(jump: true, lift: 14))
    normal.step(.init(jump: true))
    #expect(flight.velocity == normal.velocity)
    for _ in 0..<20 {
        flight.step(.init())
        normal.step(.init())
    }
    #expect(flight.ground == nil && flight == normal)
}

@MainActor @Test func liftSurvivesBufferedTouchdownReplayAndBranching() throws {
    let world = Expedition(clock: .init(.manual)) { SolarSystem() }
    world.advance(.init(jump: true))
    for _ in 0..<360 where world.state.ground == nil { world.advance(.init()) }
    try #require(world.state.ground == .frost)
    world.seek(to: world.tick - 3)
    let before = world.state
    let press = before.activatingJump(.init(jump: true)) { _, _, _, air, base in
        #expect(air == 1)
        return (0, base + 2)
    }
    world.advance(press)
    world.advance(.init())
    world.advance(.init())
    try #require(world.state.ground == .frost)
    world.advance(.init())
    let lifted = world.state
    try #require(lifted.ground == nil)
    let take = world.recording
    let link = try FlightLink.read(FlightLink.fragment(take, start: before.tick))
    #expect(link.start == before.tick && link.recording == take)
    try world.load(link.recording)
    world.seek(to: take.duration)
    #expect(world.state == lifted)
    world.seekToLastJump()
    #expect(world.state == before)
    world.advance(.init(jump: true))
    for _ in 0..<3 { world.advance(.init()) }
    let ordinary = world.state
    #expect((lifted.velocity - ordinary.velocity - ordinary.normal * 2).length < 0.001)
}

@MainActor @Test func aLiveMidairAbilityIsOneRecordedImpulsePerPress() throws {
    let world = World(clock: .init(.manual)) { SolarSystem() }
    var calls = 0
    let ability: @MainActor (Float, Float, Float, Float) -> Float = { speed, gravity, energy, airborne in
        calls += 1
        #expect(speed >= 0 && gravity > 0 && energy > 0)
        return 3 * energy * airborne
    }
    let jump = FlightInput(jump: true)
    let untouched = world.state.activating(jump, using: ability)
    #expect(untouched == jump)
    world.advance(untouched)
    for _ in 0..<110 { world.advance(.init()) }
    let current = world.state
    #expect(current.ground == nil)
    let impulse = current.activating(jump, using: ability)
    #expect(impulse.airImpulse == 3 && impulse.boost == nil)
    var coasting = current
    coasting.step(jump)
    world.advance(impulse)
    #expect(dot(world.state.velocity - coasting.velocity, current.forward) > 2.97)
    for _ in 0..<6 {
        let held = world.state.activating(jump, using: ability)
        #expect(held.airImpulse == nil)
        world.advance(held)
    }
    #expect(calls == 2)
    let copy = World(clock: .init(.manual)) { SolarSystem() }
    try copy.load(FlightArchive.read(FlightArchive(world.recording).data()))
    copy.seek(to: world.tick)
    #expect(copy.state == world.state)
}

@MainActor @Test func invalidAndZeroAbilitiesLeaveOldControlsIntact() {
    var state = Flight()
    let jump = FlightInput(jump: true)
    #expect(state.activating(jump, using: gravityV1) == jump)
    for invalid: Float in [.nan, .infinity, -13, 12.01] {
        #expect(state.activating(jump, using: { _, _, _, _ in invalid }) == jump)
    }
    let takeoff = state.activating(jump, using: { _, _, _, air in 2 * (1 - air) })
    #expect(takeoff.boost == 2 && takeoff.airImpulse == nil)
    state.step(jump)
    for _ in 0..<257 { state.step(.init()) }
    state.step(state.activating(jump, using: { _, _, _, _ in 0.01 }))
    for _ in 0..<13 { state.step(.init()) }
    #expect(state.ground == .frost)
}

@MainActor @Test func lastJumpPreservesOpeningSettingsAndSkipsAMidairImpulse() throws {
    let world = Expedition(clock: .init(.manual)) { SolarSystem() }
    var log = FlightLog()
    log.start(world, guided: false, trials: false, settings: [.init(property: .walkSpeed, value: 7)])
    let launch = world.state
    world.advance(.init(jump: true))
    for _ in 0..<110 { world.advance(.init()) }
    let boost = world.state.activating(.init(jump: true), using: { _, _, _, air in 4 * air })
    try #require(boost.airImpulse == 4)
    world.advance(boost)
    let end = world.state
    let take = try FlightArchive.read(FlightArchive(world.recording).data())
    try world.load(take)
    world.seek(to: take.duration)
    world.seekToLastJump()
    #expect(world.state == launch && world.state.walkSpeed == 7)
    #expect(world.recording == take)

    // Branch with a new ability, then swap back to the original take.
    world.advance(world.state.activating(.init(jump: true), using: { _, _, _, _ in 2 }))
    #expect(world.recording.input(at: launch.tick)?.boost == 2)
    try world.load(take)
    world.seek(to: take.duration)
    #expect(world.state == end)
}

@Test func lastJumpFindsTheBufferedPressBeforeTouchdown() throws {
    let world = Expedition(clock: .init(.manual)) { SolarSystem() }
    world.advance(.init(jump: true))
    for _ in 0..<360 where world.state.ground == nil { world.advance(.init()) }
    try #require(world.state.ground == .frost)
    world.seek(to: world.tick - 3)
    let before = world.state
    world.advance(.init(jump: true))
    world.advance(.init())
    world.advance(.init())
    try #require(world.state.ground == .frost)
    world.advance(.init())
    try #require(world.state.ground == nil)
    world.seekToLastJump()
    #expect(world.state == before)
    world.seekToLastJump()
    #expect(world.tick == 0)
}
