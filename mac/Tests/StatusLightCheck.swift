import Foundation
import simd

enum StatusLightCheck {
    private static func checkWorkLight(fps: Int) {
        let step = 1.0 / Double(fps)
        let actions: [OrbState] = [.working, .coding, .tool]
        var steady = Oracle(hour: nil)
        var changing = Oracle(hour: nil)
        var quiet = Oracle(hour: nil, reducedMotion: true)
        steady.setState(.working)
        var previous: Float = 0
        var peaks = 0
        for frame in 0..<(11 * fps) {
            // Even a stream of short tool calls should produce two full breaths.
            let action = actions[(frame / (fps / 3)) % actions.count]
            changing.setState(action)
            quiet.setState(action)
            let level = changing.advance(step, hour: 8).extra.w
            precondition(level == steady.advance(step, hour: 8).extra.w)
            precondition(quiet.advance(step, hour: 8).extra == .zero)
            precondition((0...0.35).contains(level) && abs(level - previous) < 0.4 / Float(fps))
            if previous < 0.33 && level >= 0.33 { peaks += 1 }
            if frame == 5 * fps || frame == 10 * fps + fps/2 { precondition(level < 0.001) }
            previous = level
        }
        precondition(peaks == 2)
        var shake = Oracle(hour: nil)
        shake.setState(.working)
        for _ in 0..<(2 * fps) { _ = shake.advance(step, hour: 8) }
        var held = Pose()
        for _ in 0..<fps { held = shake.advance(step, hour: 8, charge: 1) }
        precondition(held.extra.w < 0.03)
        shake.shake(direction: 1)
        for _ in 0..<(4 * fps) {
            let answer = shake.advance(step, hour: 8)
            if answer.omen > 0.93 { precondition(answer.extra.w < 0.001 && answer.wave == .zero) }
        }
    }

