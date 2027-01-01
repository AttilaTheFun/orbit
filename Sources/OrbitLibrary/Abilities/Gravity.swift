// Forward jump impulse (-12 to 12 m/s).
// Speed in m/s, gravity in m/s².
// Energy 0…1. Airborne 0 or 1.
public func gravityV1(
    _ speed: Float,
    _ gravity: Float,
    _ energy: Float,
    _ airborne: Float
) -> Float {
    return 0
}

// Takeoff speed (2 to 14 m/s).
// Jump is the inspector's current setting.
public func liftV1(
    _ jump: Float,
    _ speed: Float,
    _ gravity: Float,
    _ energy: Float
) -> Float {
    return jump
}
