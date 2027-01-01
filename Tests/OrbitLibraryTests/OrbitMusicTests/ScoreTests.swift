import Foundation
import ShakerGeometry
import ShakerWorld
import Testing
@testable import OrbitLibrary

private func render(_ score: inout OrbitScore, frames: Int) -> [Int16] {
    var pcm: [Int16] = []
    score.render(frames: frames, into: &pcm)
    return pcm
}

@Test func movieAudioMatchesTheLiveLaunchAndPadsOnlyTheLastPacket() {
    let music = Expedition(clock: .init(.manual)) { SolarSystem() }
    var live = OrbitScore()
    var expected = [Int16]()
    for tick in 0..<11 {
        music.advance(.init(jump: tick == 0))
        live.follow(music.state)
        if tick < 6 { live.render(frames: OrbitScore.framesPerTick, into: &expected) }
    }
    music.seek(to: 0)
    var movie = OrbitScore()
    var packet = [Int16]()
    var actual = [Int16]()
    for _ in 0..<3 {
        movie.movieFrame(music, through: 11, sound: true, into: &packet)
        #expect(packet.count == 4 * 2 * OrbitScore.framesPerTick)
        actual += packet
    }
    #expect(music.tick == 11)
    #expect(actual.starts(with: expected))
    #expect(actual.suffix(2 * OrbitScore.framesPerTick).allSatisfy { $0 == 0 })
    music.seek(to: 0)
    movie.movieFrame(music, through: 11, sound: false, into: &packet)
    #expect(packet.count == 4 * 2 * OrbitScore.framesPerTick && packet.allSatisfy { $0 == 0 })
}

@Test func veryShortMovieClipsKeepTheAttackAndEndInSilence() {
    let music = Expedition(clock: .init(.manual)) { SolarSystem() }
    for _ in 0..<37 { music.advance(.init()) }
    let start = music.tick
    music.advance(.init(jump: true))
    for _ in 0..<4 { music.advance(.init()) }
    for ticks in 1...5 {
        music.seek(to: start)
        var score = OrbitScore()
        score.reset(to: music.state)
        var pcm = [Int16](), packet = [Int16]()
        for _ in 0..<((ticks + 3) / 4) {
            score.movieFrame(music, through: start + ticks, sound: true, into: &packet)
            pcm += packet
        }
        #expect(music.tick == start + ticks)
        #expect(pcm.prefix(OrbitScore.framesPerTick * 2).contains { $0 != 0 })
        #expect(pcm.dropFirst(ticks * OrbitScore.framesPerTick * 2 - 2).allSatisfy { $0 == 0 })
    }
}

@Test func orbitAudioFollowsTheFirstJumpWithoutDependingOnBufferSize() {
    var flight = Flight()
    var whole = OrbitScore()
    var split = OrbitScore()
    var a: [Int16] = []
    var b: [Int16] = []
    var slow: Float = 1
    a.reserveCapacity(160_000)
    b.reserveCapacity(160_000)
    for tick in 0..<390 {
        flight.step(.init(move: tick > 290 ? [0, 1] : .zero, jump: tick == 0))
        slow = min(slow, flight.timeScale)
        whole.follow(flight)
        split.follow(flight)
        whole.render(frames: OrbitScore.framesPerTick, into: &a)
        split.render(frames: 57, into: &b)
        split.render(frames: OrbitScore.framesPerTick - 57, into: &b)
    }
    #expect(flight.lit.contains(.frost))
    #expect(slow < 0.7)
    #expect(a == b)
    #expect(a.count == 390 * 2 * OrbitScore.framesPerTick)
    #expect(a.contains { $0 != 0 })
    #expect(OrbitScore.sampleRate == 120 * OrbitScore.framesPerTick)
}

@Test func orbitEveryWorldAddsANewVoiceAndTheFinaleLeavesHeadroom() {
    var flight = Flight()
    var previous: [Int16] = []
    for world: PlanetID in [.meadow, .frost, .tide, .ember, .chime, .meadow] {
        flight.won = world == .meadow && flight.lit.count == 5
        flight.lit.insert(world)
        var score = OrbitScore()
        score.reset(to: flight)
        let sample = render(&score, frames: OrbitScore.sampleRate * 2)
        #expect(previous != sample)
        #expect(sample.allSatisfy { abs(Int($0)) < 30_000 })
        previous = sample
    }
    #expect(flight.won)
}

