// Older remixes supply only gravityV1. Swift prefers the exact four-argument
// liftV1 in Gravity.swift when present. Otherwise keep the inspector setting.
private func liftV1(_ jump: Float, _ speed: Float, _ gravity: Float, _ energy: Float,
                    legacy: Void = ()) -> Float? {
    nil
}

func linkedJump(_ speed: Float, _ gravity: Float, _ energy: Float, _ airborne: Float,
                _ jump: Float) -> (impulse: Float, lift: Float?) {
    let lift = liftV1(jump, speed, gravity, energy)
    return (gravityV1(speed, gravity, energy, airborne), lift)
}

extension FlightRemix {
    init(source: String, state: Flight) {
        self.init(source: source, tuning: state.adjustments)
    }
}

extension Flight {
    var adjustments: [FlightTuning] {
        FlightTuning.changes { value(for: $0, planet: $1) }
    }
}
