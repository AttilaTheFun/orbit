import ShakerGeometry
import ShakerWorld
import Testing
@testable import OrbitLibrary

private func power(_ device: inout GravitySound, frames: Int = 400) -> StereoFrame {
    var sum = StereoFrame.zero
    for _ in 0..<frames {
        let frame = device.sample(rate: 1, air: 0)
        sum += frame * frame
    }
    return sum
}

@Test func aDeadDeviceAndAMissedWaveMakeNoContact() {
    var flight = Flight()
    flight.energy = 0
    flight.step(.init(action: true, tool: .tether))
    var device = GravitySound()
    device.follow(flight, resuming: false)
    #expect(power(&device) == .zero)

    flight = Flight()
    flight.ground = .chime
    flight.checkpoint = .chime
    flight.goal = .eclipse
    flight.countermelody = Countermelody()
    let ring = PulseTrial().ring(0, on: flight.planet(.chime))
    flight.position = ring.center
    var caught = flight
    caught.countermelody?.pulse.sustainUntil = 60
    flight.step(.init(action: true))
    caught.step(.init(action: true))
    #expect(flight.toolTarget != nil && flight.countermelody?.pulse.completed == 0)
    #expect(caught.countermelody?.pulse.completed == 1)
    device.follow(flight, resuming: false)
    #expect(power(&device) == .zero)
    device.follow(caught, resuming: false)
    #expect(power(&device).x > 0)
}

@Test func gravityContactTracksTheLineAndLetsGoOnItsLastSide() {
    for tool: GravityTool in [.anchor, .tether] {
        var flight = Flight()
        flight.tool = tool
        flight.toolTarget = flight.position + flight.right * 2
        var device = GravitySound()
        device.follow(flight, resuming: false)
        let catchPower = power(&device)
        var resumed = GravitySound()
        resumed.follow(flight, resuming: true)
        #expect(catchPower.y > 5 * catchPower.x)
        #expect(catchPower.y > 10 * power(&resumed).y)

        flight.forward = -flight.forward
        device.follow(flight, resuming: false)
        _ = power(&device, frames: 4_800)
        let holding = power(&device)
        #expect(holding.x > 5 * holding.y)
        let active = flight
        flight.release()
        device.follow(flight, resuming: false)
        let tail = power(&device)
        #expect(tail.x > 5 * tail.y && tail.x > holding.x)
        device.follow(active, resuming: false)
        device.follow(flight, resuming: false)
        _ = power(&device)
        var bounce = device
        bounce.follow(active, resuming: false)
        bounce.follow(flight, resuming: false)
        #expect(power(&device) == power(&bounce))
        _ = power(&device, frames: 4_800)
        #expect(power(&device) == .zero)
    }
}

@Test func tetherTensionBuildsAndLowPowerWeakensTheMotor() {
    func held(_ tension: Float, energy: Float) -> Float {
        var flight = Flight()
        flight.tool = .tether
        flight.toolTarget = flight.position + flight.up * 5
        flight.toolAcceleration = flight.up * tension
        flight.energy = energy
        var device = GravitySound()
        device.follow(flight, resuming: true)
        return power(&device, frames: 6_000).x
    }
    let taut = held(40, energy: 1)
    #expect(taut > 4 * held(0, energy: 1))
    #expect(taut > 2 * held(40, energy: 0.02))
}

@Test func gravityPlaybackBranchesFromAHeldFieldAndKeepsMixHeadroom() {
    let world = Expedition(clock: .init(.manual)) { SolarSystem() }
    var flight = Flight()
    flight.lit = Set(PlanetID.allCases)
    world.restore(flight)
    var score = OrbitScore()
    var split = OrbitScore()
    var a = [Int16](), b = [Int16]()
    for tick in 0..<120 {
        let tool = GravityTool.allCases[(tick / 8) % 4]
        world.advance(.init(action: tick % 8 != 7, tool: tool))
        score.follow(world.state)
        split.follow(world.state)
        score.render(frames: OrbitScore.framesPerTick, into: &a)
        split.render(frames: 49, into: &b)
        split.render(frames: OrbitScore.framesPerTick - 49, into: &b)
    }
    #expect(a == b)
    #expect(a.allSatisfy { abs(Int($0)) < 24_000 })

    world.seek(to: 5)
    #expect(world.state.toolTarget != nil)
    world.branch()
    score.reset(to: world.state)
    var clean = OrbitScore()
    clean.reset(to: world.state)
    a.removeAll()
    b.removeAll()
    for _ in 0..<24 {
        world.advance(.init())
        score.follow(world.state)
        clean.follow(world.state)
        score.render(frames: OrbitScore.framesPerTick, into: &a)
        clean.render(frames: OrbitScore.framesPerTick, into: &b)
    }
    #expect(a == b && a.contains { $0 != 0 })
}
