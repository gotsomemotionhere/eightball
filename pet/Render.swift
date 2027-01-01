import Accelerate
import CoreGraphics
import Foundation
import ImageIO
import Metal
import UniformTypeIdentifiers

/// Bake the app’s Metal material into idle strips and the two live-status rows.
@main
enum Render {
    static let cellWidth = 192, cellHeight = 208
    static let side = 118, scale = 4
    static let columns = 4, frames = 6
    static let color = CGColorSpace(name: CGColorSpace.sRGB)!
    static let format = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

    // Idle holds (ms): 1680, 660, 660, 840, 840, 1920.
    // Hold the opening across the seam. Hide both swaps under water.
    static func pose(_ wish: Wish, _ frame: Int) -> Pose {
        let face = (2...3).contains(frame) ? (wish.echo ?? wish.opening) : wish.opening
        let phase = Float(frame % 5) * (.pi * 2 / 5)
        let dip = (1 - cos(phase)) / 2
        let clarity: [Float] = [1, 0.04, 0.98, 1, 0.04, 1]
        let depth: [Float] = [0, 0.92, 0.02, 0, 0.92, 0]
        return Pose(words: face, motion: .init(1.2 + dip, 0.038 * sin(phase), -0.033 * dip, clarity[frame]),
                    slosh: 0.085 * sin(phase), immersion: depth[frame], omen: 1 - 0.09 * dip)
    }

    // Codex replays this turn for tasks of any duration. The inner glow
    // crests as the glass faces us (frame 5) and fades across the loop seam.
    static func running(_ frame: Int) -> Pose {
        let turn = 2 * Float.pi * Float(frame + 1) / Float(frames)
        let glow = 0.34 * sqrt(max(0, cos(turn)))
        return Pose(motion: .init(1.2 + 0.3 * sin(turn), turn, 0, frame == frames - 1 ? 1 : 0),
                    extra: .init(0, 0, 0, glow))
    }

    // Two outward sweeps. The text remains readable through both pulses.
    static func review(_ frame: Int) -> Pose {
        let power: [Float] = [0, 0.70, 0.24, 0.08, 0.54, 0]
        let travel: [Float] = [0, 0.46, 0.94, 0.1, 0.57, 1]
        return Pose(words: Inscription("READ", "ON"), motion: .init(1.2, 0, 0, 1),
                    wave: .init(power[frame], travel[frame]))
    }

    static func save(_ image: CGImage, to url: URL) throws {
        let data = NSMutableData()
        guard let png = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { throw OrbError("Could not prepare \(url.lastPathComponent).") }
        CGImageDestinationAddImage(png, image, nil)
        guard CGImageDestinationFinalize(png) else { throw OrbError("Could not encode \(url.lastPathComponent).") }
        try (data as Data).write(to: url, options: .atomic)
    }

    static func updateClassic(_ render: (Pose) throws -> CGImage) throws {
        let url = URL(fileURLWithPath: "classic.png")
        // Keep the existing sheet in straight RGBA. Drawing it through a
        // premultiplied context would round away color at translucent edges.
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width == 8 * cellWidth, image.height == 11 * cellHeight,
              image.bitsPerComponent == 8, image.bitsPerPixel == 32, image.alphaInfo == .last,
              let original = image.dataProvider?.data,
              CFDataGetLength(original) >= image.height * image.bytesPerRow
        else { throw OrbError("Expected a 1536 × 2288 RGBA8 classic.png.") }

        let width = frames * cellWidth, height = 2 * cellHeight
        guard let strips = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                     bytesPerRow: width * 4, space: color,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw OrbError("Could not allocate the status rows.") }
        strips.clear(CGRect(x: 0, y: 0, width: width, height: height))
        strips.interpolationQuality = .high
        strips.setBlendMode(.copy)
        for frame in 0..<frames {
            let x = frame * cellWidth + (cellWidth - side) / 2
            let top = 87  // Existing classic rows use a centre 146 px below the cell top.
            let rect = CGRect(x: x, y: height - top - side, width: side, height: side)
            strips.draw(try render(running(frame)), in: rect)
            strips.draw(try render(review(frame)), in: rect.offsetBy(dx: 0, dy: -CGFloat(cellHeight)))
        }

