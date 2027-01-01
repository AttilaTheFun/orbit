import Foundation
import ShakerGeometry
import ShakerScene
import ShakerWorld
import Testing
@testable import OrbitLibrary

private func chimeMesh(_ flight: Flight, release: Float = 0) -> OrbitMesh {
    var mesh = OrbitMesh()
    let body = flight.planet(release > 0 ? flight.checkpoint : flight.goal)
    mesh.beaconBell(flight, on: body, time: flight.localTime, approach: 1, release: release)
    return mesh
}

@Test func theBellShowsTheActualPullAndRingingWindow() throws {
    var flight = Flight()
    var pearl: Flight?, ready: Flight?
    for sample in FlightTour.inputs {
        flight.step(sample)
        if flight.objective == .pearl && flight.pearlCharge > 0.4 { pearl = flight }
        if flight.chimeReady { ready = flight; break }
    }
    var pull = try #require(pearl)
    let charged = chimeMesh(pull)
    pull.pearlCharge = 0
    #expect(charged.count > chimeMesh(pull).count)
    var ring = try #require(ready)
    let prompt = chimeMesh(ring)
    ring.actionLock = true
    #expect(prompt.count > chimeMesh(ring).count)
    #expect(max(charged.count, prompt.count) < 420 * 3)
}

@Test func eachBellReleasesOneOfTheDawnFlockAndRewindsWithTheCamera() throws {
    var flight = Flight()
    var seen: [PlanetID] = []
    for sample in FlightTour.inputs {
        flight.step(sample)
        guard flight.canLaunch, flight.checkpoint != .meadow,
              (1.10...1.12).contains(flight.revealTime), !seen.contains(flight.checkpoint) else { continue }
        seen.append(flight.checkpoint)
        let bird = chimeMesh(flight, release: 2 - flight.revealTime)
        let dye = flight.checkpoint.voiceColor
        #expect(bird.count > 0 && bird.count < 32 * 3)
        #expect(bird.data.contains { $0.x == dye.x && $0.y == dye.y && $0.z == dye.z })
        #expect(chimeMesh(flight, release: 2).data.isEmpty)

        // Check a saved take, including the actual marker call, so the
        // animation cannot depend on rendering all preceding frames.
        let replay = try JSONDecoder().decode(Flight.self, from: JSONEncoder().encode(flight))
        var a = OrbitMesh(), b = OrbitMesh()
        a.markers(flight, time: flight.localTime, intro: 0)
        b.markers(replay, time: replay.localTime, intro: 0)
        #expect(a.data == b.data)
        #expect(a.data.contains { $0.x == dye.x && $0.y == dye.y && $0.z == dye.z })
        for aspect: Float in [390 / 844, 390 / 670] {
            let lens = FollowCamera.shot(flight, aspect: aspect, intro: 0, pitch: 0, time: flight.localTime)
            var center = Vector3.zero
            for i in stride(from: 0, to: bird.data.count, by: 3) {
                let p = bird.data[i]
                center += Vector3(p.x, p.y, p.z)
            }
            let ray = center / Float(bird.count) - lens.eye
            let k = 0.5 / (dot(ray, lens.forward) * tan(lens.verticalFOV * 0.5))
            let x = 0.5 + k * dot(ray, lens.right) / aspect
            let y = 0.5 - k * dot(ray, lens.vertical)
            #expect((0.1...0.90).contains(x))
            #expect((0.23...0.46).contains(y))
        }
    }
    #expect(seen == [.frost, .tide, .ember, .chime])
}

private func flightSignals(_ f: Flight) -> OrbitMesh {
    var mesh = OrbitMesh()
    mesh.signals(f, time: f.localTime)
    return mesh
}

