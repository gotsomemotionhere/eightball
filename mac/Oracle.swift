import Foundation

private func smooth(_ lower: Double, _ upper: Double, _ value: Double) -> Double {
    let u = min(1, max(0, (value - lower) / (upper - lower)))
    return u * u * (3 - 2 * u)
}

private struct Deck {
    static let byRequest = [
        Inscription("TRY", "IT"), Inscription("PLOT", "TWIST"),
        Inscription("ASK", "AGAIN"), Inscription("GO", "ON"),
        Inscription("WHY", "NOT"), Inscription("NO", "CLUE"),
        Inscription("COIN", "FLIP"), Inscription("ASK", "MOM"),
        Inscription("NICE", "TRY"), Inscription("RISK", "IT"),
        Inscription("FATE", "404"), Inscription("TRY", "TEA")
    ]
    static let idle = [
        Inscription.ready, Inscription("READ", "ON"),
        Inscription("YOUR", "CALL"), Inscription("NOT", "SURE")
    ]
    static func local(hour: Int) -> Inscription {
        switch hour {
        case 6..<12: return Inscription("FIRST", "SIP")
        case 12..<18: return Inscription("WHAT", "IF")
        case 18..<23: return Inscription("ONE", "MORE")
        default: return Inscription("STILL", "UP")
        }
    }
    private var requestIndex = 0
    private var restingIndex = 0

    mutating func next(tapped: Bool, hour: Int?, excluding previous: Inscription) -> Inscription {
        if tapped {
            let answer = Self.byRequest[requestIndex]
            requestIndex = (requestIndex + 1) % Self.byRequest.count
            return answer
        }
        let count = Self.idle.count + (hour == nil ? 0 : 1)
        func advance() -> Inscription {
            let index = restingIndex % count
            restingIndex = (index + 1) % count
            if let hour, index == Self.idle.count { return Self.local(hour: hour) }
            return Self.idle[index]
        }
        let answer = advance()
        return answer == previous ? advance() : answer
    }
}

enum OrbState: String, Sendable, CaseIterable {
    case idle, working, coding, tool, waiting, completed, failed, interrupted, offline
    case searching, painting, viewing, team, packing, snooze, command, cooking

    static let reactions: [Self] = [
        .searching, .painting, .viewing, .team, .packing, .snooze, .command, .cooking, .completed
    ]

    var busy: Bool {
        switch self {
        case .working, .coding, .tool, .searching, .painting, .viewing, .team, .packing, .command, .cooking: true
        default: false
        }
    }

    var title: String { labels.title }
    var caption: Inscription { labels.face }

    private var labels: (title: String, face: Inscription) {
        switch self {
        case .idle:        ("Idle", .init("WHAT", "IF"))
        case .working:     ("Working", .init("LET ME", "THINK"))
        case .coding:      ("Editing files", .init("IN", "FLOW"))
        case .tool:        ("Using a tool", .init("ON", "IT"))
        case .waiting:     ("Waiting for input", .init("YOUR", "CALL"))
        case .completed:   ("Answer ready", .init("READ", "ON"))
        case .failed:      ("Task failed", .init("NOT", "SURE"))
        case .interrupted: ("Task interrupted", .init("ON", "HOLD"))
        case .offline:     ("Offline", .init("OFF", "LINE"))
        case .searching:   ("Searching the web", .init("DEEP", "DIVE"))
        case .painting:    ("Creating an image", .init("ART", "MODE"))
        case .viewing:     ("Viewing an image", .init("ZOOM", "IN"))
        case .team:        ("Working with agents", .init("CLONE", "ARMY"))
        case .packing:     ("Compacting context", .init("ZIP", "IT"))
        case .snooze:      ("Timed pause", .init("POWER", "NAP"))
        case .command:     ("Running a command", .init("RUN", "IT"))
        case .cooking:     ("Long task", .init("LET ME", "COOK"))
        }
    }