        // Only write columns 0–5 of rows 7–8. The larger destination stride
        // skips both unused cells and leaves every other pixel untouched.
        var pixels = original as Data
        let status = pixels.withUnsafeMutableBytes { bytes in
            var input = vImage_Buffer(data: strips.data, height: vImagePixelCount(height),
                                      width: vImagePixelCount(width), rowBytes: strips.bytesPerRow)
            var output = vImage_Buffer(data: bytes.baseAddress!.advanced(by: 7 * cellHeight * image.bytesPerRow),
                                       height: input.height, width: input.width, rowBytes: image.bytesPerRow)
            return vImageUnpremultiplyData_RGBA8888(&input, &output, vImage_Flags(kvImageNoFlags))
        }
        guard status == kvImageNoError, let provider = CGDataProvider(data: pixels as CFData),
              let updated = CGImage(width: image.width, height: image.height, bitsPerComponent: 8,
                                    bitsPerPixel: 32, bytesPerRow: image.bytesPerRow, space: color,
                                    bitmapInfo: image.bitmapInfo, provider: provider, decode: nil,
                                    shouldInterpolate: false, intent: .defaultIntent)
        else { throw OrbError("Could not update the status rows.") }
        try save(updated, to: url)
    }

    static func main() throws {
        let entries = Wishes.english
        precondition(!entries.isEmpty, "The idle atlas needs at least one fortune.")
        // Unused strips in the final row stay transparent and have no answer index.
        let rowCount = (entries.count + columns - 1) / columns
        let width = columns * frames * cellWidth, height = rowCount * cellHeight
        let renderer = try LensRenderer(shaderURL: URL(fileURLWithPath: "../mac/Lens.metal"))
        let size = side * scale
        let spec = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: size, height: size, mipmapped: false
        )
        spec.storageMode = .shared
        spec.usage = .renderTarget
        guard let texture = renderer.device.makeTexture(descriptor: spec),
              let atlas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                    bytesPerRow: width * 4, space: color, bitmapInfo: format)
        else { throw OrbError("Could not allocate sprite buffers.") }
        atlas.clear(CGRect(x: 0, y: 0, width: width, height: height))
        atlas.interpolationQuality = .high
        atlas.setBlendMode(.copy)

        func capture(_ pose: Pose) throws -> CGImage {
            let command = try renderer.draw(pose, into: texture)
            command.commit()
            command.waitUntilCompleted()
            guard command.status == .completed else { throw OrbError("Metal capture failed.") }
            var pixels = Data(count: size * size * 4)
            pixels.withUnsafeMutableBytes {
                texture.getBytes($0.baseAddress!, bytesPerRow: size * 4,
                                 from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0)
            }
            guard let source = CGDataProvider(data: pixels as CFData),
                  let image = CGImage(width: size, height: size, bitsPerComponent: 8,
                                      bitsPerPixel: 32, bytesPerRow: size * 4, space: color,
                                      bitmapInfo: CGBitmapInfo(rawValue: format), provider: source,
                                      decode: nil, shouldInterpolate: true, intent: .defaultIntent)
            else { throw OrbError("Could not read rendered frame.") }
            return image
        }

        for (index, wish) in entries.enumerated() {
            for frame in 0..<(frames - 1) {
                try autoreleasepool {
                    let image = try capture(pose(wish, frame))
                    let x = ((index % columns) * frames + frame) * cellWidth + (cellWidth - side) / 2
                    let top = (index / columns) * cellHeight + 88
                    let rect = CGRect(x: x, y: height - top - side, width: side, height: side)
                    atlas.draw(image, in: rect)
                    // Both ends of the loop share one capture, including the translucent edge.
                    if frame == 0 {
                        atlas.draw(image, in: rect.offsetBy(dx: CGFloat((frames-1)*cellWidth), dy: 0))
                    }
                }
            }
        }

        guard let idle = atlas.makeImage() else { throw OrbError("Could not create rows.png.") }
        try save(idle, to: URL(fileURLWithPath: "rows.png"))
        try updateClassic(capture)

        func text(_ face: Inscription) -> String { face.top + " " + face.bottom }
        let answers: [[String: String?]] = entries.map { ["first": text($0.opening), "second": $0.echo.map(text)] }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(answers).write(to: URL(fileURLWithPath: "answers.json"), options: .atomic)
        print("Rendered \(entries.count) fortunes and updated the running and review strips in classic.png.")
    }
}
