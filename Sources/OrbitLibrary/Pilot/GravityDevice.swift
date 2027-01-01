import ShakerGeometry

/// One input edge consults one installed revision for both velocities.
/// A nil lift keeps the pilot's current Jump setting.
public typealias OrbitJump = @MainActor (_ speed: Float, _ gravity: Float, _ energy: Float,
                                         _ airborne: Float, _ jump: Float) -> (impulse: Float, lift: Float?)

/// The linked Swift function and live replacements share this call site.
/// Record the decision with the controls, so a take needs no compiler.
extension Flight {
    @MainActor
    func activating(_ command: FlightInput,
                    using evaluate: @MainActor (Float, Float, Float, Float) -> Float) -> FlightInput {
        activatingJump(command) { speed, gravity, energy, airborne, _ in
            (evaluate(speed, gravity, energy, airborne), nil)
        }
    }

    /// Sample both decisions from one revision. An ordinary press just before
    /// touchdown may still launch, but an air dash spends the press immediately.
    @MainActor
    func activatingJump(_ command: FlightInput, using evaluate: OrbitJump) -> FlightInput {
        guard command.jump, !jumpHeld, !inverted, !command.reset else { return command }
        let acceleration = gravity(at: position).length
        let (impulse, lift) = evaluate(speed, acceleration, energy, ground == nil ? 1 : 0, jumpSpeed)
        var result = command
        if impulse.isFinite, (-12...12).contains(impulse), impulse != 0 {
            if ground == nil {
                result.airImpulse = impulse
                return result
            }
            result.boost = impulse
        }
        if let lift, lift.isFinite, lift != jumpSpeed, FlightTuning.Property.jumpSpeed.range.contains(lift) {
            result.lift = lift
        }
        return result
    }
}