    var accents: SIMD4<Float> {
        switch self {
        case .searching: [1,0,0,0]
        case .painting: [0,1,0,0]
        case .viewing: [0,0,1,0]
        case .team: [0,0,0,1]
        default: .zero
        }
    }

    var extra: SIMD4<Float> {
        switch self {
        case .packing: [1,0,0,0]
        case .snooze: [0,1,0,0]
        case .command: [0,0,1,0]
        case .cooking: [0,0,0,1]
        default: .zero
        }
    }

    // One breath spans ordinary work, edits and tool calls. The same 350 ms
    // response as the other glass effects rounds the peak to about 34%.
    fileprivate func glass(at workAge: Double) -> SIMD4<Float> {
        switch self {
        case .working, .coding, .tool:
            let t = workAge.truncatingRemainder(dividingBy: 5.4)
            let breath = smooth(0, 1.70, t) - smooth(1.70, 3.48, t)
            return .init(0, 0, 0, Float(0.37 * breath))
        default: return extra
        }
    }

    // Let the water carry most of the gesture. The port remains legible.
    fileprivate func gesture(at t: Double) -> SIMD3<Double> {
        let onset = sin(t * 4.4) * exp(-1.4 * t)
        switch self {
        case .working:     return .init(0.05 * sin(1.8*t), 0.02, 0.14 * sin(2.2*t))
        case .coding:      return .init(0.09 * sin(2.1*t), -0.04, 0.32 * sin(2.3*t))
        case .tool:        return .init(0.09 * sin(1.6*t), 0.04, -0.21 * sin(1.7*t))
        case .waiting:     return .init(0, 0.12 + 0.03 * sin(1.9*t), 0.18)
        case .completed:   return .init(0, 0.36 * onset, 0.1 * onset)
        case .failed:      return .init(0.24 * onset, -0.13, -0.23)
        case .interrupted: return .init(0, -0.09, 0.12)
        case .offline:     return .init(0, -0.14, 0)
        case .searching:
            // A wide, unhurried sweep and a shallower return, like reading two lines.
            return .init(-0.255 * sin(1.65*t), 0.075 * cos(0.825*t), 0.36 * cos(1.65*t))
        case .painting:
            return .init(0.145 * sin(1.45*t), 0.105 * cos(1.45*t), 0.57 * sin(1.45*t - 0.5))
        case .viewing:
            return .init(-0.13 * sin(2.8*t) * exp(-0.6*t), 0.095 + 0.06 * sin(t), -0.14 * cos(t))
        case .team:
            let glance = tanh(2.2 * sin(2.35*t))
            return .init(0.19 * glance, 0.07 * cos(4.7*t), -0.24 * glance)
        case .packing:
            return .init(0.16 * sin(3*t) * exp(-t), -0.20 * exp(-0.65*t), 0.6 * onset)
        case .snooze:
            return .init(0.034 * sin(0.78*t), -0.25 + 0.068 * cos(1.35*t), 0.045 * sin(t))
        case .command:
            return .init(-0.22 * onset, 0.065 * cos(2.7*t), -0.27 * sin(2.7*t))
        case .cooking:
            return .init(0.052 * cos(1.4*t), 0.06 * sin(1.4*t), 0.43 * sin(2.3*t))
        case .idle:        return .zero
        }
    }
}

// Shuffle by sequence so a second line can answer the first on the next turn.
// These two decks are independent of the fortunes drawn by a click or shake.
struct WorkCaptions {
    static let completed = WorkCaptions([
        [OrbState.completed.caption], [.init("ALL", "DONE")],
        [.init("IT’S", "READY")], [.init("TAKE A", "LOOK")]
    ])
    static let working = WorkCaptions([
        [OrbState.working.caption],
        [.init("GIMME", "A SEC")],
        [.init("ON MY", "WAY")],
        [.init("I’LL", "DRIVE"), .init("GOT A", "MAP?")],
        [.init("I SAW", "THAT")],
        [.init("LOOK", "TWICE")],
        [.init("THE", "JUICE")]
    ])
    static let cooking = WorkCaptions([
        [OrbState.cooking.caption],
        [.init("STILL", "AT IT")],
        [.init("SIT", "TIGHT")],
        [.init("TAKE", "I-60"), .init("NO SUCH", "ROAD")],
        [.init("PICK A", "CARD"), .init("RED", "SPADE")],
        [.init("MAKE A", "WISH")],
        [.init("MAPS", "LIE")],
        [.init("BEEN", "HERE?")],
        [.init("FREE", "WILL?")],
        [.init("I KNOW", "A GUY"), .init("IT’S", "ME")],
        [.init("SHAKE", "ME"), .init("I GET", "DIZZY")],
        [.init("WE GO", "AGANE")]
    ])

