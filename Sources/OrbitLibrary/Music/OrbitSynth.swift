import Foundation
import ShakerGeometry
import ShakerWorld

/// A sound can be a single oscillator or a composition. Expand the body
/// once per strike. The sample loop then visits only sounding partials.
protocol Instrument: Sendable {
    func strike(_ note: Strike, into synth: inout OrbitSynth)
}

extension Instrument {
    func layered<B: Instrument>(with other: B) -> Layer<Self, B> {
        Layer(body: (self, other))
    }
}

struct Layer<A: Instrument, B: Instrument>: Instrument {
    let body: (A, B)

    func strike(_ note: Strike, into synth: inout OrbitSynth) {
        body.0.strike(note, into: &synth)
        body.1.strike(note, into: &synth)
    }
}

struct Strike {
    let frequency, gain, pan: Float
}

struct Partial: Instrument {
    enum Wave { case sine, breath }
    let wave: Wave
    let ratio, gain, attack, decay, pan, slide: Float

    /// Attack and decay are in seconds, slide in octaves per second.
    init(_ ratio: Float, _ gain: Float, attack: Float, decay: Float,
         pan: Float = 0, slide: Float = 0, wave: Wave = .sine) {
        self.wave = wave
        self.ratio = ratio
        self.gain = gain
        self.attack = attack
        self.decay = decay
        self.pan = pan
        self.slide = slide
    }

    func strike(_ note: Strike, into synth: inout OrbitSynth) {
        synth.start(self, note)
    }
}

/// Phase is in cycles. This short polynomial avoids a transcendental call
/// per oscillator per sample on phones and in the browser.
private func wave(_ phase: Float) -> Float {
    let x = phase * 2 - 1
    let y = 4 * x * (1 - abs(x))
    return y * (0.775 + 0.225 * abs(y))
}

private struct Voice {
    var phase: Float = 0
    var increment, level, edge: Float
    let attack, decay, slide: Float
    let pan: StereoLevel
    let noise: Bool

    init(_ part: Partial, _ note: Strike) {
        let dt = 1 / Float(OrbitScore.sampleRate)
        increment = note.frequency * part.ratio * dt
        level = note.gain * part.gain
        edge = level
        decay = exp(-dt / part.decay)
        attack = decay * exp(-dt / part.attack)
        slide = exp2(part.slide * dt)
        pan = StereoLevel(pan: min(0.98, max(-0.98, note.pan + part.pan)))
        noise = part.wave == .breath
    }

    mutating func sample(rate: Float, air: Float) -> StereoFrame {
        let value = (noise ? air : wave(phase)) * (level - edge)
        level *= decay
        edge *= attack
        phase += increment * rate
        if phase >= 1 { phase -= 1 }
        increment = min(0.375, increment * slide)
        return pan.process(StereoFrame(repeating: value))
    }
}

struct OrbitSynth: Audio {
    var body = GeneratedAudio(state: UInt32(0x91ae2583)) { seed in
        seed = 1664525 &* seed &+ 1013904223
        return StereoFrame(repeating: Float(Int32(bitPattern: seed)) * (1 / 2147483648.0))
    }
    private var voices: [Voice] = []
    private var breeze: Float = 0
    private var gust: Float = 0
    private var pressure: Float = 0
    private var rate: Float = 1
    private var master: Float = 0
    private var echo = StereoEcho(frames: OrbitScore.sampleRate * 3 / 8, feedback: 0.43, level: 0.21, brightness: 0.37)
    private var submerged = StereoFrame.zero
    var well: Float = 0
    var wind: Float = 0
    var gravity = GravitySound()
    var slowed: Float = 1
    var volume: Float = 1

    mutating func start(_ part: Partial, _ note: Strike) {
        guard note.gain * part.gain > 0.0001 else { return }
        let voice = Voice(part, note)
        if voices.count < 64 {
            voices.append(voice)
        } else {
            var softest = 0
            for i in 1..<voices.count where voices[i].level < voices[softest].level { softest = i }
            voices[softest] = voice
        }
    }

    mutating func sample() -> StereoFrame {
        let hiss = body.sample().x
        breeze += (hiss - breeze) * 0.22
        gust += (breeze - gust) * 0.18
        pressure += (gust - pressure) * 0.058
        rate += (slowed - rate) * 0.0008
        if volume == 0 {
            master = max(0, master - 1 / Float(OrbitScore.framesPerTick * 3))
        } else {
            master += (volume - master) * 0.002
        }
        var mix = StereoFrame(repeating: (gust - pressure) * wind)
        var i = 0
        while i < voices.count {
            mix += voices[i].sample(rate: rate, air: gust)
            if voices[i].level < 0.00005 {
                voices.swapAt(i, voices.count - 1)
                voices.removeLast()
            } else {
                i += 1
            }
        }
        // Keep the device close. A cross-channel echo would put a second
        // contact in the opposite ear long after the line went slack.
        let direct = echo.process(mix) + gravity.sample(rate: rate, air: gust - pressure)
        submerged += (direct - submerged) * 0.068
        let x = (direct + (submerged - direct) * well) * master
        return x / (1 + x * x * 0.36)
    }
}

