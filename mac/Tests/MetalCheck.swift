import Foundation
import Metal

enum MetalCheck {
    static func run() throws {
        guard MTLCreateSystemDefaultDevice() != nil else {
            print("Skipping GPU check because no Metal device is available.")
            return
        }
        let renderer = try LensRenderer(shaderURL: URL(fileURLWithPath: "Lens.metal"))
        let side = 176
        let spec = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: side, height: side, mipmapped: false
        )
        spec.storageMode = .shared
        spec.usage = [.renderTarget]
        guard let target = renderer.device.makeTexture(descriptor: spec) else {
            throw OrbError("Offscreen Metal texture creation failed.")
        }
        func pixels(_ pose: Pose) throws -> [UInt8] {
            let command = try renderer.draw(pose, into: target)
            command.commit()
            command.waitUntilCompleted()
            guard command.status == .completed else { throw OrbError("Metal render failed.") }
            var pixels = [UInt8](repeating: 0, count: side * side * 4)
            pixels.withUnsafeMutableBytes {
                target.getBytes($0.baseAddress!, bytesPerRow: side * 4,
                                from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
            }
            return pixels
        }
        // The water should follow the gesture without changing the silhouette
        // or leaving a blue edge behind in the shell cache.
        let still = Pose(motion: .init(1, 0, 0, 0), immersion: 0.6)
        var shake = still
        shake.shake = .init(1, 0, 1)
        let before = try pixels(still)
        let right = try pixels(shake)
        shake.shake.x = -1
        let left = try pixels(shake)
        let after = try pixels(still)
        precondition(before == after && before != right && left != right)
        for index in stride(from: 3, to: before.count, by: 4) {
            precondition(before[index] == right[index] && before[index] == left[index])
        }
        // Both flame intensities belong inside the lower half of the glass.
        // Allow two pixels of antialiasing at the rim of the lens.
        var task = Oracle(hour: nil)
        task.setState(.working)
        for _ in 0..<120 { _ = task.advance(1/60, hour: 12) }
        let gentle = task.advance(0, hour: 12).extra
        let center = Double(side - 1) / 2
        let glassRadius = Double(side) * 0.455 * 0.633
        for yaw in [Float(0), .pi] {
            var sample = Pose(motion: .init(1, yaw, 0, 1))
            let plain = try pixels(sample)
            sample.extra = gentle
            let working = try pixels(sample)
            sample.extra = OrbState.cooking.extra
            let cooking = try pixels(sample)
            sample.extra = .zero
            sample.wave = .init(1, 0.62)
            let ready = try pixels(sample)
            var glow = 0, fire = 0, blue = 0
            for i in stride(from: 0, to: plain.count, by: 4) {
                let dy = Double(i/4 / side) - center
                let distance = hypot(Double(i/4 % side) - center, dy)
                precondition(plain[i+3] == working[i+3] && plain[i+3] == cooking[i+3] && plain[i+3] == ready[i+3])
                if yaw != 0 || distance >= glassRadius + 2 {
                    precondition(plain[i..<i+4] == working[i..<i+4], "Glow leaked onto the shell or the 8.")
                    precondition(plain[i..<i+4] == cooking[i..<i+4], "Flame leaked onto the shell or the 8.")
                } else if dy > 0 && distance < glassRadius &&
                            Int(cooking[i+2]) - Int(plain[i+2]) > 80 &&
                            Int(cooking[i+1]) - Int(plain[i+1]) > 25 {
                    fire += 1
                    if Int(working[i+2]) - Int(plain[i+2]) > 25 &&
                       Int(working[i+1]) - Int(plain[i+1]) > 8 &&
                       Int(cooking[i+2]) - Int(working[i+2]) > 15 { glow += 1 }
                }
                // Completion waves stay visible on either face and spare the text.
                if distance < 20 {
                    precondition(plain[i..<i+4] == ready[i..<i+4])
                }
                if Int(ready[i]) - Int(plain[i]) > 80 { blue += 1 }
            }
            if yaw == 0 {
                precondition(fire > 45, "Missing amber flame in the lower glass.")
                precondition(glow > 45, "Working glow must be visible and dimmer than the long-task flame.")
            }
            precondition(blue > 2500)
            sample.wave = .zero
            let restored = try pixels(sample)
            precondition(restored == plain)
        }
        // A sweep through all captions exercises the glyph cache's eviction path.
        for wish in Wishes.english {
            for face in [wish.opening, wish.echo].compactMap({ $0 }) {
                try autoreleasepool {
                    let image = try pixels(Pose(words: face, omen: 1))
                    precondition(image[3] == 0 && image[(side / 2 * side + side / 2) * 4 + 3] == 255)
                }
            }
        }
        print("Rendered every Route 60 inscription offscreen in Metal.")
    }
}