    let sequences: [[Inscription]]
    var lines: [Inscription] { sequences.flatMap { $0 } }
    private var remaining: [Inscription] = []
    private var last: Inscription?

    private init(_ sequences: [[Inscription]]) {
        self.sequences = sequences
    }

    mutating func next() -> Inscription {
        if remaining.isEmpty {
            var order = sequences
            if let last {
                order.shuffle()
                if order[0].first == last { order.swapAt(0, 1) }
            } else {
                order[1...].shuffle()
            }
            remaining = order.flatMap { $0 }.reversed()
        }
        return remaining[remaining.count - 1]
    }

    var replyPending: Bool {
        guard let last else { return false }
        return sequences.contains { $0.count == 2 && $0.first == last }
    }

    // A tool can interrupt the roll while the setup is still underwater.
    // Keep that line queued until it has actually been readable.
    mutating func didShow(_ words: Inscription) {
        if remaining.last == words { last = remaining.removeLast() }
    }
}

// A success belongs to a turn, never to the words "READ ON" in the idle deck.
// Wait for the front face to be legible, then send three waves through the glass.
private struct CompletionLight {
    private var age: Double? = nil
    var pending: Bool { age != nil }
    mutating func start() { age = 0 }
    mutating func cancel() { age = nil }

    mutating func advance(_ dt: Double, visible: Bool, reduced: Bool) -> SIMD2<Float> {
        guard visible, let elapsed = age else { return .zero }
        let period = 0.90
        let duration = 3 * period
        let t = elapsed + dt
        guard t < duration else { cancel(); return .zero }
        age = t
        if reduced {
            let level = smooth(0, 0.46, t) - smooth(1.92, duration, t)
            return .init(Float(level * 0.46), 0.64)
        }
        let n = floor(t / period)
        let u = t / period - n
        let level = (smooth(0, 0.33, u) - smooth(0.40, 0.97, u)) * (1 - 0.17 * n)
        return .init(Float(level), Float(1 - (1-u)*(1-u)))
    }
}

// Status changes have their own envelope, independent of angular momentum.
// Receiving a new status cannot cut off a turn half way through.
struct Oracle {
    // Seconds after release. Even a long glide home finishes before the reveal.
    private enum ShakeTiming {
        static let settle = 1.00
        static let reveal = 1.32
        static let clear = 2.36
    }

    private struct Reading {
        enum Stage { case pending, first, last }
        let wish: Wish
        let automatic: Bool
        var stage: Stage = .pending
        var alreadyTurning = false
        var dwell = 0.0
    }

    // The last rendered turn, before pointer and live status offsets. A shake
    // can interrupt a roll, a caption change or even the preceding reveal.
    private struct Face {
        var angle = 0.0, pitch = 0.0, current = 0.0
        var immersion = 0.0, clarity = 1.0
    }

    private struct Passage {
        // A nil answer means a periodic turn, with no random prediction.
        var next: Inscription?
        let turning: Bool
        let requested: Bool
        let direction: Double
        let duration: Double
        var landing: Face?
        var braking: (start: Face, elapsed: Double)?
        var age = 0.0
        var rate = 1.0
    }

