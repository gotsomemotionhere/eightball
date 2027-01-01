import Foundation
import simd

enum MotionCheck {
    private static func checkContinuity(_ previous: Pose, _ current: Pose, _ dt: Float) {
        let angle = current.motion.y - previous.motion.y
        precondition(abs(atan2f(sinf(angle), cosf(angle))) < 6.7 * dt)
        precondition(abs(current.motion.z - previous.motion.z) < 4 * dt)
        precondition(abs(current.motion.w - previous.motion.w) < 5.8 * dt)
        precondition((0...1).contains(current.immersion))
        precondition((0...1).contains(current.motion.w))
        precondition((-1...1).contains(current.slosh))
        if current.words != previous.words {
            precondition(current.motion.w == 0 && previous.motion.w == 0)
        }
    }

    static func run() throws {
        let dt = 1.0/120
        for state in OrbState.allCases {
            var oracle = Oracle(hour: 12, style: .classic)
            var last = oracle.advance(0, hour: 12)
            let mask = try state.caption.makeMask()
            precondition(mask.max() == 255)
            precondition(mask[0..<512].max() == 0 && mask.suffix(512).max() == 0)
            oracle.setState(state)
            for _ in 1...180 {
                let pose = oracle.advance(dt, hour: 12)
                checkContinuity(last, pose, Float(dt))
                last = pose
            }
            precondition(last.words == state.caption && last.motion.w == 1)
        }
        print("Confirmed all \(OrbState.allCases.count) captions and small-size text masks.")

        // Continue processing live events while previewing the reactions.
        var tour = Oracle(hour: 12, style: .classic)
        tour.setState(.coding)
        tour.setPreview(OrbState.reactions.first, tour: true)
        var prior = tour.advance(0, hour: 12)
        var seen = [OrbState]()
        var visible = Set<Inscription>()
        let tourFrames = (OrbState.reactions.count * 5 + 1) * 120
        for frame in 1...tourFrames {
            if frame == 1000 { tour.setState(.working) }
            if frame == 3000 { tour.setState(.completed) }
            let next = tour.advance(dt, hour: 12)
            checkContinuity(prior, next, Float(dt))
            precondition(abs(next.motion.y) < 0.4)
            if let key = tour.preview {
                if seen.last != key { seen.append(key) }
                if next.words == key.caption && next.motion.w == 1 &&
                   simd_distance(next.accents, key.accents) + simd_distance(next.extra, key.extra) < 0.01 {
                    visible.insert(next.words)
                }
            }
            prior = next
        }
        precondition(seen == OrbState.reactions && visible.count == seen.count)
        precondition(tour.preview == nil && prior.words == OrbState.completed.caption)
        for key in OrbState.reactions {
            var solo = Oracle(hour: nil, style: .classic)
            solo.setPreview(key)
            solo.setState(.interrupted)
            for _ in 0..<750 { prior = solo.advance(dt, hour: 12) }
            precondition(prior.words == key.caption && solo.preview == key)
            for _ in 0..<200 { prior = solo.advance(dt, hour: 12) }
            precondition(solo.preview == nil && prior.words == OrbState.interrupted.caption)
            solo.setPreview(key)
            solo.setState(.failed)
            for _ in 0..<200 { prior = solo.advance(dt, hour: 12) }
            solo.ask()
            for _ in 0..<200 { prior = solo.advance(dt, hour: 12) }
            precondition(solo.preview == nil && prior.words == OrbState.failed.caption)
        }
        print("Tour, solo previews, cue mixing, cancellation and live resume passed.")

        // Interrupt a rotation at every phase. Changes in physical bearing are
        // modulo 2π, so an already-completed roll can safely reset to zero.
        for phase in 0...45 {
            var scene = Oracle(hour: 12, style: .classic)
            scene.setState(.working)
            var pose = scene.advance(0, hour: 12)
            for frame in 0..<1400 {
                if frame == 270 + phase*12 { scene.setState(.waiting) }
                let next = scene.advance(dt, hour: 12)
                checkContinuity(pose, next, Float(dt))
                if pose.words != next.words { precondition(next.immersion > 0.99) }
                pose = next
            }
            precondition(pose.words == OrbState.waiting.caption)
            precondition(pose.motion.w == 1 && abs(pose.motion.y) < 0.15)
        }

        var scene = Oracle(hour: 12, style: .classic)
        scene.setState(.coding)
        var pose = scene.advance(0, hour: 12)
        var turns = 0
        for n in 1...4500 {
            if n % 17 == 0 { scene.setState(.coding) }
            let next = scene.advance(dt, hour: 12)
            if abs(pose.motion.y) < .pi && abs(next.motion.y) >= .pi { turns += 1 }
            checkContinuity(pose, next, Float(dt))
            pose = next
        }
        precondition(turns == 5)
        print("Confirmed five full turns and 46 mid-rotation interrupts.")

        for fps in [18, 24, 30, 60, 120] {
            let step = 1.0 / Double(fps)
            var motion = Oracle(hour: nil, style: .classic)
            var before = motion.advance(0, hour: 4)
            let states: [OrbState?] = [.idle, .coding, .tool, .working, .waiting, .failed,
                                        .interrupted, .offline, nil, .completed] + OrbState.reactions.map { Optional($0) }
            for n in 0..<12000 {
                if n.isMultiple(of: 17) { motion.setState(states[n % states.count]) }
                if n.isMultiple(of: 173) { motion.ask() }
                if n.isMultiple(of: 417) { motion.reducedMotion.toggle() }
                let next = motion.advance(step, hour: 4)
                checkContinuity(before, next, Float(step))
                before = next
            }
            motion.setState(.completed)
            for _ in 0..<(fps*6) { before = motion.advance(step, hour: 4) }
            precondition(WorkCaptions.completed.lines.contains(before.words) && before.motion.w == 1)
        }

        // Turn Reduce Motion on at every phase of a tap. The caption still
        // lands, and undoing the preference cannot restart the same spin.
        for rate in [0.65, 1.0, 1.35] {
            for phase in 0...54 {
                var roll = Oracle(hour: nil, style: .classic)
                roll.setState(.idle)
                roll.ask()
                let step = 1.0 / 60
                var last = roll.advance(0, hour: 12)
                for _ in 0..<Int(Double(phase) / (10 * step * rate)) {
                    last = roll.advance(step * rate, hour: 12, realStep: step)
                }
                let distance = abs(last.motion.y.remainder(dividingBy: 2 * .pi))
                roll.reducedMotion = true
                var restored = roll
                for frame in 0..<Int(6 / (step * rate)) {
                    if frame == 3 { restored.reducedMotion = false }
                    let resumed = restored.advance(step * rate, hour: 12, realStep: step)
                    precondition(abs(resumed.motion.y) <= distance + 0.10)
                    if frame >= 60 { precondition(abs(resumed.motion.y) <= 0.05) }
                    let next = roll.advance(step * rate, hour: 12, realStep: step)
                    checkContinuity(last, next, Float(step))
                    precondition(abs(next.motion.y) <= distance + 0.06)
                    if frame >= 60 { precondition(abs(next.motion.y) < 0.006) }
                    last = next
                }
                precondition(last.words == Inscription("TRY", "IT") && last.motion.w == 1)
            }
        }

        var quiet = Oracle(hour: 12, reducedMotion: true, style: .classic)
        quiet.setState(.idle)
        quiet.ask()
        var frame = Pose()
        for n in 0..<(120*16) {
            frame = quiet.advance(dt, hour: 12, pointer: .init(1,1), inertia: 1)
            precondition(frame.motion.y == 0 && frame.motion.z == 0 && frame.slosh == 0)
            if n == 780 { precondition(frame.words == Inscription("TRY", "IT")) }
        }
        precondition(frame.words == OrbState.idle.caption)
        quiet.setState(.waiting)
        quiet.ask()
        for _ in 0..<2400 { frame = quiet.advance(dt, hour: 12) }
        precondition(frame.words == OrbState.waiting.caption)
        quiet.setPreview(.searching, tour: true)
        for _ in 0..<tourFrames {
            frame = quiet.advance(dt, hour: 12)
            precondition(frame.accents == .zero && frame.extra == .zero && frame.motion.y == 0)
        }
        precondition(quiet.preview == nil && frame.words == OrbState.waiting.caption)
        var manual = Oracle(hour: 12, style: .classic)
        manual.setState(.idle)
        var replies = Set<Inscription>()
        for _ in 0..<12 {
            manual.ask()
            for _ in 0..<720 { frame = manual.advance(dt, hour: 12) }
            replies.insert(frame.words)
        }
        precondition(replies.count == 12)
        print("Rapid changes, time hints, idle and busy taps, and Reduce Motion passed.")
    }
}
