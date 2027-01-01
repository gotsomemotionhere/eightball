import Foundation

enum WishCheck {
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64 = 60
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state
        }
    }

    private static func checkDraws(_ deck: [Wish]) {
        let rare = Wish("ASK A", "PRO", "I’M A", "BALL")
        precondition(deck.contains(rare) && rare == Wishes.rare)
        let ordinary = Set(deck).subtracting([rare])
        var random = Seeded()
        var bag = WishBag()
        var last: Wish?
        var lastOrdinary: Wish?
        var seen = Set<Wish>()
        var rareCount = 0
        let draws = 200_000
        for _ in 0..<draws {
            let pick = bag.draw(from: deck, using: &random)
            precondition(pick != last)
            last = pick
            if pick == rare {
                rareCount += 1
                continue
            }
            if seen.isEmpty { precondition(pick.echo != nil && pick != lastOrdinary) }
            precondition(seen.insert(pick).inserted)
            lastOrdinary = pick
            if seen.count == ordinary.count {
                precondition(seen == ordinary)
                seen.removeAll(keepingCapacity: true)
            }
        }
        precondition((0.0135...0.0165).contains(Double(rareCount) / Double(draws)))
        print("ASK A PRO appeared \(rareCount) times in \(draws) seeded draws.")
    }

    static func check(_ prev: Pose, _ pose: Pose, step: Double) {
        if pose.words != prev.words {
            precondition(prev.motion.w < 0.0001 && pose.motion.w < 0.0001, "Visible switch")
        }
        precondition((0...1).contains(pose.omen))
        let dy = pose.motion.y - prev.motion.y
        precondition(abs(atan2(sin(dy),cos(dy))) < 6.7 * Float(step))
    }
    static func run() throws {
        let dt = 1.0/60
        do {
            let deck = Wishes.english
            precondition(deck.count == 30 && Set(deck.map(\.opening)).count == deck.count)
            precondition(deck.dropLast(12).allSatisfy { $0.echo != nil })
            precondition(deck.suffix(12).allSatisfy { $0.echo == nil })
            // Shuffle joins the two lines and the previews use the first two pairs.
            let faces = deck.flatMap { [$0.opening, $0.echo].compactMap { $0 } }
            precondition(Set(faces.map { $0.top + " " + $0.bottom }).count == faces.count)
            precondition(deck.prefix(2).allSatisfy { $0.echo != nil })
            checkDraws(deck)
            for wish in deck {
                let expected = [wish.opening, wish.echo].compactMap { $0 }
                for words in expected {
                    precondition((words.top + words.bottom).allSatisfy { $0.isASCII || $0 == "’" })
                    let mask = try words.makeMask()
                    precondition(mask.prefix(512*150).max() == 255 && mask.suffix(512*160).max() == 255)
                    for y in [0, 151, 319] { precondition(mask[(y*512)..<((y+1)*512)].max() == 0) }
                }
                for quiet in [false, true] {
                    var scene = Oracle(hour: 12, reducedMotion: quiet)
                    scene.setState(.idle)
                    scene.beginWish(wish, automatic: false)
                    var prior = scene.advance(0, hour: 12)
                    var glimpses = [Inscription]()
                    var restored: Inscription?
                    for frame in 0..<1080 {
                        if frame == 275 { scene.setState(.searching) }
                        if frame == 408 { scene.setState(.team) }
                        let pose = scene.advance(dt, hour: 12)
                        check(prior, pose, step: dt)
                        if quiet { precondition(pose.omen == 0 && pose.motion.y == 0) }
                        if scene.answering, pose.motion.w >= 0.99, let current = scene.whisper, glimpses.last != current {
                            glimpses.append(current)
                            if !quiet { precondition(pose.omen > 0.97) }
                        }
                        // A sustained tool may have advanced to its next caption by
                        // the last frame. Check the first legible status on return.
                        if !scene.answering && restored == nil && pose.motion.w == 1 && !expected.contains(pose.words) {
                            restored = pose.words
                        }
                        prior = pose
                    }
                    precondition(!scene.answering && glimpses == expected && restored == OrbState.team.caption)
                }
            }
            print("\(deck.count) distinct answers, \(faces.count) faces, shuffled cycles and live return verified.")
        }
        for fps in [18,30,60,120] {
            let step = 1.0 / Double(fps)
            for spot in 0..<50 {
                var scene = Oracle(hour: 12)
                scene.setState(.command)
                var prior = scene.advance(0, hour: 12)
                var returnedToPainting = false
                for i in 0..<(fps*28) {
                    if i == fps*4 + fps*spot/10 { scene.ask() }
                    if i == fps*11 { scene.setState(.painting) }
                    let frame = scene.advance(step, hour: 12)
                    check(prior, frame, step: step)
                    if i > fps*11 && !scene.answering && frame.words == OrbState.painting.caption && frame.motion.w == 1 {
                        returnedToPainting = true
                    }
                    prior = frame
                }
                precondition(!scene.answering && returnedToPainting)
            }
        }
        var scene = Oracle(hour: 12)
        scene.setState(.idle)
        for _ in 0..<2700 {
            _ = scene.advance(dt, hour: 12)
            if scene.answering { break }
        }
        precondition(scene.answering)
        scene.setState(.coding)
        precondition(!scene.answering)
        for _ in 0..<420 { _ = scene.advance(dt, hour: 12) }
        scene.ask()
        precondition(scene.answering)
        scene.ask()
        precondition(!scene.answering)
        scene.ask()
        scene.setState(.failed)
        precondition(!scene.answering)
        scene.setState(.idle)
        scene.spontaneous = false
        for _ in 0..<8000 {
            _ = scene.advance(dt, hour: 12)
            precondition(!scene.answering)
        }
        scene.ask()
        scene.setPreview(.snooze)
        precondition(!scene.answering && scene.preview == .snooze)
        print("200 mid-turn interactions, automatic hint, interruptions, tour and opt-out passed.")
    }
}