    private var deck = Deck()
    private var working = WorkCaptions.working
    private var cooking = WorkCaptions.cooking
    private var workLine: Inscription?
    private var wishes = WishBag()
    private var reading: Reading?
    private var shimmer: Float = 0
    private var finishedLines = WorkCaptions.completed
    private var finishedLine = OrbState.completed.caption
    private var completion = CompletionLight()
    private var sampleCompletion = CompletionLight()
    private var lastCompletionID: String?
    // A deliberate reading can outlast the desktop's completed status.
    private var completionStart: Int64?
    private var liveState: OrbState? { completion.pending ? .completed : latest }
    private var quietTime = Double.random(in: 28...42)
    var style: AnswerStyle
    var spontaneous = true
    var answering: Bool { reading != nil }
    var resting: Bool {
        guard !answering, preview == nil, passage == nil, cueAge == nil, stateAge > 2 else { return false }
        return state == .idle || state == .offline || state == nil
    }
    var whisper: Inscription? {
        guard let reading else { return nil }
        // The menu and VoiceOver should keep saying "Thinking…" during the pause.
        if let move = passage, move.landing != nil, move.age <= ShakeTiming.reveal { return nil }
        if words == reading.wish.opening || words == reading.wish.echo { return words }
        return nil
    }

    // The current trails the glass on the way home. One quiet pulse remains
    // after landing, then the water clears as the triangle rises.
    var residualSwirl: Double {
        guard let move = passage, move.landing != nil, move.next != nil, !reducedMotion else { return 0 }
        let t = move.age
        let wake = 0.72 * (1 - smooth(0, 1.06, t))
        let pulse = 0.36 * (smooth(0.60, 1.11, t) - smooth(1.11, 1.74, t))
        return wake + pulse
    }
    private var words: Inscription
    private var face = Face()
    private var passage: Passage?
    private var requestPending = false
    private var automaticCount = 0
    private var nextDirection = 1.0
    private var hold = 3.0
    private var seconds = 0.0
    private var aim = SIMD2<Double>.zero
    private var wake = 0.0
    private var turbulence = 0.0
    private var mobility = 1.0
    var contextual: Bool
    var reducedMotion = false

    private var state: OrbState?
    private var latest: OrbState?
    private(set) var preview: OrbState?
    private var tourIndex: Int?
    private var showTime = 0.0
    private var accents = SIMD4<Float>.zero
    private var extra = SIMD4<Float>.zero
    private var stateAge = 0.0
    private var workAge = 0.0
    private var rollDelay = 0.0
    private var manualHold = 0.0
    private var busyHold = 0.0
    private var cueAge: Double?
    private var gesture = SIMD3<Double>.zero
    private var nod = 0.0
    private var hourReadAt = -Double.infinity
    private var timeHint: Inscription?

    init(hour: Int?, reducedMotion: Bool = false, style: AnswerStyle = .hints) {
        self.words = hour.map(Deck.local(hour:)) ?? .ready
        self.contextual = hour != nil
        self.reducedMotion = reducedMotion
        self.mobility = reducedMotion ? 0 : 1
        self.style = style
    }

    mutating func setState(_ value: OrbState?, completionID: String? = nil, startedAt: Int64? = nil) {
        if value == .completed {
            let fresh = completionID.map { $0 != lastCompletionID } ?? (latest != .completed)
            if fresh {
                finishedLine = finishedLines.next()
                completionStart = startedAt
                completion.start()
            }
            lastCompletionID = completionID
        } else if value != .idle, completion.pending {
            // The reader can fall back to an older task when the 11 s result
            // expires. Keep the alert until the last wave. A new task wins.
            let resuming = (value?.busy == true || value == .snooze)
                && (startedAt ?? 0) > 0 && (startedAt ?? 0) < (completionStart ?? 0)
            if !resuming { completion.cancel() }
        }
        latest = value
        guard preview == nil else { return }
        if let reading {
            // An idle hint yields immediately. A deliberate question is allowed
            // to finish across ordinary tool events. Keep tracking live status.
            if reading.automatic || value == .waiting || value == .failed || value == .interrupted {
                finishWish()
            }
            return
        }
        transition(to: liveState)
    }

