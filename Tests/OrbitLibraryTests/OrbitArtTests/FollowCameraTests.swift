import Foundation
import ShakerGeometry
import Testing
@testable import OrbitLibrary

@Test func jumpingBeforeTheNextBeaconKeepsTheLocalHorizon() throws {
    var route = FlightTour.inputs.makeIterator()
    var flight = Flight()
    for world in [PlanetID.meadow, .frost, .meadow] {
        while flight.ground != world, let sample = route.next() { flight.step(sample) }
        try #require(flight.ground == world)

        // Branch after the landing ease, before walking to the beacon.
        // The return to Meadow still has Chime as the recovery point.
        var resting = flight
        for _ in 0..<120 { resting.step(.init()) }
        let departure = flight.tick == 0
        try #require(resting.canLaunch == departure)
        var jumping = resting
        jumping.step(.init(jump: true))
        try #require(jumping.ground == nil && jumping.guided == departure)

        for aspect: Float in [390 / 844, 844 / 390] {
            for pitch: Float in [0, 0.24] {
                func tilt(_ state: Flight) -> Float {
                    let shot = FollowCamera.shot(state, aspect: aspect, intro: 0, pitch: pitch, time: state.localTime)
                    return dot(shot.forward, state.up)
                }
                // One tick of idle takeoff must not kick a held look up or down.
                #expect(abs(tilt(jumping) - tilt(resting)) < 0.02, "Jump from \(world) at tick \(resting.tick)")
            }
        }
    }
}