    static func run() throws {
        let lines = WorkCaptions.completed.lines
        precondition(Set(lines).count == 4)
        for line in lines {
            let pixels = try line.makeMask()
            precondition(pixels.prefix(512*150).max() == 255 && pixels.suffix(512*160).max() == 255)
        }
        for state in OrbState.allCases where state.busy || state == .snooze {
            var scene = Oracle(hour: nil)
            scene.setState(state)
            var words = Set<Inscription>()
            for frame in 0..<660 {
                let pose = scene.advance(1/60, hour: 8)
                if frame > 60 {
                    switch state {
                    case .working, .coding, .tool: precondition(pose.extra.w < 0.35)
                    case .cooking: precondition(pose.extra.w > 0.9)
                    default: precondition(pose.extra.w == 0)
                    }
                    precondition(pose.wave == .zero)
                    if pose.motion.w == 1 { words.insert(pose.words) }
                }
            }
            precondition(words.contains(state.caption))
            if state.busy { precondition(words.count >= 2, "Stale caption during \(state)") }
        }
        for fps in [18, 30, 60, 120] {
            checkWorkLight(fps: fps)
            let step = 1 / Double(fps)
            for rate in [0.65, 1, 1.35] {
                var scene = Oracle(hour: nil)
                func tick() -> Pose { scene.advance(step*rate, hour: 12, realStep: step) }
                func expectWaves(seconds: Int, count: Int) -> Inscription {
                    var peaks = [Float]()
                    var high = false
                    var last = Pose()
                    for _ in 0..<(seconds * fps) {
                        last = tick()
                        if last.wave.x > 0.005 {
                            precondition(!scene.answering && lines.contains(last.words) && last.motion.w >= 0.899)
                            precondition(last.extra.w < 0.06)
                        }
                        if last.wave.x > 0.12 {
                            if !high { peaks.append(last.wave.x) }
                            peaks[peaks.count-1] = max(peaks.last!, last.wave.x)
                            high = true
                        } else { high = false }
                    }
                    precondition(peaks.count == count, "Expected \(count) waves, got \(peaks) at \(fps) Hz")
                    if count == 3 { precondition(peaks[0] > peaks[1] && peaks[1] > peaks[2]) }
                    return last.words
                }

                // Complete while the 8 is visible and wait for the lettering.
                scene.setState(.working)
                for _ in 0..<Int(4.45 * Double(fps) / rate) { _ = tick() }
                scene.setState(.completed, completionID: "turn-0")
                var seen = Set([expectWaves(seconds: 10, count: 3)])
                for i in 1...3 {
                    // Re-polling or re-reading a turn must not repeat its alert.
                    scene.setState(.completed, completionID: "turn-\(i-1)")
                    _ = expectWaves(seconds: 3, count: 0)
                    scene.setState(.completed, completionID: "turn-\(i)")
                    seen.insert(expectWaves(seconds: 5, count: 3))
                }
                precondition(seen == Set(lines))
                scene.setState(.cooking)
                for _ in 0..<(2*fps) { _ = tick() }
                scene.shake(direction: 1)
                scene.setState(.completed, completionID: "quiet")
                for _ in 0..<(4*fps) {
                    let frame = tick()
                    precondition(scene.answering && frame.wave == .zero)
                    if frame.omen > 0.93 { precondition(frame.extra.w < 0.025) }
                }
                // The result may age out of Codex's snapshot during a long reading.
                scene.setState(.idle)
                precondition(expectWaves(seconds: 25, count: 3) == OrbState.idle.caption)
                // A second chat completes during a shake. Its 11 s status expires
                // while the two-part answer or the completion waves are visible.
                var overlap = Oracle(hour: nil)
                overlap.setState(.working, startedAt: 20)
                overlap.shake(direction: 1)
                overlap.setState(.completed, completionID: "overlap", startedAt: 20)
                var count = 0, above = false
                var last = Pose()
                for i in 0..<(28*fps) {
                    if i == 11*fps { overlap.setState(.working, startedAt: 1) }
                    if i == 12*fps { overlap.setState(.cooking, startedAt: 1) }
                    last = overlap.advance(step*rate, hour: 12, realStep: step)
                    if last.wave.x > 0.12 && !above { count += 1 }
                    above = last.wave.x > 0.12
                }
                precondition(count == 3 && WorkCaptions.cooking.lines.contains(last.words))
                scene.setState(.completed, completionID: "queued", startedAt: 20)
                scene.setState(.working, startedAt: 1)
                scene.setState(.working, startedAt: 21)
                _ = expectWaves(seconds: 6, count: 0)

                for interrupted in [OrbState.failed, .waiting, .interrupted, .offline, .working] {
                    scene.shake(direction: -1)
                    scene.setState(.completed)
                    scene.setState(interrupted)
                    _ = expectWaves(seconds: 9, count: 0)
                }
                scene.finishWish()
                scene.reducedMotion = true
                scene.setState(.completed)
                _ = expectWaves(seconds: 9, count: 1)
                scene.reducedMotion = false
                scene.setPreview(.completed)
                _ = expectWaves(seconds: 5, count: 3)

                var tour = Oracle(hour: nil)
                tour.setPreview(.completed, tour: true)
                var prior: Float = 0
                for _ in 0..<(9*fps) {
                    let pose = tour.advance(step*rate, hour: 12, realStep: step)
                    if tour.preview == nil { break }
                    prior = pose.wave.x
                }
                precondition(tour.preview == nil && prior < 0.01)
            }
        }
        // The idle deck can say READ ON without a Codex turn.
        var solo = Oracle(hour: nil, style: .classic)
        var sawReadOn = false
        for _ in 0..<(60*40) {
            let frame = solo.advance(1/60, hour: 12)
            if frame.words == OrbState.completed.caption { sawReadOn = true }
            precondition(frame.wave == .zero && frame.extra.w == 0)
        }
        precondition(sawReadOn)
        print("Gentle work light, long-task flame, three completion waves, reduced motion, fortune priority and idle silence passed.")
    }
}