    // Preview is local to the renderer. The live connection keeps its newest
    // reading throughout, so the end of the tour never replays stale events.
    mutating func setPreview(_ value: OrbState?, tour: Bool = false) {
        if answering { finishWish() }
        if value != nil { passage?.next = nil }
        tourIndex = tour ? value.flatMap { OrbState.reactions.firstIndex(of: $0) } : nil
        preview = value
        if value == .completed { sampleCompletion.start() }
        else { sampleCompletion.cancel() }
        showTime = tourIndex == nil ? 6.5 : 4.4
        busyHold = 0
        transition(to: value ?? liveState)
        rollDelay = 2.8
        if value == nil && latest == nil { hold = 0 }
    }

    private mutating func transition(to value: OrbState?) {
        guard value != state else { return }
        if let value, value.busy && state?.busy != true {
            rollDelay = OrbState.reactions.contains(value) ? 4 : 2.25
        }
        if value?.busy != true { busyHold = 0 }
        state = value
        workLine = nil
        stateAge = 0
        manualHold = 0
        if value == .idle { quietTime = Double.random(in: 28...42) }
        hold = 3
        requestPending = false
        // A queued caption must never override a newer task or a disconnect.
        passage?.next = nil
    }

    mutating func ask() {
        if preview != nil {
            setPreview(nil)
            return
        }
        if answering {
            finishWish()
        } else if style != .classic && state != .waiting {
            drawWish(automatic: false)
        } else if let state, state != .idle {
            // Acknowledge the tap without hiding a status with a fortune.
            nod = 1
        } else {
            requestPending = true
        }
    }

    // The shake itself is the wind-up. Return along the shorter arc from the
    // actual pose on screen, without waiting for (or starting) a full turn.
    mutating func shake(direction: Double) {
        if preview != nil { setPreview(nil) }
        if answering { finishWish() }
        cueAge = nil
        var start = face
        start.angle = start.angle.remainder(dividingBy: 2 * .pi)
        let bearing = direction < 0 ? -1.0 : 1.0
        let wish = wishes.draw(from: Wishes.english)
        passage = Passage(next: wish.opening, turning: false, requested: false,
                          direction: bearing, duration: ShakeTiming.clear, landing: start)
        nextDirection = -bearing
        beginWish(wish, automatic: false)
    }

    private mutating func drawWish(automatic: Bool) {
        guard style == .hints else { return }
        let wish = wishes.draw(from: Wishes.english)
        beginWish(wish, automatic: automatic)
    }

    mutating func beginWish(_ wish: Wish, automatic: Bool) {
        guard preview == nil, !answering else { return }
        reading = Reading(wish: wish, automatic: automatic)
        requestPending = false
        manualHold = 0
        // If a turn is already underway, put the reply on its hidden side.
        // Past the midpoint we let it land, then do a quiet dive instead.
        if var move = passage {
            // A cancelled landing has no next face. Let it settle before handling a new tap.
            let canReplace = move.landing == nil ? move.age <= 0.45 * move.duration : move.next != nil
            if canReplace {
                move.next = wish.opening
                reading?.stage = .first
                reading?.dwell = wish.echo == nil ? 6.4 : 2.65
            } else {
                move.next = nil
                reading?.alreadyTurning = true
            }
            passage = move
        }
    }

    mutating func finishWish() {
        guard answering else { return }
        reading = nil
        if let move = passage, move.landing != nil {
            // A cancellation or urgent status skips the remaining thinking time.
            // Standalone mode has no incoming status to replace a submerged answer.
            if latest == nil && face.clarity == 0 { words = .ready }
            passage = Passage(next: nil, turning: false, requested: false,
                              direction: move.direction, duration: 0.90, landing: face)
        } else {
            passage?.next = nil
        }
        busyHold = 0
        transition(to: liveState)
        quietTime = Double.random(in: 52...84)
        rollDelay = 3.6
        if latest == nil { hold = 0 }
    }

