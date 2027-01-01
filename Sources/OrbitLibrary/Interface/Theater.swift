#if canImport(SwiftUI) && canImport(Metal)
import Foundation
import Observation
import ShakerWorld

@Observable @MainActor final class Theater {
    var playing = false
    var playhead = 0
    var duration = 0
    var pan = false
    var speed = 1.0
    var hasOriginal = false
    var message = ""
    enum Delivery { case none, checking, testReady, recording, saving, ready }
    var delivery = Delivery.none
    var exporting = false
    @ObservationIgnored var movie = MovieCapture(0...0)
    @ObservationIgnored var search: LandingTest.Search?
    @ObservationIgnored var testFile: Data?
    #if os(WASI)
    @ObservationIgnored var movieSelection: (world: Expedition, tick: Int, speed: Double)?
    #elseif os(iOS) || os(macOS)
    var item: URL?
    @ObservationIgnored var writeTask: Task<Void, Never>?
    #endif
    @ObservationIgnored var rig = TheaterRig()
    private(set) var directed = false

    func setDirector(_ on: Bool) {
        directed = on
        rig = TheaterRig(directed: on)
        pan = false
    }

    func manual() {
        if directed {
            directed = false
            rig.directed = false
        }
    }
    @ObservationIgnored private var clock = TheaterClock()
    @ObservationIgnored private var original: Recording<Flight>?
    @ObservationIgnored private var entry: (Recording<Flight>, Int)?
    @ObservationIgnored private var echo: FlightEcho?
    private(set) var raceStart: Int?
    @ObservationIgnored private var split: (message: String, until: Int)?

    private var firstPilotTick = 0
    var canRace: Bool {
        !playing && !exporting && FlightEcho.available(from: playhead == 0 ? firstPilotTick : playhead,
                                                       through: duration)
    }

    func echoSample(at tick: Int) -> FlightEchoSample? {
        echo?.sample(at: tick)
    }

    func race(_ player: Flight, at tick: Int) {
        guard let echo else { return }
        if tick > echo.end + 10 * Flight.tickRate {
            self.echo = nil
        } else if let result = echo.advancePlayer(player, at: tick) {
            let name = String(describing: result.planet).capitalized
            let seconds = String(format: "%.2f", Double(abs(result.delta)) / Double(Flight.tickRate))
            let time = result.delta == 0 ? "Same time" : seconds + (result.delta < 0 ? " s faster" : " s slower")
            split = (name + " · " + time, tick + Flight.tickRate * 3 / 2)
        }
    }

    func result(at tick: Int) -> String? {
        guard let split, tick < split.until else { return nil }
        return split.message
    }

    // Swap takes already retains the original. Keep only the start tick
    // for a rematch, even after the glider has faded.
    func rewindRace(_ world: Expedition) -> Bool {
        guard let raceStart, let original,
              FlightEcho.available(from: raceStart, through: original.duration) else { return false }
        do { try world.load(original) } catch { return false }
        world.seek(to: raceStart)
        return true
    }

    func endRace() {
        raceStart = nil
        echo = nil
        split = nil
    }

    func clear() {
        cancelExport()
        playing = false
        hasOriginal = false
        original = nil
        entry = nil
        endRace()
        setDirector(false)
    }

    func open(_ world: Expedition) {
        cancelExport()
        entry = (world.recording, world.tick)
        firstPilotTick = world.recording.firstPilotTick
        playing = false
        duration = world.recording.duration
        playhead = world.tick
        pan = false
        speed = 1
        clock = TheaterClock()
        message = ""
        setDirector(false)
    }

    func showOriginal(_ world: Expedition) throws {
        guard let original else { return }
        let branch = world.recording
        let at = world.tick
        try world.load(original)
        firstPilotTick = original.firstPilotTick
        self.original = branch
        duration = world.recording.duration
        scrub(world, to: at)
    }

    func close(_ world: Expedition, resumeHere: Bool, racing: Bool = false) {
        cancelExport()
        defer {
            playing = false
            entry = nil
            rig = TheaterRig()
            world.resynchronize()
        }
        if resumeHere {
            if world.tick == 0 && firstPilotTick > 0 { world.seek(to: firstPilotTick) }
            // Snapshot before branching trims the future. Back from a
            // camera visit keeps the race the player had paused.
            echo = racing ? FlightEcho(world) : nil
            raceStart = echo?.start
            split = nil
            if world.tick < world.recording.duration {
                // A quick return to Theater can precede the next simulation
                // tick. The new take must already end at the chosen frame.
                original = world.branch()
                hasOriginal = true
            }
        } else if let (take, tick) = entry {
            if take != world.recording {
                original = world.recording
                try? world.load(take)
            }
            world.seek(to: tick)
        }
    }

    func scrub(_ world: Expedition, to tick: Int) {
        world.seek(to: tick)
        finishSeek(world)
    }

    func lastJump(_ world: Expedition) {
        world.seekToLastJump()
        finishSeek(world)
    }

    private func finishSeek(_ world: Expedition) {
        playing = false
        clock = TheaterClock()
        playhead = world.tick
    }

    func toggle(_ world: Expedition) {
        guard delivery == .none else { return }
        if playing { freeze(world); return }
        if world.tick >= duration { scrub(world, to: 0) }
        playing = true
    }

    func freeze(_ world: Expedition) {
        // During playback the slider refreshes every six simulation ticks.
        // Pausing or exporting must capture the actual frame on screen.
        playing = false
        playhead = world.tick
    }

    func advance(_ world: Expedition, from previous: Double, to now: Double, didStep: (Flight) -> Void) {
        if delivery == .checking { checkNextApproach(); return }
        guard playing else { return }
        clock.speed = speed
        let recording = delivery == .recording
        let end = recording ? movie.end : duration
        let n = clock.steps(from: previous, to: now, remaining: end - world.tick, recording: recording)
        if n > 0 {
            for _ in 0..<n {
                world.seek(to: world.tick + 1)
                didStep(world.state)
            }
        }
        if world.tick >= end { playing = false }
        if abs(world.tick - playhead) >= 6 || !playing { playhead = world.tick }
    }
}
#endif
