import Foundation
import simd

enum ClassicCheck {
    private static let allAnswers = [
        Inscription.ready, Inscription("FIRST", "SIP"), Inscription("WHAT", "IF"),
        Inscription("ONE", "MORE"), Inscription("STILL", "UP"), Inscription("READ", "ON"),
        Inscription("YOUR", "CALL"), Inscription("NOT", "SURE"), Inscription("TRY", "IT"),
        Inscription("PLOT", "TWIST"), Inscription("ASK", "AGAIN"),
        Inscription("GO", "ON"), Inscription("WHY", "NOT")
    ]

    static func run() throws {
        for inscription in allAnswers {
            let mask = try inscription.makeMask()
            precondition(mask.max() == 255)
            for y in [0, 1, 151, 315, 319] {
                precondition(mask[(y*512)..<((y+1)*512)].max() == 0)
            }
        }
        let dt = 1.0 / 120.0
        for hour in [0, 6, 12, 18, 23] {
            var scene = Oracle(hour: hour, style: .classic)
            var last = scene.advance(0, hour: hour)
            var crossings = 0, changes = 0
            for frame in 1...24000 {
                if [1760, 2300, 2400, 12800].contains(frame) { scene.ask() }
                let pose = scene.advance(dt, hour: hour)
                let yawDelta = pose.motion.y - last.motion.y
                let step = atan2f(sinf(yawDelta), cosf(yawDelta))
                precondition(abs(step) < 0.03)
                precondition(abs(pose.motion.z - last.motion.z) < 0.03)
                precondition(abs(pose.motion.w - last.motion.w) < 0.03)
                precondition((0...1).contains(pose.immersion))
                if last.words != pose.words {
                    precondition(max(last.motion.w, pose.motion.w) == 0)
                    precondition(pose.immersion > 0.99)
                    changes += 1
                }
                if abs(last.motion.y) < .pi, abs(pose.motion.y) >= .pi { crossings += 1 }
                last = pose
            }
            precondition(crossings >= 6 && changes >= 16)
            print("hour=\(hour)   hidden lettering swaps=\(changes)   full turns=\(crossings)")
        }
        var reduced = Oracle(hour: nil, reducedMotion: true, style: .classic)
        reduced.ask()
        for _ in 1...1200 {
            let pose = reduced.advance(dt, hour: 12, pointer: SIMD2(0.55, -0.5), inertia: 0.5)
            precondition(pose.motion.y == 0 && pose.motion.z == 0 && pose.slosh == 0 && pose.immersion == 0)
        }
        print("Tests passed, including reduced motion and repeated taps.")
    }
}
