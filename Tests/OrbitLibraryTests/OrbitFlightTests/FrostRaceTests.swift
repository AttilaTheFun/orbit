import ShakerWorld
import Testing
@testable import OrbitLibrary

/// The featured race opens one tick after the recorded Jump. Both pilots
/// already have the same launch impulse when the player gets the controls.
@Test func frostRematchKeepsTheSharedTakeoffAndRewardsSteering() throws {
    let world = Expedition(clock: .init(.manual)) { SolarSystem() }
    let start = 217
    for input in FlightTour.inputs.prefix(start) { world.advance(input) }
    let launch = world.state
    try #require(launch.firstTransfer && launch.ground == nil)
    try #require(world.recording.input(at: start - 1)?.jump == true)
    var touchdown: Int?
    for input in FlightTour.inputs.dropFirst(start) {
        world.advance(input)
        if touchdown == nil && world.state.ground == .frost { touchdown = world.tick }
    }
    let finish = try #require(touchdown)
    let shared = try FlightLink.read(FlightLink.fragment(world.recording, start: start))
    try #require(shared.canRace && shared.start == start)

    // Keep the full opponent returned by branch() for the next attempt.
    var opponent = shared.recording
    func race(_ steer: (Int) -> SIMD2<Float>) throws -> (planet: PlanetID?, results: [FlightEcho.Split]) {
        try world.load(opponent)
        world.seek(to: shared.start)
        try #require(world.state == launch)
        let echo = try #require(FlightEcho(world))
        #expect(echo.start == start && echo.sample(at: start)?.position == launch.position)
        opponent = world.branch()
        var results: [FlightEcho.Split] = []
        var arrival: Int?
        for tick in start..<(start + 10 * Flight.tickRate) {
            world.advance(.init(move: arrival == nil ? steer(tick - start) : .zero))
            if arrival == nil && world.state.ground != nil { arrival = world.tick }
            if let result = echo.advancePlayer(world.state, at: world.tick) {
                let landed = try #require(arrival)
                #expect(world.tick == max(finish, landed))
                results.append(result)
            }
            if arrival != nil && world.tick > finish + Flight.tickRate / 2 { break }
        }
        #expect(opponent == shared.recording)
        if world.state.ground == .frost {
            let landing = try #require(arrival)
            #expect(results == [.init(planet: .frost, delta: landing - finish)])
        }
        return (world.state.ground, results)
    }

    let coast = try race { _ in .zero }
    #expect(coast.planet == .frost && coast.results == [.init(planet: .frost, delta: 0)])

    // Allow a third of a second to react, then slide the stick forward.
    let push = try race { tick in
        let elapsed = max(0, tick - Flight.tickRate / 3)
        return [0, min(1, Float(elapsed) / Float(Flight.tickRate / 8))]
    }
    #expect(push.planet == .frost)
    let win = try #require(push.results.first)
    #expect(win.delta < 0)

    let wide = try race { _ in [1, 0] }
    #expect(wide.planet != .frost && wide.results.isEmpty)
    let rematch = try race { _ in .zero }
    #expect(rematch.planet == coast.planet && rematch.results == coast.results)
}