@Test func theSixthVoiceTravelsHomeAndLeavesRoomForDawn() {
    // Compare the same attacks before any directional reflection. These
    // positions stay outside Eclipse's filter and the hidden tone's range.
    func passage(clearance: Float, earned: Bool, won: Bool = false) -> [Int16] {
        var flight = Flight()
        flight.checkpoint = .chime
        flight.goal = .meadow
        flight.lit = Set(PlanetID.allCases)
        if !earned { flight.lit.remove(.eclipse) }
        flight.won = won
        let meadow = flight.planet(.meadow)
        flight.position = meadow.center + flight.up * (meadow.radius + clearance)
        flight.ground = clearance > 0 ? nil : .meadow
        flight.velocity = .zero
        var score = OrbitScore()
        score.reset(to: flight)
        return render(&score, frames: OrbitScore.sampleRate)
    }
    let five = passage(clearance: 0, earned: false)
    #expect(five == passage(clearance: 14, earned: false))
    func difference(_ pcm: [Int16]) -> Int {
        zip(pcm, five).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
    }
    let far = difference(passage(clearance: 14, earned: true))
    let close = difference(passage(clearance: 0, earned: true))
    let dawn = difference(passage(clearance: 0, earned: true, won: true))
    #expect(far > 0 && far < close && close < dawn)
}

@Test func seekingAcrossTheLastRingRestoresOnlyTheEarnedLayer() throws {
    var flight = Flight()
    for input in FlightTour.countermelody where !flight.lit.contains(.eclipse) { flight.step(input) }
    try #require(!flight.won && flight.countermelody?.bend?.far.complete == true)
    var five = flight
    five.lit.remove(.eclipse)
    var score = OrbitScore()
    func bar(_ state: Flight) -> [Int16] {
        score.reset(to: state)
        return render(&score, frames: OrbitScore.sampleRate * LostChord.pulsesPerBar / 4)
    }
    let quiet = bar(five)
    let returning = bar(flight)
    #expect(quiet != returning)
    #expect(returning.allSatisfy { abs(Int($0)) < 30_000 })
    #expect(bar(five) == quiet)
    #expect(bar(flight) == returning)
}

@Test func orbitSeekDropsStaleTriggersAndFadeReachesSilence() {
    var flight = Flight()
    var a = OrbitScore()
    var b = OrbitScore()
    flight.won = true
    a.follow(flight)
    _ = render(&a, frames: 3_000)
    flight = Flight()
    for tick in 0..<130 { flight.step(.init(jump: tick == 0)) }
    a.reset(to: flight)
    b.reset(to: flight)
    #expect(render(&a, frames: 12_000) == render(&b, frames: 12_000))
    a.fadeOut()
    let tail = render(&a, frames: 4 * OrbitScore.framesPerTick)
    #expect(tail.suffix(200).allSatisfy { $0 == 0 })
}

@Test func orbitSecretCueLocatesTheNoteAndStopsAfterCollection() throws {
    var flight = Flight()
    let note = try #require(flight.secretLocation(.meadow))
    flight.position = note - flight.normal * 0.9 - Vector3(2, 0, 0)
    #expect(flight.secretProximity > 0.6)
    var a = OrbitScore()
    a.reset(to: flight)
    let near = render(&a, frames: 4_800)
    flight.secrets.insert(.meadow)
    var b = OrbitScore()
    b.reset(to: flight)
    let gone = render(&b, frames: 4_800)
    var delta = SIMD2<Int>.zero
    for i in near.indices { delta[i % 2] += abs(Int(near[i]) - Int(gone[i])) }
    #expect(delta.y > 4 * delta.x && delta.x > 0)
    #expect(flight.secretProximity == 0)
}

@Test func orbitDirectionCueMovesWithTheCamera() {
    func heading(_ sign: Float) -> [Int16] {
        var flight = Flight()
        flight.forward = [sign, 0, 0]
        var score = OrbitScore()
        score.follow(flight)
        return render(&score, frames: OrbitScore.sampleRate + 2_000)
    }
    let a = heading(-1)
    let b = heading(1)
    #expect(a.prefix(OrbitScore.sampleRate * 2) == b.prefix(OrbitScore.sampleRate * 2))
    #expect(a != b)
    var left = 0
    var right = 0
    for i in stride(from: OrbitScore.sampleRate * 2, to: a.count, by: 2) {
        left += abs(Int(a[i]) - Int(b[i]))
        right += abs(Int(a[i + 1]) - Int(b[i + 1]))
    }
    #expect(left > 10_000 && right > 10_000)
}

