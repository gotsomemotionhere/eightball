import Foundation

enum AnswerStyle: Int, CaseIterable {
    case hints, classic
    var title: String {
        switch self {
        case .hints: "Route 60"
        case .classic: "Classic"
        }
    }
}

struct Wish: Hashable {
    let opening: Inscription
    let echo: Inscription?

    init(_ a: String, _ b: String, _ c: String, _ d: String) {
        opening = Inscription(a,b)
        echo = Inscription(c,d)
    }
    init(_ a: String, _ b: String) {
        opening = Inscription(a,b)
        echo = nil
    }
}

// Two-part readings followed by twelve single answers.
enum Wishes {
    static let rare = Wish("ASK A", "PRO", "I’M A", "BALL")
    static let english: [Wish] = [
        .init("BAD", "IDEA", "I’M", "IN"),
        .init("TWO", "ROADS", "SAME", "DINER"),
        .init("IT CAN", "WAIT", "CAN", "YOU?"),
        .init("FLIP A", "COIN", "BOTH", "HEADS"),
        .init("GO", "SLOW", "TIME", "WON’T"),
        .init("I CAN", "TELL", "BUT I", "WON’T"),
        .init("NO", "WAY", "MAKE", "ONE"),
        .init("BET ON", "YOU", "I", "DID"),
        .init("YOU", "PICK", "I JUST", "SPIN"),
        .init("IT’S A", "SIGN", "SPEED", "LIMIT"),
        .init("CALL", "HOME", "YOU", "ANSWER"),
        .init("GO", "ALONE", "WE’LL", "WATCH"),
        .init("CHAT", "SAYS", "SEND", "IT"),
        rare,
        .init("WRONG", "TURN?", "BEST", "ONE"),
        .init("NO", "SHOT", "CLIP", "IT"),
        .init("LONG", "ODDS", "I LIKE", "THEM"),
        .init("BE", "BRAVE", "I’LL", "WAIT"),

        // Short answers stay on one face.
        .init("GO", "AHEAD"),
        .init("HARD", "PASS"),
        .init("SLEEP", "ON IT"),
        .init("TOO", "SOON"),
        .init("WORTH", "IT"),
        .init("KEEP", "GOING"),
        .init("NO", "DOUBT"),
        .init("YOU", "WISH"),
        .init("AFTER", "DARK"),
        .init("PICK", "BOTH"),
        .init("NOT", "TODAY"),
        .init("ASK", "THEM")
    ]
}

/// Ordinary answers cycle without replacement. A rare draw leaves the cycle intact.
struct WishBag {
    private var remaining = [Wish]()
    private var lastOrdinary: Wish?
    private var lastWasRare = false

    mutating func draw(from choices: [Wish]) -> Wish {
        var random = SystemRandomNumberGenerator()
        return draw(from: choices, using: &random)
    }

    mutating func draw<R: RandomNumberGenerator>(from choices: [Wish], using random: inout R) -> Wish {
        precondition(!choices.isEmpty)
        if choices.count == 1 { return choices[0] }
        // A rare answer cannot immediately repeat. After the first draw,
        // 197/200 of draws are eligible, so (197/200) × (3/197) = 1.5%.
        let tickets = lastOrdinary == nil ? 200 : 197
        if !lastWasRare, Int.random(in: 0..<tickets, using: &random) < 3, choices.contains(Wishes.rare) {
            lastWasRare = true
            return Wishes.rare
        }
        if remaining.isEmpty {
            remaining = choices.filter { $0 != Wishes.rare }
            remaining.shuffle(using: &random)
            // Start on a two-part reading and avoid a repeat across the seam.
            if let index = remaining.lastIndex(where: { $0.echo != nil && $0 != lastOrdinary })
                        ?? remaining.lastIndex(where: { $0 != lastOrdinary }) {
                remaining.swapAt(index, remaining.count - 1)
            }
        }
        let pick = remaining.removeLast()
        lastOrdinary = pick
        lastWasRare = false
        return pick
    }
}
