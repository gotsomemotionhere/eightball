import Foundation

enum WorkCaptionCheck {
    static func run() throws {
        let all = WorkCaptions.working.lines + WorkCaptions.cooking.lines
        let fortunes = Wishes.english.flatMap { [$0.opening, $0.echo].compactMap { $0 } }
        precondition(all.count == 24 && Set(all).count == all.count)
        precondition(Set(all).isDisjoint(with: fortunes))
        for line in all {
            precondition((line.top + line.bottom).allSatisfy { $0.isASCII || $0 == "’" })
            let mask = try line.makeMask()
            precondition(mask.prefix(512 * 150).max() == 255 && mask.suffix(512 * 160).max() == 255)
        }

        for (state, deck) in [(OrbState.working, WorkCaptions.working), (.cooking, WorkCaptions.cooking)] {
            let pool = deck.lines
            var interrupted = deck
            for _ in 0..<(pool.count * 5) {
                let queued = interrupted.next()
                interrupted.didShow(OrbState.tool.caption)
                precondition(interrupted.next() == queued, "Skipped a hidden setup")
                interrupted.didShow(queued)
            }
            for quiet in [false, true] {
                for fps in [18, 60, 120] {
                    let step = 1 / Double(fps)
                    var scene = Oracle(hour: nil, reducedMotion: quiet)
                    scene.setState(state)
                    var previous = scene.advance(0, hour: 12)
                    var seen = [Inscription]()
                    var lastChange = 0
                    for i in 1...(fps * 9 * pool.count * 2) {
                        if i.isMultiple(of: 13) { scene.setState(state) }
                        let next = scene.advance(step, hour: 12)
                        WishCheck.check(previous, next, step: step)
                        precondition(!scene.answering && scene.whisper == nil)
                        if quiet { precondition(next.motion.y == 0 && next.immersion == 0) }
                        if next.words != previous.words && !quiet && !seen.isEmpty {
                            // The rear roundel in Lens.metal covers the centre below -0.82.
                            precondition(next.immersion > 0.99 && cos(next.motion.y) * cos(next.motion.z) < -0.82)
                        }
                        if next.motion.w == 1 && seen.last != next.words {
                            if seen.count >= 2 {
                                let elapsed = Double(i - lastChange) * step
                                precondition((7.9...8.3).contains(elapsed), "Unexpected caption cadence")
                            }
                            lastChange = i
                            seen.append(next.words)
                            if seen.count == 2 * pool.count { break }
                        }
                        previous = next
                    }
                    precondition(seen.first == state.caption && seen.count == 2 * pool.count)
                    precondition(Set(seen.prefix(pool.count)) == Set(pool))
                    precondition(Set(seen.suffix(pool.count)) == Set(pool))
                    for pair in deck.sequences where pair.count == 2 {
                        for i in seen.indices where seen[i] == pair[0] {
                            precondition(i + 1 < seen.count && seen[i + 1] == pair[1], "Split a pair")
                        }
                    }
                }
            }
        }

        // Short actions often alternate with the generic long-task status.
        // Each return should pick up the same deck, even if no spin took place.
        var scene = Oracle(hour: nil, reducedMotion: true, style: .classic)
        var seen = Set<Inscription>()
        for _ in WorkCaptions.cooking.lines {
            for state in [OrbState.cooking, .coding] {
                scene.setState(state)
                var pose = Pose()
                for _ in 0..<180 { pose = scene.advance(1.0/60, hour: 12) }
                if state == .cooking { seen.insert(pose.words) }
                else { precondition(pose.words == state.caption) }
            }
        }
        precondition(seen == Set(WorkCaptions.cooking.lines))

        // An urgent status or a specific action takes precedence mid-turn.
        for status in [OrbState.waiting, .failed, .interrupted, .completed, .coding, .searching] {
            for at in [245, 370, 430] {
                var live = Oracle(hour: nil)
                live.setState(.cooking)
                for _ in 0..<at { _ = live.advance(1.0/60, hour: 12) }
                live.setState(status)
                var pose = Pose()
                for _ in 0..<300 { pose = live.advance(1.0/60, hour: 12) }
                precondition(pose.words == status.caption && !live.answering)
            }
        }
        print("24 work captions, paired reveals, two complete cycles, tool interruptions and reduced motion verified.")
    }
}
