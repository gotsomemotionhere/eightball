import Foundation
import simd

enum ShakeMotionCheck {
    static func run() {
        let home = CGPoint(x: -142.5, y: 91)
        for fps in [18, 24, 30, 60, 120, 240] {
            let dt = 1 / Double(fps)
            for point in [home, CGPoint(x: 448, y: -58), CGPoint(x: -216, y: 91),
                          CGPoint(x: -142.5, y: 90.5), CGPoint(x: -2600, y: 1200)] {
                let flight = ShakeReturn(from: point, home: home, start: 10)
                precondition(flight.position(at: 10) == point)
                var previous = point
                for index in 1...fps {
                    let next = flight.position(at: 10 + Double(index) * dt)
                    for (a, b, c) in [(previous.x, next.x, home.x), (previous.y, next.y, home.y)] {
                        precondition((min(a, c)...max(a, c)).contains(b), "Overshot return point")
                    }
                    previous = next
                }
                precondition(previous == home && (0.56...0.98).contains(flight.duration))
            }
            let typical = ShakeReturn(from: CGPoint(x: home.x + 78, y: home.y + 39), home: home, start: 0)
            precondition((0.74...0.83).contains(typical.duration))
            precondition(typical.position(at: 0.50).x > home.x + 5)

            var flow = ShakeFlow()
            var wave = flow.advance(dt, cursor: .zero, charge: 0, reducedMotion: false)
            precondition(wave == .zero)
            for sign in [1.0, -1.0] {
                for frame in 1...fps {
                    let point = SIMD2(600.0, -450.0) * (sign * Double(frame) * dt)
                    wave = flow.advance(dt, cursor: point, charge: 1, reducedMotion: false)
                    precondition((0...1).contains(wave.z))
                    precondition(simd_length(SIMD2(wave.x, wave.y)) <= 1.0001)
                }
                precondition(wave.z > 0.99 && wave.x * Float(sign) > 0.75 && wave.y * Float(sign) < -0.55)
            }
            var quiet = flow
            precondition(quiet.advance(dt, cursor: .zero, charge: 1, reducedMotion: true) == .zero)
            for _ in 1...fps {
                let next = flow.advance(dt, cursor: nil, charge: 0, reducedMotion: false)
                precondition(next.z <= wave.z)
                wave = next
            }
            precondition(wave == .zero)
        }

        var drag = Shake(at: .zero, time: 0, diameter: 88)
        drag.move(to: SIMD2(20, 0), time: 0.1)
        drag.move(to: SIMD2(-20, 0), time: 0.2)
        precondition(drag.charge(at: 0.25) > 0 && drag.charge(at: 1) == 0)
        drag.move(to: .zero, time: 2)
        for index in 1...4 {
            drag.move(to: SIMD2(index.isMultiple(of: 2) ? -20 : 20, 0), time: 2 + 0.12 * Double(index))
        }
        precondition(drag.ready && drag.charge(at: 5) == 1)
        drag.move(to: SIMD2(18, 9), time: 5)
        precondition(drag.cursor == SIMD2(18, 9))
        print("Shake feedback, reduced motion and exact return at 18–240 Hz passed.")
    }
}
