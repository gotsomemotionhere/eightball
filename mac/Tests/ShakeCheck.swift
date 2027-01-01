import Foundation

enum ShakeCheck {
    private static func checkRelease(_ original: Oracle, step: Double, speed: Double, charged: Bool) {
        var scene = original
        var previous = scene.advance(0, hour: 12)
        if charged {
            for _ in 0..<Int(ceil(0.16 / step)) {
                previous = scene.advance(step * speed, hour: 12, charge: 1, realStep: step)
            }
            precondition(previous.motion.w == 0)
        }
        scene.shake(direction: -1)
        for i in 1...Int(ceil(2.42 / step)) {
            if i == 2 { scene.setState(.coding) }
            let frame = scene.advance(step * speed, hour: 12, realStep: step)
            WishCheck.check(previous, frame, step: step)
            let elapsed = Double(i) * step
            if elapsed <= 1.30 {
                precondition(scene.whisper == nil, "Answer announced before surfacing")
                if charged || elapsed >= 0.20 {
                    precondition(frame.motion.w == 0, "Lettering during the pause")
                }
            } else if elapsed >= 1.40 {
                precondition(scene.whisper == frame.words && frame.motion.w > 0)
                precondition(frame.motion.w >= previous.motion.w, "Reveal reversed")
            }
            if (1.02...1.14).contains(elapsed) {
                precondition(scene.residualSwirl > 0.30 && frame.immersion > 0.98)
            }
            if (1.74...1.92).contains(elapsed) {
                precondition((0.30...0.65).contains(frame.motion.w))
            }
            if elapsed >= 2.38 {
                precondition(scene.whisper == frame.words && frame.motion.w == 1)
                precondition(abs(frame.motion.y) < 0.35 && frame.immersion < 0.01)
                precondition(scene.residualSwirl == 0)
            }
            previous = frame
        }
    }