/// The line has one catch and one release. Let each die away before
/// admitting another of its kind, even on a chattering controller.
struct GravitySound {
    private var contact: Voice?
    private var release: Voice?
    private var tool: GravityTool?
    private var waves = 0
    private var charging = false
    private var pan: Float = 0
    private var load: Float = 0
    private var low: Float = 0
    private var target = StereoFrame.zero
    private var level = StereoFrame.zero
    private var frequency: Float = 0
    private var phase: Float = 0
    private var flutter: Float = 0

    mutating func follow(_ flight: Flight, resuming: Bool) {
        // Chime draws a beam even for a miss. Count catches between taps
        // so observing the same tap twice still gives the same result.
        let completed = flight.countermelody?.pulse.completed ?? 0
        if flight.toolTarget == nil || resuming { waves = completed }
        guard let point = flight.toolTarget, flight.trialWorld != .chime || completed > waves else {
            if tool != nil && release == nil {
                let drop = Partial(1, 1, attack: 0.001, decay: 0.023, slide: -23)
                let pitch = (360 + 260 * load) * (1 - 0.54 * low)
                release = Voice(drop, Strike(frequency: pitch, gain: 0.041 + 0.025 * load, pan: pan))
            }
            tool = nil
            target = .zero
            return
        }

        // Near the boots, tiny position changes should stay centered.
        let delta = point - flight.position
        pan = 0.76 * dot(delta, flight.right) / max(0.85, delta.length)
        // Full scale is twice the stock field strength. A live edit to
        // field power should be audible at the same distance.
        load = min(1, flight.toolAcceleration.length / 40)
        let trial = flight.trialWorld
        let pitch, slide: Float
        let winding = trial == .meadow && (flight.countermelody?.burst.chargeTime ?? 0) > 0
        switch flight.tool {
        case .attract:
            let pearl = flight.objective == .pearl
            if pearl { load = flight.pearlCharge }
            if trial == .tide { load = flight.countermelody?.current.progress ?? 0 }
            frequency = 146.83 * (pearl ? 1 + load : 1)
            pitch = 335
            slide = 12
        case .repel:
            if winding { load = flight.countermelody?.burst.charge ?? 0 }
            frequency = 220
            pitch = 485
            slide = -26
        case .anchor:
            if trial == .frost { load = flight.countermelody?.ice.progress ?? 0 }
            frequency = 98
            pitch = 246
            slide = -13
        case .tether:
            frequency = 164.81 * (1 + 0.5 * load)
            pitch = 815
            slide = -7
        }
        low = Flight.smooth(1 - flight.energy / 0.3)
        frequency *= 1 - 0.22 * low
        target = StereoLevel(gain: (0.021 + 0.036 * load) * (1 - 0.34 * low), pan: pan).gains
        if !resuming, contact == nil, tool != flight.tool || (charging && !winding) {
            let snap = Partial(1, 1, attack: 0.0008, decay: 0.019, slide: slide)
            contact = Voice(snap, Strike(frequency: pitch, gain: 0.064 + 0.028 * load, pan: pan))
        }
        charging = winding
        tool = flight.tool
    }

    mutating func sample(rate: Float, air: Float) -> StereoFrame {
        guard tool != nil || level != .zero || contact != nil || release != nil else { return .zero }
        var output = StereoFrame.zero
        if var hit = contact {
            output += hit.sample(rate: rate, air: air)
            contact = hit.level < 0.0001 ? nil : hit
        }
        if var tail = release {
            output += tail.sample(rate: rate, air: air)
            release = tail.level < 0.0001 ? nil : tail
        }
        level += (target - level) * 0.003
        if level.x + level.y < 0.00001 { level = .zero; return output }
        let dt = 1 / Float(OrbitScore.sampleRate)
        phase += frequency * rate * dt
        if phase >= 1 { phase -= 1 }
        flutter += (3 + 4 * load + 12 * low) * dt
        if flutter >= 1 { flutter -= 1 }
        let pulse = 1 - (0.19 + 0.31 * low) * (1 - wave(flutter))
        let overtone = wave(phase < 0.5 ? 2 * phase : 2 * phase - 1)
        let hum = 0.78 * wave(phase) + (0.15 + 0.25 * load) * overtone
        return output + level * (pulse * hum + air * (0.52 + low))
    }
}
