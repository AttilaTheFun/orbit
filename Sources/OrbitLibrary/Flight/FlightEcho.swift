import ShakerGeometry
import ShakerWorld

extension Recording where State == Flight {
    /// FlightLog.start records the route and opening inspector values as
    /// individual inputs before the pilot takes control. A branch at zero
    /// would otherwise cut those out of the new take.
    var firstPilotTick: Int {
        var tick = 0
        let limit = 1 + PlanetID.allCases.count * FlightTuning.Property.allCases.count
        for control in controls.prefix(limit) {
            guard control.time == tick else { break }
            let input = control.value
            if tick == 0, input.countermelody == true || input.overtones != nil,
               input == FlightInput(countermelody: input.countermelody, overtones: input.overtones) {
                tick += 1
            } else if let tuning = input.tune, input == FlightInput(tune: tuning) {
                tick += 1
            } else { break }
        }
        return tick
    }
}

extension FlightLink {
    var canRace: Bool {
        FlightEcho.available(from: start == 0 ? recording.firstPilotTick : start, through: recording.duration)
    }
}

struct FlightEchoSample: Equatable, Sendable {
    let position, up, forward: Vector3
    let trail: [Vector3]
    let tick: Int
    let fade: Float
}

/// Capture the old take just before branching. Playback starts at the
/// branch snapshot, even when the original flight is already minutes old.
final class FlightEcho {
    static func available(from tick: Int, through end: Int) -> Bool {
        end - tick >= Flight.tickRate / 2
    }

    struct Split: Equatable, Sendable {
        let planet: PlanetID
        /// Player minus recording, in simulation ticks. Negative means earlier.
        let delta: Int
    }

    private struct Crossing {
        var target: PlanetID?
        var landing: Int?

        mutating func observe(_ flight: Flight, at tick: Int) {
            guard landing == nil else { return }
            if let ground = flight.ground {
                // Respawning also resets landingAge, but puts the pilot back
                // at the departure checkpoint. A miss leaves time running.
                if ground == target && flight.landingAge == 0 { landing = tick }
                else { target = nil }
            } else if flight.launchWorld == flight.checkpoint && !flight.won {
                target = flight.goal == .eclipse ? .meadow : flight.goal
            }
        }
    }

    let start: Int
    let end: Int
    private let take: Recording<Flight>
    private let playback = Expedition(clock: .init(.manual)) { SolarSystem() }
    private var feet: [Vector3]
    private let lap: Int
    private var player = Crossing()
    private var original = Crossing()
    private var playerTick: Int
    private var reported = false

    init?(_ world: Expedition) {
        guard world.tick < world.recording.duration else { return nil }
        start = world.tick
        end = world.recording.duration
        take = world.recording
        feet = [world.state.position]
        lap = world.state.encores
        playerTick = start
        player.observe(world.state, at: start)
        original = player
        playback.restore(world.state)
    }

    /// Called once after each live step, independent of rendering or Theater seeks.
    func advancePlayer(_ flight: Flight, at tick: Int) -> Split? {
        guard tick > playerTick, tick - end <= 10 * Flight.tickRate else { return nil }
        playerTick = tick
        let target = min(tick, end) - start
        if target > playback.recording.duration { advance(to: target) }
        guard !reported, flight.encores == lap else { return nil }
        player.observe(flight, at: tick)
        guard let arrival = player.landing, let prior = original.landing, prior <= tick,
              let planet = player.target, planet == original.target else { return nil }
        reported = true
        return Split(planet: planet, delta: arrival - prior)
    }

    private func advance(to target: Int) {
        let span = Flight.tickRate / 2
        // Rebuild just the visible trail on a scrub. World seeks to its
        // nearest cached checkpoint, or the last tick we've simulated.
        if target < playback.tick || target - playback.tick > span {
            playback.seek(to: max(0, target - span))
            feet = [playback.state.position]
        }
        while playback.tick < target {
            let sourceTick = start + playback.tick
            guard let input = take.input(at: sourceTick) else { return }
            let checkpoint = playback.state.checkpoint
            let failures = playback.state.failures
            let encores = playback.state.encores
            // Advance would branch again after a rewind and discard our seek points.
            if playback.tick < playback.recording.duration {
                playback.seek(to: playback.tick + 1)
            } else {
                playback.advance(input)
                // Only newly simulated ticks can set the original finish.
                if playback.state.encores == lap {
                    original.observe(playback.state, at: sourceTick + 1)
                }
            }
            if playback.tick < target - span { continue }
            // A retry can teleport back to the very same checkpoint.
            let retry = input.reset && take.input(at: sourceTick - 1)?.reset != true
            if retry || playback.state.checkpoint != checkpoint ||
                playback.state.failures != failures || playback.state.encores != encores {
                feet.removeAll(keepingCapacity: true)
            }
            if feet.count > span { feet.removeFirst() }
            feet.append(playback.state.position)
        }
    }

    func sample(at tick: Int) -> FlightEchoSample? {
        guard (start...end).contains(tick) else { return nil }
        let target = tick - start
        advance(to: target)
        guard playback.tick == target else { return nil }

        // Space points in simulation time, independent of display cadence.
        let last = feet.count - 1
        let intervals = min(11, last)
        let trail = (0...intervals).map { feet[$0 * last / max(1, intervals)] }
        let ramp = max(1, min(Flight.tickRate / 4, (end - start) / 2))
        let fade = min(1, Float(min(target, end - tick)) / Float(ramp))
        let state = playback.state
        return FlightEchoSample(position: state.position, up: state.up, forward: state.forward,
                                trail: trail, tick: tick, fade: fade)
    }
}
