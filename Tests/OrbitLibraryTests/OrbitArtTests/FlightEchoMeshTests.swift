import ShakerGeometry
import Testing
@testable import OrbitLibrary

private func echoMesh(
    feet: Vector3 = .zero, up: Vector3 = [0, 1, 0], forward: Vector3 = [0, 0, -1],
    trail: [Vector3] = [], tick: Int = 120, fade: Float = 1,
    eye: Vector3 = [4, 2, 7], player: Vector3 = [4, 0, 1]
) -> OrbitMesh {
    var mesh = OrbitMesh()
    let echo = FlightEchoSample(position: feet, up: up, forward: forward, trail: trail, tick: tick, fade: fade)
    mesh.flightEcho(echo, eye: eye, player: player)
    return mesh
}

private func echoPoint(_ v: SIMD4<Float>) -> Vector3 { [v.x, v.y, v.z] }

@Test func racingEchoFollowsTheRecordedArcWithinTheSignalBudget() {
    let arc = (0..<12).reversed().map { i -> Vector3 in
        let t = Float(i) / 11
        return [-2 * t * t, t * (1 - t), 4 * t]
    }
    let mesh = echoMesh(trail: arc)
    let body = echoMesh()
    #expect(mesh.count > body.count && mesh.count <= 150 * 3)
    #expect(mesh.data.starts(with: body.data))
    #expect(mesh.data != echoMesh(trail: arc, tick: 141).data)
    #expect(mesh.data == echoMesh(trail: arc).data)
    var reachedTail = false
    for i in stride(from: 0, to: mesh.data.count, by: 9) {
        let a = echoPoint(mesh.data[i]), b = echoPoint(mesh.data[i + 3]), c = echoPoint(mesh.data[i + 6])
        #expect(cross(b - a, c - a).lengthSquared > 1e-12)
        for j in [i, i + 3, i + 6] {
            let point = echoPoint(mesh.data[j])
            let normal = echoPoint(mesh.data[j + 1])
            let dye = mesh.data[j + 2]
            #expect(point.finite && abs(normal.length - 1) < 0.001)
            #expect(dye.x < dye.y && dye.z > 0.9 && dye.w > 0.8)
            if point.z > 3.9 && point.x < -2 { reachedTail = true }
        }
    }
    #expect(reachedTail)
}

@Test func racingEchoTurnsAndFadesAroundTheSuitCenter() {
    let feet = Vector3(-5, 2, -3)
    let up = Vector3(1, 0, 0)
    let center = feet + up * 0.70
    let full = echoMesh(feet: feet, up: up)
    let half = echoMesh(feet: feet, up: up, fade: 0.5)
    #expect(full.count > 0 && half.count == full.count)
    var bottom: Float = 1, top: Float = 0
    for i in stride(from: 0, to: min(full.data.count, half.data.count), by: 3) {
        let p = echoPoint(full.data[i])
        let q = echoPoint(half.data[i])
        #expect(((p - center) * 0.5 - (q - center)).length < 0.0001)
        let height = dot(p - feet, up)
        bottom = min(bottom, height)
        top = max(top, height)
    }
    #expect(bottom > 0 && bottom < 0.10 && top > 1.3 && top < 1.4)
    #expect(echoMesh(fade: 0).data.isEmpty)
}

@Test func racingEchoKeepsThePlayerAndLensClearEvenBetweenTrailPoints() {
    #expect(echoMesh(eye: [0, 1, 0]).data.isEmpty)
    #expect(echoMesh(player: [0.3, 0, 0]).data.isEmpty)
    #expect(echoMesh(eye: [0, 0.7, 5], player: [0, 0, -2]).data.isEmpty)
    let across: [Vector3] = [[8, 0, 3], .zero]
    #expect(echoMesh(trail: across).data == echoMesh().data)
    #expect(echoMesh(up: .zero).data.isEmpty)
    #expect(echoMesh(forward: [0, -1, 0]).data.isEmpty)
    #expect(echoMesh(up: [.nan, 1, 0]).data.isEmpty)
    #expect(echoMesh(feet: [0, .infinity, 0]).data.isEmpty)
    #expect(echoMesh(trail: [[0, 0, .nan], .zero]).data.isEmpty)
    #expect(echoMesh(fade: .nan).data.isEmpty)
}
