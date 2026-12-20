import SwiftUI
import MetalKit
import QuartzCore
import OSLog

/// Plays the baked fire.blend1 animation on a transparent Metal surface.
struct MetalFireView: UIViewRepresentable {
    let burnStarted: Date?
    let duration: TimeInterval
    let paused: Bool

    func makeCoordinator() -> FireRenderer { FireRenderer() }
    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.isOpaque = false
        view.backgroundColor = .clear
        view.clearColor = MTLClearColorMake(0, 0, 0, 0)
        view.colorPixelFormat = .bgra8Unorm
        view.preferredFramesPerSecond = 30
        view.isUserInteractionEnabled = false
        context.coordinator.configure(view)
        view.delegate = context.coordinator
        context.coordinator.update(view, started: burnStarted, duration: duration, paused: paused)
        return view
    }
    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.update(view, started: burnStarted, duration: duration, paused: paused)
    }
    static func dismantleUIView(_ view: MTKView, coordinator: FireRenderer) {
        view.isPaused = true
        view.delegate = nil
    }
}

final class FireRenderer: NSObject, MTKViewDelegate {
    private var queue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var atlas: MTLTexture?
    private var started: Date?
    private var duration: TimeInterval = 0
    private var animationTime: Double = 0
    private var lastTick: CFTimeInterval?
    private var paused = true
    private let logger = Logger(subsystem: "app.houda.keishin.Otakiage", category: "MetalFire")
    private struct Uniforms {
        var time: Float
        var intensity: Float
        var aspect: Float
        var padding: Float = 0
    }

    func configure(_ view: MTKView) {
        do {
            guard let device = view.device,
                  let queue = device.makeCommandQueue(),
                  let library = device.makeDefaultLibrary(),
                  let vertex = library.makeFunction(name: "fireVertex"),
                  let fragment = library.makeFunction(name: "fireFragment"),
                  let url = Bundle.main.url(forResource: "FireAtlas", withExtension: "png") else {
                throw NSError(domain: "MetalFire", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "Metal device, shader or FireAtlas is unavailable"])
            }
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = vertex
            descriptor.fragmentFunction = fragment
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = view.colorPixelFormat
            color.isBlendingEnabled = true
            color.sourceRGBBlendFactor = .one
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            color.sourceAlphaBlendFactor = .one
            color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
            atlas = try MTKTextureLoader(device: device).newTexture(URL: url, options: [
                .SRGB: false, .origin: MTKTextureLoader.Origin.topLeft,
                .generateMipmaps: false
            ])
            self.queue = queue
        } catch {
            logger.error("Fire rendering unavailable: \(error.localizedDescription, privacy: .public)")
            let image = UIImageView(image: UIImage(named: "FireSmall"))
            image.contentMode = .scaleAspectFit
            image.frame = view.bounds
            image.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(image)
        }
    }
    func update(_ view: MTKView, started: Date?, duration: TimeInterval, paused: Bool) {
        self.started = started
        self.duration = duration
        if self.paused != paused { lastTick = nil }
        self.paused = paused
        view.isPaused = paused || pipeline == nil || atlas == nil
        view.enableSetNeedsDisplay = view.isPaused
        if view.isPaused { view.setNeedsDisplay() }
    }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        if view.isPaused { view.setNeedsDisplay() }
    }
    func draw(in view: MTKView) {
        guard let pipeline, let atlas, let queue,
              view.drawableSize.width > 0, view.drawableSize.height > 0,
              let pass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let command = queue.makeCommandBuffer(),
              let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return }
        let now = CACurrentMediaTime()
        if !paused {
            if let lastTick { animationTime += min(now - lastTick, 0.1) }
            lastTick = now
        }
        let intensity = started.map {
            FireEnvelope.intensity(elapsed: max(0, Date().timeIntervalSince($0)), duration: duration)
        } ?? 0
        var uniforms = Uniforms(time: Float(animationTime.truncatingRemainder(dividingBy: 1000)),
                                intensity: Float(intensity),
                                aspect: Float(view.drawableSize.width / view.drawableSize.height))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentTexture(atlas, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        command.present(drawable)
        command.commit()
    }
}
