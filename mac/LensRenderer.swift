import Foundation
import CoreText
import CoreGraphics
import MetalKit

struct OrbError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct Inscription: Hashable {
    let top: String
    let bottom: String
    init(_ first: String, _ second: String) {
        top = first
        bottom = second
    }
    static let ready = Inscription("LET’S", "SEE")

    // Match the triangle's taper horizontally. Accented capitals may also
    // need extra vertical clearance for their diacritics and descenders.
    static let width = 512, height = 320
    func makeMask() throws -> [UInt8] {
        let w = Self.width, h = Self.height
        var pixels = [UInt8](repeating: 0, count: w*h)
        try pixels.withUnsafeMutableBytes { storage in
            guard let context = CGContext(data: storage.baseAddress, width: w, height: h,
                        bitsPerComponent: 8, bytesPerRow: w,
                        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
                else { throw OrbError(String(localized: "Could not create a caption texture.")) }
            let font = CTFontCreateWithName("HelveticaNeue-CondensedBold" as CFString, 192, nil)
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTKernAttributeName as String): 2.5,
                NSAttributedString.Key(kCTStrokeWidthAttributeName as String): -1.5,
                NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
            ]
            context.setFillColor(gray: 1, alpha: 1)
            context.setStrokeColor(gray: 1, alpha: 1)
            context.setShouldSmoothFonts(false)
            context.setShouldAntialias(true)
            func line(_ word: String, y: CGFloat, width: CGFloat) {
                let string = NSAttributedString(string: word, attributes: attributes)
                let line = CTLineCreateWithAttributedString(string)
                let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
                let capScale = min(132 / CTFontGetCapHeight(font), 140 / max(bounds.height, 1))
                let xScale = min(capScale * 1.05, width / max(bounds.width, 1))
                context.saveGState()
                context.translateBy(x: CGFloat(w)/2, y: CGFloat(h) - y - 66)
                context.scaleBy(x: xScale, y: capScale)
                context.textMatrix = .identity
                context.textPosition = CGPoint(x: -bounds.midX, y: -bounds.midY)
                CTLineDraw(line, context)
                context.restoreGState()
            }
            line(top, y: 10, width: 482)
            line(bottom, y: 162, width: 336)
        }
        return pixels
    }
}

struct Pose {
    var words: Inscription = .ready
    var motion: SIMD4<Float> = .init(0, 0, 0, 1) // time, yaw, pitch, clarity
    var slosh: Float = 0
    var immersion: Float = 0
    var accents: SIMD4<Float> = .zero   // search, paint, view, team
    var extra: SIMD4<Float> = .zero     // pack, snooze, command, cook
    var wave: SIMD2<Float> = .zero      // completion pulse power and progress
    var omen: Float = 0
    var shake: SIMD3<Float> = .zero     // screen velocity (right, up), charge
}

private struct Uniforms {
    let motion: SIMD4<Float>
    let surface: SIMD4<Float>
    let accents: SIMD4<Float>
    let extra: SIMD4<Float>
    let effects: SIMD4<Float>
    let wave: SIMD2<Float>
}

final class LensRenderer {
    let device: MTLDevice
    let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let shellPipeline: MTLRenderPipelineState
    private var shell: MTLTexture?
    private var masks = [Inscription: MTLTexture]()
    private var maskOrder = [Inscription]()

    init(shaderURL: URL) throws {
        guard let gpu = MTLCreateSystemDefaultDevice(), let queue = gpu.makeCommandQueue()
        else { throw OrbError(String(localized: "Eightball requires a Mac with Metal support.")) }
        self.device = gpu
        self.queue = queue
        let source = try String(contentsOf: shaderURL, encoding: .utf8)
        let library = try gpu.makeLibrary(source: source, options: nil)
        let spec = MTLRenderPipelineDescriptor()
        spec.vertexFunction = library.makeFunction(name: "vertexMain")
        spec.fragmentFunction = library.makeFunction(name: "fragmentMain")
        spec.colorAttachments[0].pixelFormat = .bgra8Unorm
        self.pipeline = try gpu.makeRenderPipelineState(descriptor: spec)
        spec.fragmentFunction = library.makeFunction(name: "shellMain")
        self.shellPipeline = try gpu.makeRenderPipelineState(descriptor: spec)
    }

    private func shell(for texture: MTLTexture, in command: MTLCommandBuffer) throws -> MTLTexture {
        let w = texture.width, h = texture.height
        if let shell, shell.width == w, shell.height == h { return shell }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                                                           width: w, height: h, mipmapped: false)
        desc.usage = [.shaderRead, .renderTarget]
        desc.storageMode = .private
        guard let result = device.makeTexture(descriptor: desc) else {
            throw OrbError(String(localized: "Could not render a frame."))
        }
        let encoder = try renderEncoder(command, into: result)
        var size = SIMD2<Float>(Float(w), Float(h))
        encoder.setRenderPipelineState(shellPipeline)
        encoder.setFragmentBytes(&size, length: MemoryLayout.size(ofValue: size), index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        shell = result
        return result
    }

    private func mask(for words: Inscription) throws -> MTLTexture {
        if let t = masks[words] { return t }
        let width = Inscription.width, height = Inscription.height
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm,
                               width: width, height: height, mipmapped: true)
        desc.usage = .shaderRead
        desc.storageMode = .shared
        guard let t = device.makeTexture(descriptor: desc),
              let command = queue.makeCommandBuffer(),
              let blit = command.makeBlitCommandEncoder()
        else { throw OrbError(String(localized: "Could not prepare the caption.")) }
        let data = try words.makeMask()
        data.withUnsafeBytes { bytes in
            t.replace(region: MTLRegionMake2D(0,0,width,height), mipmapLevel: 0,
                      withBytes: bytes.baseAddress!, bytesPerRow: width)
        }
        blit.generateMipmaps(for: t)
        blit.endEncoding()
        command.commit()
        // Up to two faces per answer. Retain only the last 32
        // newly rendered masks (~7 MiB including mipmaps). Commands already
        // on the queue retain their textures until the GPU is finished.
        if maskOrder.count == 32 {
            masks.removeValue(forKey: maskOrder.removeFirst())
        }
        masks[words] = t
        maskOrder.append(words)
        return t
    }

    private func renderEncoder(_ command: MTLCommandBuffer, into texture: MTLTexture) throws -> MTLRenderCommandEncoder {
        let pass = MTLRenderPassDescriptor()
        let target = pass.colorAttachments[0]!
        target.texture = texture
        target.loadAction = .dontCare
        target.storeAction = .store
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass)
        else { throw OrbError(String(localized: "Could not render a frame.")) }
        return encoder
    }

    func draw(_ pose: Pose, into texture: MTLTexture) throws -> MTLCommandBuffer {
        let text = try mask(for: pose.words)
        guard let command = queue.makeCommandBuffer()
        else { throw OrbError(String(localized: "Could not render a frame.")) }
        let body = try shell(for: texture, in: command)
        let encoder = try renderEncoder(command, into: texture)
        encoder.setFragmentTexture(body, index: 1)
        var uniforms = Uniforms(motion: pose.motion,
                    surface: .init(Float(texture.width), Float(texture.height), pose.slosh, pose.immersion),
                    accents: pose.accents, extra: pose.extra,
                    effects: .init(pose.omen, pose.shake.x, pose.shake.y, pose.shake.z),
                    wave: pose.wave)
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(text, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        return command
    }
}
