import CoreGraphics
import simd

/// Track the turning points of one mouse drag in screen points, not pixels.
/// A drag can start anywhere and the first stroke defines the shake axis.
struct Shake {
    private let travel: Double
    private var peak: SIMD2<Double>
    private var axis = SIMD2<Double>.zero
    private var peakTime: Double
    private var started: Double
    private var reversals = 0
    private(set) var ready = false
    private(set) var cursor: SIMD2<Double>

    init(at point: SIMD2<Double>, time: Double, diameter: Double) {
        travel = min(25, max(15, diameter * 0.20))
        peak = point
        cursor = point
        peakTime = time
        started = time
    }

    var charge: Double { ready ? 1 : Double(reversals) / 3 }
    var direction: Double { (abs(axis.x) > abs(axis.y) ? axis.x : axis.y) < 0 ? -1 : 1 }

    // An incomplete gesture should settle even if the mouse stops sending events.
    func charge(at time: Double) -> Double {
        ready || (time - peakTime <= 0.38 && time - started <= 1.15) ? charge : 0
    }

    mutating func move(to point: SIMD2<Double>, time: Double) {
        cursor = point
        guard !ready else { return }
        let delta = point - peak
        let along = simd_dot(delta, axis)
        let age = time - peakTime
        if age > 0.38 || age < 0 || time - started > 1.15 {
            axis = .zero
            reversals = 0
            started = time
        } else if axis == .zero {
            guard simd_length_squared(delta) >= travel * travel else { return }
            axis = simd_normalize(delta)
            started = time
        } else if along <= 0 {
            guard along <= -travel else { return }
            // Wide arcs and slow corrections are repositioning, not a shake.
            if -along < 0.72 * simd_length(delta) || -along < 105 * age {
                reversals = 0
                started = time
                axis = simd_normalize(delta)
            } else {
                axis = -axis
                reversals += 1
                ready = reversals == 3
            }
        }
        peak = point
        peakTime = time
    }
}

/// Sample displacement once per rendered frame. Trackpad and mouse event rates
/// can differ by an order of magnitude even at the same physical speed.
struct ShakeFlow {
    private var last: SIMD2<Double>?
    private var wave = SIMD3<Double>.zero

    mutating func advance(_ dt: Double, cursor: SIMD2<Double>?, charge: Double,
                          reducedMotion: Bool) -> SIMD3<Float> {
        defer { last = cursor }
        guard !reducedMotion else { wave = .zero; return .zero }
        guard charge > 0 || wave != .zero else { return .zero }
        var target = SIMD3(0, 0, charge)
        if let last, let cursor, charge > 0 {
            let delta = cursor - last
            let vector = delta / max(1, 520 * dt, simd_length(delta))
            target.x = vector.x
            target.y = vector.y
        }
        let response = 1 - exp(-dt / (charge > 0 ? 0.040 : 0.063))
        wave += (target - wave) * response
        if charge == 0 && simd_length_squared(wave) < 0.000025 { wave = .zero }
        return SIMD3<Float>(wave)
    }
}

/// Window motion uses wall time so the orb lands consistently at any animation speed.
struct ShakeReturn {
    let home: CGPoint
    private let from: CGPoint
    private let start: Double
    let duration: Double

    init(from: CGPoint, home: CGPoint, start: Double) {
        self.home = home
        self.from = from
        self.start = start
        let distance = hypot(from.x - home.x, from.y - home.y)
        duration = min(0.98, 0.56 + 0.025 * sqrt(distance))
    }

    func position(at time: Double) -> CGPoint {
        let t = max(0, (time - start) / duration)
        guard t < 1 else { return home }
        // Zero velocity at both ends, with a longer glide into the resting point.
        let progress = t * t * (6 - t * (8 - 3 * t))
        return CGPoint(x: from.x + (home.x - from.x) * progress,
                       y: from.y + (home.y - from.y) * progress)
    }
}