    static func run() {
        let dt = 1.0 / 60
        for paired in [true, false] {
            for another in [true, false] {
                for id in [LaunchRule.client, LaunchRule.orb, "com.openai.chat", nil] {
                    let quits = LaunchRule.shouldQuit(after: id, paired: paired, anotherClientOpen: another)
                    precondition(quits == (paired && !another && id == "com.openai.codex"))
                }
            }
        }
        for size in [68.0, 88, 124, 176] {
            for fps in [30, 60, 120, 240] {
                for angle in [0.0, 0.55, 1.57, 2.18, 3.14, 4.71] {
                    var drag = Shake(at: .zero, time: 0, diameter: size)
                    let axis = SIMD2(cos(angle), sin(angle))
                    for i in 1...fps {
                        let t = Double(i) / Double(fps)
                        let p = axis * (42 * sin(4 * Double.pi * t))
                        drag.move(to: p, time: t)
                    }
                    precondition(drag.ready && drag.charge == 1)
                }
            }
            for scenario in 0...5 {
                var drag = Shake(at: .zero, time: 0, diameter: size)
                for frame in 1...300 {
                    let t = Double(frame) * dt
                    let p: SIMD2<Double>
                    switch scenario {
                    case 0: p = .init(400*t, 3*sin(18*t))       // long drag
                    case 1: p = .init(6*sin(30*t), 6*cos(30*t)) // jitter
                    case 2: p = .init(55*sin(2*t), 0)           // slow drift
                    case 3: p = .init(90*sin(7*t), 90*(1-cos(7*t))) // circle
                    case 4: p = .init(150*sin(min(0.5,t)*6.28), 0) // single correction
                    default: p = .init(60 * Double((frame/40)%2), 0) // separate strokes
                    }
                    drag.move(to: p, time: t)
                    precondition(!drag.ready)
                }
            }
        }

        // Interrupt a long task during its initial cue, idle hold and full roll.
        // A coalesced mouse-up can arrive before any charged frame is rendered.
        for fps in [18, 24, 60, 120] {
            let step = 1.0 / Double(fps)
            var cooking = Oracle(hour: nil)
            cooking.setState(.cooking)
            for frame in 0..<(9 * fps) {
                _ = cooking.advance(step, hour: 12)
                for speed in [0.65, 1.0, 1.35] {
                    checkRelease(cooking, step: step, speed: speed, charged: frame.isMultiple(of: 2))
                }
            }
            cooking.shake(direction: 1)
            for _ in 0..<(3 * fps) {
                _ = cooking.advance(step, hour: 12)
                checkRelease(cooking, step: step, speed: 1, charged: false)
            }
        }
        for interruption in [OrbState.waiting, .failed, .interrupted] {
            var scene = Oracle(hour: 12)
            scene.setState(.cooking)
            for _ in 0..<(6 * 60) { _ = scene.advance(dt, hour: 12) }
            scene.shake(direction: 1)
            for _ in 0..<12 { _ = scene.advance(dt, hour: 12) }
            scene.setState(interruption)
            precondition(!scene.answering)
            var pose = scene.advance(0, hour: 12)
            for _ in 0..<90 {
                let next = scene.advance(dt, hour: 12)
                WishCheck.check(pose, next, step: dt)
                pose = next
            }
            precondition(pose.words == interruption.caption && pose.motion.w == 1)
        }
        for quiet in [false, true] {
            var standalone = Oracle(hour: nil, reducedMotion: quiet)
            standalone.shake(direction: 1)
            for _ in 0..<70 { _ = standalone.advance(dt, hour: 12) }
            let hidden = standalone.advance(0, hour: 12)
            precondition(hidden.words != .ready && hidden.motion.w == 0 && standalone.whisper == nil)
            standalone.ask()
            for _ in 0..<100 {
                let frame = standalone.advance(dt, hour: 12)
                precondition(!standalone.answering && frame.words == .ready)
            }
            standalone.shake(direction: -1)
            for _ in 0..<70 { _ = standalone.advance(dt, hour: 12) }
            standalone.ask()
            standalone.ask()
            var seen = false
            for _ in 0..<300 {
                let frame = standalone.advance(dt, hour: 12)
                if frame.motion.w == 1 && frame.words == standalone.whisper { seen = true }
            }
            precondition(seen, "A new tap during cancellation must still get an answer")
        }
        print("Shake pause and gradual reveal during long tasks, full rotations and successive draws verified.")

        for style in AnswerStyle.allCases {
            for quiet in [false,true] {
                var scene = Oracle(hour: nil, reducedMotion: quiet, style: style)
                scene.setState(.working)
                scene.setPreview(.team)
                for _ in 0..<20 { _ = scene.advance(dt, hour: 12, charge: 1) }
                scene.shake(direction: -1)
                precondition(scene.preview == nil && scene.answering)
                var previous = scene.advance(0, hour: 12)
                var seen = Set<Inscription>()
                let ordinary = Set(Wishes.english.map(\.opening)).subtracting([Wishes.rare.opening])
                var answer = 0
                while seen.count < ordinary.count {
                    precondition(answer < 2 * ordinary.count)
                    if answer != 0 { scene.shake(direction: 1) }
                    var found = false
                    for i in 0..<600 {
                        if i == 15 { scene.setState(answer.isMultiple(of: 2) ? .coding : .working) }
                        let pose = scene.advance(dt, hour: 12)
                        WishCheck.check(previous, pose, step: dt)
                        previous = pose
                        if quiet { precondition(pose.motion.y == 0 && pose.slosh == 0 && scene.residualSwirl == 0) }
                        if let text = scene.whisper, pose.motion.w > 0.99 {
                            if text != Wishes.rare.opening { precondition(seen.insert(text).inserted) }
                            found = true
                            break
                        }
                    }
                    precondition(found)
                    answer += 1
                }
                precondition(seen == ordinary)
                scene.setState(.working)
                for _ in 0..<1200 { previous = scene.advance(dt, hour: 12) }
                precondition(!scene.answering && WorkCaptions.working.lines.contains(previous.words))
            }
        }
        print("Codex quit policy, 96 shakes, 24 ordinary drags and 4 ordinary cycles verified.")
    }
}