    // One full turn for the question, then a much quieter change of heart.
    // Dwell time starts only after each inscription is completely clear.
    private mutating func advanceWish(_ dt: Double) {
        guard var current = reading, passage == nil, cueAge == nil else { return }
        if current.stage == .pending {
            let turn = !current.automatic && !reducedMotion && !current.alreadyTurning
            passage = Passage(next: current.wish.opening, turning: turn, requested: false,
                              direction: nextDirection, duration: turn ? 4.65 : 3.10)
            if turn { nextDirection *= -1 }
            current.stage = .first
            current.dwell = current.wish.echo == nil ? 6.4 : 2.65
        } else {
            current.dwell -= dt
            if current.dwell <= 0 {
                guard current.stage == .first, let echo = current.wish.echo else {
                    finishWish()
                    return
                }
                passage = Passage(next: echo, turning: false, requested: false,
                                  direction: nextDirection, duration: 2.85)
                current.stage = .last
                current.dwell = 4.8
            }
        }
        reading = current
    }

    private mutating func changeWorkLine() {
        switch state {
        case .working: workLine = working.next()
        case .cooking: workLine = cooking.next()
        default:
            // On sustained edits and tools, alternate the specific cue with
            // a remark. Let a two-turn joke finish before the action returns.
            guard let state, state.busy else { return }
            workLine = workLine == state.caption || (workLine != nil && working.replyPending)
                ? working.next() : state.caption
        }
    }

    private mutating func schedule(_ dt: Double, hour: () -> Int) -> Inscription? {
        if !answering, preview == nil, spontaneous, style != .classic,
           state == .idle || state == nil {
            quietTime -= dt
            if quietTime <= 0 && passage == nil && cueAge == nil {
                drawWish(automatic: true)
            }
        }
        if answering {
            advanceWish(dt)
            if answering { return nil }
        }
        if state == nil { hold -= dt }
        if state == .idle { manualHold = max(0, manualHold - dt) }
        let cycling = preview == nil && state?.busy == true
        if cycling, workLine == nil { changeWorkLine() }
        if passage == nil, cueAge == nil {
            if requestPending || (state == nil && hold <= 0) {
                let tap = requestPending
                let answer = deck.next(tapped: tap, hour: contextual ? hour() : nil, excluding: words)
                let spin = !reducedMotion && (tap || automaticCount % 3 == 0)
                passage = Passage(next: answer, turning: spin, requested: tap,
                                  direction: nextDirection, duration: spin ? 5.5 : 4.65)
                if spin { nextDirection *= -1 }
                if !tap { automaticCount += 1 }
                requestPending = false
            } else if preview == nil && state?.busy == true && rollDelay <= 0 {
                // Piggyback on the existing roll. Keep the current face if
                // a real status change has only just put it on screen.
                let replace = cycling && stateAge >= 2 && workLine == words
                if replace { changeWorkLine() }
                if reducedMotion {
                    // Let the normal caption fade handle the swap without a spin.
                    rollDelay = 8.05
                } else {
                    passage = Passage(next: replace ? workLine : nil, turning: true, requested: false,
                                      direction: nextDirection, duration: 4.45)
                    nextDirection *= -1
                }
            }
        }

        guard let state else { return nil }
        if cycling {
            // A roll with a queued face owns the swap under water. Don't start
            // a second caption fade or restore the old inscription afterwards.
            return passage?.next == nil ? workLine : nil
        }
        if state == .idle {
            if manualHold > 0 || passage?.next != nil { return nil }
            if contextual && seconds - hourReadAt >= 1 {
                timeHint = Deck.local(hour: hour())
                hourReadAt = seconds
            }
            return contextual ? timeHint : state.caption
        }
        if state == .completed && preview == nil { return finishedLine }
        return state.caption
    }

