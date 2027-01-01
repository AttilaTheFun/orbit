import Foundation
import ShakerGeometry
import ShakerWorld

extension OrbitMesh {
    /// Keep the pilot's outstretched glide, but let the sky show through
    /// the helmet. The four-point star is the same one on the pilot's pack.
    mutating func flightEcho(_ echo: FlightEchoSample, eye: Vector3, player: Vector3) {
        guard echo.fade.isFinite, echo.fade > 0, echo.position.finite, eye.finite, player.finite,
              echo.trail.count <= 12, echo.trail.allSatisfy(\.finite),
              echo.up.lengthSquared > 1e-8, echo.forward.lengthSquared > 1e-8 else { return }
        let up = echo.up.normalized()
        let side = cross(echo.forward.normalized(), up)
        guard side.lengthSquared > 1e-6 else { return }

        // Signals are opaque. Shrink clear of the camera and the line to
        // the real suit, even when the previous jump comes from behind.
        let center = echo.position + up * 0.70
        let sight = player + up * 0.70 - eye
        let inverse = 1 / max(0.001, sight.lengthSquared)
        func clearance(_ point: Vector3) -> Float {
            let ray = point - eye
            let t = min(1, max(0, dot(ray, sight) * inverse))
            return min((ray - sight * t).length, ray.length - 0.85)
        }
        let size = min(1, echo.fade) * Curve.smooth(clearance(center), from: 0.78, to: 1.62)
        guard size > 0.015 else { return }

        let right = side.normalized()
        let x = right * size, y = up * size, z = cross(up, right) * size
        let light = tint(0xd4ffff), ice = tint(0x80f4ff), blue = tint(0x35bbef)
        let phase = Float(echo.tick) * Flight.dt * 6
        let head = center + y * 0.36 + z * 0.13
        var last = x * 0.35
        for i in 1...12 {
            let a = Float(i % 12) * (.pi / 6)
            let rim = x * (0.35 * cos(a)) + y * (0.30 * sin(a))
            let front = head + z * 0.19, back = head - z * 0.17
            quad(head + last, head + rim, front + rim * 0.78, front + last * 0.78, ice, glow: 1)
            quad(head + rim, head + last, back + last * 0.78, back + rim * 0.78, light, glow: 1)
            last = rim
        }
        let ray = 0.145 + 0.019 * sin(phase)
        last = x * ray
        for i in 1...8 {
            let a = Float(i % 8) * (.pi / 4)
            let next = (x * cos(a) + y * sin(a)) * (i.isMultiple(of: 2) ? ray : 0.048)
            tri(head, head + last, head + next, light, glow: 1)
            last = next
        }

        let hips = center - y * 0.27
        tube(hips, center + y * 0.07 + z * 0.07, size * 0.15, size * 0.215, blue, sides: 5, glow: 0.82)
        for sign: Float in [-1, 1] {
            let outward = x * sign
            let arm = center + outward * 0.39
            let hand = center + outward * 0.64 - z * 0.15 + y * (0.055 * sin(phase + sign))
            echoLimb(center + outward * 0.13, arm, hand, y * 0.093, z * 0.09, ice, light)
            let knee = hips + outward * 0.16 - y * 0.14 + z * 0.02
            let foot = hips + outward * 0.21 - y * 0.38 - z * (0.18 + sign * 0.10)
            echoLimb(hips + outward * 0.07, knee, foot, outward * 0.105, z * 0.11, blue, ice)
        }

        // The recorded points are soles, oldest first. Walk back from
        // the collar, lifting one luminous fold out of the darker silk.
        let knot = center - x * 0.15 + y * 0.04
        var previous = knot
        var edge = y * 0.068
        var ridge = knot - x * 0.035
        var distance = clearance(knot)
        let steps = echo.trail.count - 1
        guard steps > 0 else { return }
        for i in 1...steps {
            let t = Float(i) / Float(steps)
            let offset = echo.trail[steps - i] - echo.position
            let wave = sin(phase - t * 7)
            let point = knot + offset - x * (0.54 * t) + y * (0.28 * t * wave)
            let gap = clearance(point)
            // The whole segment must clear the sight line, including
            // between samples. Never bridge a discontinuity across the eye.
            let span = (point - previous).length
            guard distance + gap > span + 1.1 else { break }
            if i == steps {
                tri(previous + edge, point, ridge, ice, glow: 1)
                tri(ridge, point, previous - edge, blue, glow: 1)
                break
            }
            let width = (0.068 + 0.12 * t) * (1 - t) * Curve.smooth(gap, from: 0.55, to: 1.3)
            let next = (y + x * (0.48 * wave)) * width
            let fold = point - x * (width * 0.53)
            quad(previous + edge, point + next, fold, ridge, ice, glow: 1)
            quad(ridge, fold, point - next, previous - edge, blue, glow: 1)
            previous = point
            distance = gap
            edge = next
            ridge = fold
        }
    }

    private mutating func echoLimb(_ start: Vector3, _ bend: Vector3, _ end: Vector3,
                                   _ u: Vector3, _ v: Vector3, _ root: Vector3, _ tip: Vector3) {
        var last = bend + u
        for next in [bend + v, bend - u, bend - v, bend + u] {
            tri(start, last, next, root, glow: 0.91)
            tri(end, next, last, tip, glow: 1)
            last = next
        }
    }
}