@Test func theFirstWalkAnswersOnTheNextLocalPulseWithoutReplayingOnSeek() throws {
    for wait in [0, 216] {
        var flight = Flight()
        for _ in 0..<wait { flight.step(.init()) }
        flight.step(.init(jump: true))
        var before = flight
        for _ in 0..<360 where flight.ground == nil {
            before = flight
            flight.step(.init())
        }
        try #require(flight.ground == .frost && flight.objective == .beacon)
        #expect(flight.timeScale == 1 && flight.time - flight.localTime > 0.1)
        // The bubble delayed the score. The landing sound itself is centered.
        let pulse = OrbitScore.sampleRate / 4
        let phase = Double(before.localTime) * Double(OrbitScore.sampleRate) / Double(pulse)
        let offset = Int(((phase.rounded(.up) - phase) * Double(pulse)).rounded(.up))
        var start = OrbitScore()
        start.reset(to: before)
        var lost = flight
        lost.goal = .tide
        var silent = start
        silent.follow(lost)
        let reference = render(&silent, frames: pulse + 2_000)
        var canceled = start
        canceled.follow(flight)
        canceled.follow(lost)
        #expect(render(&canceled, frames: pulse + 2_000) == reference)
        for sign: Float in [-1, 1] {
            let along = cross(flight.normal, flight.destination - flight.position).normalized() * sign
            flight.forward = Quaternion(from: flight.normal, to: flight.up).rotate(along)
            var guided = start
            guided.follow(flight)
            let pcm = render(&guided, frames: pulse + 2_000)
            #expect(pcm.prefix(offset * 2) == reference.prefix(offset * 2))
            var delta = SIMD2<Int>.zero
            for i in pcm.indices { delta[i % 2] += abs(Int(pcm[i]) - Int(reference[i])) }
            let louder = sign > 0 ? 1 : 0
            #expect(delta[louder] > 3 * delta[1 - louder] && delta[louder] > 10_000)

            // Crossing the edge again cannot retrigger on the next pulse.
            var interrupted = guided
            interrupted.follow(lost)
            interrupted.follow(flight)
            #expect(render(&guided, frames: pulse) == render(&interrupted, frames: pulse))

            // A seek drops both the pending walk and its cooldown.
            guided.reset(to: before)
            guided.follow(flight)
            #expect(render(&guided, frames: pulse + 2_000) == pcm)
        }
    }
}

@Test func aHiddenToneSilencesTheOpposingPadBeforeTheNextPulse() throws {
    var flight = Flight()
    for _ in 0..<310 { flight.step(.init(move: [0.94, 0.34])) }
    try #require(WalkingGuide.nearbyOvertone(flight) != nil)
    // Pulse four is a pad reflection but never a hidden-tone strike.
    var start = OrbitScore()
    start.follow(Flight())
    _ = render(&start, frames: OrbitScore.sampleRate - 400)
    func listen(_ sign: Float) -> [Int16] {
        var score = start
        var f = flight
        f.forward = cross(f.up, f.objectiveTarget - f.position).normalized() * sign
        score.follow(f)
        return render(&score, frames: 2_400)
    }
    #expect(listen(1) == listen(-1))
}

@Test func listeningAfterDawnRestoresTheDirectionalBellBeforeTheHiddenToneIsInRange() {
    var flight = Flight()
    flight.goal = .meadow
    flight.won = true
    flight.lit = Set(PlanetID.allCases)
    flight.secrets = [.frost, .tide, .ember, .chime]
    flight.step(.init(listen: true))
    #expect(flight.won && flight.objective == .overtone && flight.secretProximity == 0)

    func listen(_ state: Flight) -> [Int16] {
        var score = OrbitScore()
        score.reset(to: state)
        return render(&score, frames: OrbitScore.sampleRate + 2_000)
    }
    var idle = flight
    idle.trail = nil
    let dawn = listen(idle)
    let towards = flight.objectiveTarget - flight.position
    for sign: Float in [-1, 1] {
        flight.forward = cross(flight.up, towards).normalized() * sign
        let guided = listen(flight)
        let before = 2 * (OrbitScore.sampleRate - 2 * OrbitScore.framesPerTick)
        #expect(dawn.prefix(before) == guided.prefix(before))
        var delta = SIMD2<Int>.zero
        for i in before..<guided.count { delta[i % 2] += abs(Int(guided[i]) - Int(dawn[i])) }
        let louder = sign > 0 ? 1 : 0
        #expect(delta[louder] > 3 * delta[1 - louder] && delta[louder] > 10_000)
    }
}

@Test func seekingIntoTheLastSubdivisionDoesNotAnticipateTheNextBar() {
    var flight = Flight()
    func seek(_ tick: Int) -> [Int16] {
        while flight.tick < tick { flight.step(.init()) }
        var score = OrbitScore()
        score.reset(to: flight)
        return render(&score, frames: OrbitScore.framesPerTick * 20)
    }
    // The idle opening has no attack at pulse 11. Seeks half a pulse
    // before 11 and 12 should differ only once the next bar actually hits.
    let pulse = Flight.tickRate / 4
    for boundary in [LostChord.pulsesPerBar, LostChord.length] {
        let earlier = seek((boundary - 1) * pulse - pulse / 2)
        let last = seek(boundary * pulse - pulse / 2)
        let before = 2 * (pulse / 2 - 1) * OrbitScore.framesPerTick
        #expect(earlier.prefix(before) == last.prefix(before))
        #expect(earlier != last)
    }
}