    private mutating func completionWave(_ dt: Double, clarity: Double, held: Bool) -> SIMD2<Float> {
        guard state == .completed else { return .zero }
        let caption = preview == nil ? finishedLine : OrbState.completed.caption
        let visible = !answering && !held && words == caption && clarity >= 0.90
        if visible && preview == nil { finishedLines.didShow(words) }
        return preview == nil
            ? completion.advance(dt, visible: visible, reduced: reducedMotion)
            : sampleCompletion.advance(dt, visible: visible, reduced: reducedMotion)
    }

    mutating func advance(_ dt: Double, hour: @autoclosure () -> Int,
                          pointer: SIMD2<Double> = .zero, inertia: Double = 0, charge: Double = 0,
                          realStep: Double? = nil) -> Pose {
        seconds += dt
        // Keep direct manipulation in sync with the cursor and panel return,
        // regardless of the selected speed for automatic turns and readings.
        let shakeStep = realStep ?? dt
        if preview != nil && passage == nil {
            showTime -= dt
            // Preview duration follows speed, but the waves use wall time.
            if showTime <= 0 && (!sampleCompletion.pending || showTime <= -0.8) {
                if let index = tourIndex, index + 1 < OrbState.reactions.count {
                    setPreview(OrbState.reactions[index + 1], tour: true)
                } else { setPreview(nil) }
            }
        }
        if state == .completed && latest != .completed && !completion.pending && preview == nil && !answering {
            transition(to: latest)
        }
        stateAge += dt
        // Keep the phase through a burst of activity, including specific
        // reactions that temporarily take over the glass.
        workAge = state?.busy == true ? workAge + dt : 0
        busyHold = max(0, busyHold - dt)
        if state?.busy == true && passage == nil { rollDelay -= dt }
        let damping = 1 - exp(-dt / 0.23)
        aim += (pointer - aim) * damping
        wake += (inertia - wake) * damping
        if charge > 0 || turbulence > 0.0001 {
            turbulence += (charge - turbulence) * (1 - exp(-shakeStep / (charge > 0 ? 0.065 : 0.18)))
        } else { turbulence = 0 }
        mobility += ((reducedMotion ? 0.0 : 1.0) - mobility) * damping
        let target = schedule(dt, hour: hour)
        let acting = answering ? nil : state
        var intent = acting?.gesture(at: stateAge) ?? .zero
        intent.y += 0.24 * nod
        nod *= exp(-dt / 0.2)
        gesture += (intent - gesture) * damping
        let mix = Float(1 - exp(-dt / 0.35))
        accents += ((acting?.accents ?? .zero) - accents) * mix
        var glass = acting?.glass(at: workAge) ?? .zero
        if turbulence > 0 { glass.w *= Float(1 - smooth(0.04, 0.52, turbulence)) }
        extra += (glass - extra) * mix
        shimmer += ((answering ? 1 : 0) - shimmer) * Float(1 - exp(-dt / 0.52))

        var angle = 0.0, pitch = 0.0, current = 0.0
        var immersion = 0.0, clarity = 1.0
        if var move = passage {
            if move.landing != nil {
                move.age += shakeStep
            } else {
                // A gentle acceleration into the landing shortens the wait if
                // a decision arrives while the window is on the far side.
                let priority = move.next == nil && (state?.busy == false || preview != nil)
                move.rate += ((priority ? 1.38 : 1) - move.rate) * damping
                move.age += dt * move.rate
            }
            let t = move.age / move.duration
            if let start = move.landing {
                let settle = 1 - smooth(0, min(ShakeTiming.settle, move.duration), move.age)
                angle = start.angle * settle
                pitch = start.pitch * settle
                current = start.current * settle
                if let answer = move.next {
                    let dive = smooth(0, 0.18, move.age)
                    clarity = start.clarity * (1 - dive) + smooth(ShakeTiming.reveal, move.duration, move.age)
                    immersion = start.immersion + (1 - start.immersion) * dive
                              - smooth(1.08, move.duration, move.age)
                    // Swap at depth. Keep a beat of clear water before the letters appear.
                    if move.age >= ShakeTiming.settle { words = answer }
                } else {
                    let rise = smooth(0.36, move.duration, move.age)
                    clarity = start.clarity + (1 - start.clarity) * rise
                    immersion = start.immersion * (1 - rise)
                }
            } else {
                clarity = 1 - smooth(0.02, 0.39, t) + smooth(0.58, 0.96, t)
                immersion = smooth(0, 0.45, t) - smooth(0.50, 1, t)
                if t >= 0.5, let answer = move.next { words = answer }
            }
            // Stop an in-flight roll along the shorter arc without changing
            // the timing of the hidden caption swap. Never restart this roll.
            if move.turning && reducedMotion && move.braking == nil {
                var start = face
                start.angle = start.angle.remainder(dividingBy: 2 * .pi)
                move.braking = (start, 0)
            }
            if var brake = move.braking {
                brake.elapsed += shakeStep
                let duration = 0.24 + 0.70 * abs(brake.start.angle) / .pi
                let weight = 1 - smooth(0, duration, brake.elapsed)
                angle = brake.start.angle * weight
                pitch = brake.start.pitch * weight
                current = brake.start.current * weight
                move.braking = brake
            } else if move.turning {
                let u = min(1, max(0, (t - 0.08) / 0.81))
                let a = 2 * Double.pi * u
                angle = move.direction * (a - sin(a))
                pitch = 0.16 * sin(a) * (1 - cos(a))
                current = -0.46 * move.direction * sin(a) * (1 - cos(a))
            }
            if t >= 1 {
                passage = nil
                hold = move.requested ? 7 : 5.65
                rollDelay = 3.6
                if move.requested && move.next != nil && state == .idle { manualHold = 7 }
            } else {
                passage = move
            }
        }

        // Coalesce nearby updates at the bottom of a single dive. The mask is
        // changed only after reaching zero visibility and before surfacing.
        // Preserve a short reading interval during batches of tools and edits.
        // A terminal state or an input request bypasses the busy hold.
        if let target, target != words, cueAge == nil, busyHold == 0 { cueAge = 0 }
        if let age = cueAge {
            let t = age + dt
            let visibility = 1 - smooth(0, 0.34, t) + smooth(0.60, 1.12, t)
            let depth = smooth(0, 0.43, t) - smooth(0.59, 1.16, t)
            clarity *= visibility
            immersion += (1 - immersion) * depth
            if (0.45...0.57).contains(t), let target { words = target }
            cueAge = t >= 1.16 ? nil : t
            if cueAge == nil && state?.busy == true { busyHold = 1.2 }
        }

        let yawBias = 0.049 * sin(0.62 * seconds) + 0.118 * aim.x - 0.21 * wake + gesture.x
        let tiltBias = 0.029 * sin(0.75 * seconds + 0.8) + 0.103 * aim.y + gesture.y
        var tide = 0.065 * sin(1.1 * seconds) + current + 0.62 * wake + gesture.z
        if turbulence > 0 {
            let energy = turbulence * mobility
            tide += 0.52 * energy * sin(15 * seconds)
            immersion = max(immersion, 0.60 * smooth(0.04, 1, energy))
            // Fade lettering even under Reduce Motion, which omits the dive.
            clarity = min(clarity, 1 - smooth(0.08, 0.52, turbulence))
        }
        if clarity >= 0.98, !answering, preview == nil, words == workLine {
            if state == .cooking { cooking.didShow(words) }
            else if state?.busy == true { working.didShow(words) }
        }
        face = Face(angle: angle, pitch: pitch, current: current, immersion: immersion, clarity: clarity)
        return Pose(words: words,
                    motion: .init(Float(seconds), Float(angle + yawBias * mobility),
                                  Float(pitch + tiltBias * mobility), Float(clarity)),
                    slosh: Float(min(1, max(-1, tide * mobility))),
                    immersion: Float(immersion * mobility),
                    accents: accents * Float(mobility), extra: extra * Float(mobility),
                    wave: completionWave(shakeStep, clarity: clarity, held: turbulence > 0.04),
                    omen: shimmer * Float(mobility))
    }
}