@Test func sixVoicesUnfoldAfterEclipseAndRewindWithTheFlight() throws {
    for route in [FlightTour.inputs, FlightTour.countermelody] {
        let world = Expedition(clock: .init(.manual)) { SolarSystem() }
        var lengths: [Float] = []
        var sample: (tick: Int, mesh: OrbitMesh)?
        for input in route {
            world.advance(input)
            let f = world.state
            guard f.checkpoint == .chime && f.guided else { continue }
            let mesh = flightSignals(f)
            guard mesh.data.contains(SIMD4(PlanetID.eclipse.voiceColor, 1)) else { continue }
            #expect(f.goal == .meadow && f.lit.contains(.eclipse) && f.trialWorld == nil)
            #expect(mesh.count <= 432)
            var reach: Float = 0
            for i in stride(from: 0, to: mesh.data.count, by: 3) {
                let p = mesh.data[i]
                reach = max(reach, (Vector3(p.x, p.y, p.z) - f.position).length)
            }
            lengths.append(reach)
            if reach > 3 && sample == nil { sample = (world.tick, mesh) }
        }
        let frame = try #require(sample)
        let first = try #require(lengths.first)
        let last = try #require(lengths.last)
        #expect(first < 1 && last < 1)
        world.seek(to: frame.tick)
        let f = world.state
        #expect(flightSignals(f).data == frame.mesh.data)

        // Even as the rim leaves the phone's frame, part of each fold
        // beyond the backpack should still be inside the lens.
        let aspect: Float = 320 / 568
        let follow = FollowCamera.shot(f, aspect: aspect, intro: 0, pitch: 0, time: f.localTime)
        let camera = PortraitPass().shot(f, following: follow, aspect: aspect)
        var visible: Set<SIMD4<Float>> = []
        for i in stride(from: 0, to: frame.mesh.data.count, by: 3) {
            let p = frame.mesh.data[i]
            let point = Vector3(p.x, p.y, p.z)
            let ray = point - camera.eye
            let half = dot(ray, camera.forward) * tan(camera.verticalFOV * 0.5)
            if (point - f.position).length > 0.85 && abs(dot(ray, camera.right)) < aspect * half
                && abs(dot(ray, camera.vertical)) < half {
                visible.insert(frame.mesh.data[i + 2])
            }
        }
        for id in PlanetID.allCases {
            #expect(visible.contains(SIMD4(id.voiceColor, 1)))
        }

        // Look across the flight path. Each nozzle should still touch the
        // ribbons, even with the pilot banked and the projector raised.
        var turned = f
        turned.forward = turned.right
        let trail = flightSignals(turned)
        let suit = Pilot.mesh(PilotPose(time: turned.localTime, airTime: turned.airTime, lean: 1, aim: 1))
        var connected: Set<Bool> = []
        for i in stride(from: 0, to: suit.data.count, by: 3) where suit.data[i + 2] == SIMD4(tint(0x6ffff4), 0.97) {
            let p = suit.data[i]
            let jet = turned.position + turned.right * p.x + turned.up * p.y - turned.forward * p.z
            for j in stride(from: 0, to: trail.data.count, by: 3) {
                let v = trail.data[j]
                if (Vector3(v.x, v.y, v.z) - jet).length < 0.06 {
                    connected.insert(p.x > 0)
                    break
                }
            }
        }
        #expect(connected.count == 2)
    }
}

@Test func theTwoRibbonFansClearTheHelmetInPortraitFollow() {
    var f = Flight()
    for input in FlightTour.inputs.prefix(4290) {
        f.step(input)
        guard f.tick == 4259 || f.tick == 4290 else { continue }
        let mesh = flightSignals(f)
        #expect(mesh.data.contains(SIMD4(PlanetID.eclipse.voiceColor, 1)))
        let camera = FollowCamera.shot(f, aspect: 320 / 568, intro: 0, pitch: 0, time: f.localTime)
        // In the glide pose the helmet sits just ahead of the shoulders.
        // Project every edge onto its plane, measuring clearance in metres.
        let head = f.position + f.up * 1.06 + f.forward * 0.138 - camera.eye
        let depth = dot(head, camera.forward)
        func project(_ v: SIMD4<Float>) -> Vector3 {
            let ray = Vector3(v.x, v.y, v.z) - camera.eye
            return ray * (depth / dot(ray, camera.forward)) - head
        }
        var clearance = Float.infinity
        for i in stride(from: 0, to: mesh.data.count, by: 9) {
            var a = project(mesh.data[i + 6])
            for j in stride(from: i, through: i + 6, by: 3) {
                let b = project(mesh.data[j])
                let edge = b - a
                let t = min(1, max(0, -dot(a, edge) / max(0.000001, edge.lengthSquared)))
                clearance = min(clearance, (a + edge * t).length)
                a = b
            }
        }
        #expect(clearance > 0.34, "Helmet clearance at tick \(f.tick)")
    }
}

@Test func bothJourneysFitTheOriginalMarkerBudget() {
    var peak = 0
    for route in [FlightTour.inputs, FlightTour.countermelody] {
        var flight = Flight()
        for input in route {
            flight.step(input)
            guard flight.tick.isMultiple(of: 48) || flight.chimeReady else { continue }
            var mesh = OrbitMesh()
            mesh.markers(flight, time: flight.localTime, intro: 0)
            peak = max(peak, mesh.count / 3)
            guard mesh.data.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && $0.w.isFinite }) else {
                Issue.record("A beacon vertex was invalid at tick \(flight.tick)")
                return
            }
        }
    }
    #expect(peak <= 2228)
}
