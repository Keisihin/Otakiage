import Foundation
import Metal
import MetalKit
import simd
import CoreGraphics

/// MetalでBlenderで再ベイクした炎を読み込み、レイマーチングで描画する。
/// 薪のメッシュとテクスチャは fire.blend から書き出したもの。
final class FireRenderer: NSObject, MTKViewDelegate {

    // MARK: 設定

    private let playback: BakedFire
    let device: MTLDevice

    private let queue: MTLCommandQueue
    private let textureLoader: MTKTextureLoader

    private var logsPSO: MTLRenderPipelineState!
    private var volumePSO: MTLRenderPipelineState!
    private var compositePSO: MTLRenderPipelineState!
    private var depthWrite: MTLDepthStencilState!
    private var noise: MTLTexture!

    private var sceneColor: MTLTexture?
    private var sceneDepth: MTLTexture?
    private var volumeTex: MTLTexture?

    private var logVertices: MTLBuffer?
    private var logIndices: MTLBuffer?
    private var logIndexCount = 0
    private var logAlbedo: MTLTexture?
    private var frameIndex: UInt32 = 0
    private static let playbackStart = CACurrentMediaTime()
    var burn: FireEnvelope?
    init?(device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let device, let queue = device.makeCommandQueue() else { return nil }
        guard let playback = try? BakedFire() else { return nil }
        self.playback = playback
        self.device = device
        self.queue = queue
        self.textureLoader = MTKTextureLoader(device: device)
        super.init()
        do {
            try buildPipelines()
            try buildNoise()
            loadLogs()
            guard logVertices != nil, logIndices != nil, logAlbedo != nil else { return nil }
        } catch {
            return nil
        }
    }

    private func buildPipelines() throws {
        guard let library = device.makeDefaultLibrary() else {
            throw NSError(domain: "Fire", code: 1, userInfo: [NSLocalizedDescriptionKey: "Metalライブラリが見つかりません"])
        }
        func render(_ v: String, _ f: String, color: MTLPixelFormat, depth: MTLPixelFormat = .invalid) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: v)
            d.fragmentFunction = library.makeFunction(name: f)
            d.colorAttachments[0].pixelFormat = color
            d.depthAttachmentPixelFormat = depth
            return try device.makeRenderPipelineState(descriptor: d)
        }
        logsPSO = try render("logsVertex", "logsFragment", color: .rgba16Float, depth: .depth32Float)
        volumePSO = try render("fullscreenVertex", "volumeFragment", color: .rgba16Float)
        compositePSO = try render("fullscreenVertex", "compositeFragment", color: .bgra8Unorm_srgb)

        let ds = MTLDepthStencilDescriptor()
        ds.depthCompareFunction = .less
        ds.isDepthWriteEnabled = true
        depthWrite = device.makeDepthStencilState(descriptor: ds)
    }

    private func buildNoise() throws {
        let desc = MTLTextureDescriptor()
        desc.textureType = .type3D
        desc.pixelFormat = .r16Float
        desc.width = 64
        desc.height = 64
        desc.depth = 64
        desc.usage = [.shaderRead, .shaderWrite]
        desc.storageMode = .private
        guard let texture = device.makeTexture(descriptor: desc),
              let kernel = device.makeDefaultLibrary()?.makeFunction(name: "generateNoise"),
              let command = queue.makeCommandBuffer() else { throw CocoaError(.fileReadUnknown) }
        let pipeline = try device.makeComputePipelineState(function: kernel)
        guard let enc = command.makeComputeCommandEncoder() else { throw CocoaError(.fileReadUnknown) }
        enc.setComputePipelineState(pipeline)
        enc.setTexture(texture, index: 0)
        // The simulator's CaptureMTL encoder can assert on a 3D dispatchThreads call.
        // 64 is exactly divisible by this group size, so dispatching whole groups is
        // equivalent and also works on Metal implementations without non-uniform groups.
        let threadsPerGroup = MTLSize(width: 8, height: 8, depth: 4)
        let groups = MTLSize(
            width: desc.width / threadsPerGroup.width,
            height: desc.height / threadsPerGroup.height,
            depth: desc.depth / threadsPerGroup.depth
        )
        enc.dispatchThreadgroups(groups, threadsPerThreadgroup: threadsPerGroup)
        enc.endEncoding()
        command.commit()
        noise = texture
    }

    private func loadLogs() {
        if let url = Bundle.main.url(forResource: "logs", withExtension: "bin"),
           let data = try? Data(contentsOf: url), data.count > 8 {
            let counts = data.withUnsafeBytes { ($0.load(as: UInt32.self), $0.load(fromByteOffset: 4, as: UInt32.self)) }
            let vertexBytes = Int(counts.0) * 32
            let indexBytes = Int(counts.1) * 4
            if data.count >= 8 + vertexBytes + indexBytes {
                data.withUnsafeBytes { raw in
                    logVertices = device.makeBuffer(bytes: raw.baseAddress! + 8, length: vertexBytes)
                    logIndices = device.makeBuffer(bytes: raw.baseAddress! + 8 + vertexBytes, length: indexBytes)
                }
                logIndexCount = Int(counts.1)
            }
        }
        if let url = Bundle.main.url(forResource: "log_albedo", withExtension: "jpg") {
            logAlbedo = try? textureLoader.newTexture(URL: url, options: [
                .SRGB: true,
                .generateMipmaps: true,
                .textureStorageMode: MTLStorageMode.private.rawValue,
            ])
        }
    }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        makeTargets(size: size)
    }

    private func makeTargets(size: CGSize) {
        let w = max(Int(size.width), 1), h = max(Int(size.height), 1)
        let c = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: w, height: h, mipmapped: false)
        c.usage = [.renderTarget, .shaderRead]
        c.storageMode = .private
        sceneColor = device.makeTexture(descriptor: c)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        sceneDepth = device.makeTexture(descriptor: d)
        let v = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: max(w / 2, 1), height: max(h / 2, 1), mipmapped: false)
        v.usage = [.renderTarget, .shaderRead]
        v.storageMode = .private
        volumeTex = device.makeTexture(descriptor: v)
    }

    func draw(in view: MTKView) {
        let size = view.drawableSize
        if sceneColor == nil || sceneColor!.width != Int(size.width) || sceneColor!.height != Int(size.height) {
            makeTargets(size: size)
        }
        guard let sceneColor, let sceneDepth, let volumeTex,
              let drawable = view.currentDrawable,
              let cmd = queue.makeCommandBuffer() else { return }
        let elapsed = max(0, CACurrentMediaTime() - Self.playbackStart)
        let now = Float(elapsed)
        frameIndex &+= 1
        let flare = Float(burn?.intensity(at: Date()) ?? 0)
        guard let (frame, volume) = playback.sample(at: elapsed, device: device) else { return }

        // カメラ
        let aspect = Float(size.width / max(size.height, 1))
        let hearthFraction = Float(FireFraming.hearthHeight / FireFraming.height)
        let fov: Float = aspect / hearthFraction < 1 ? 1.0 : 0.7
        // Scale every adaptive frame around the same baked emitter (world origin).
        // Place that emitter in the middle of the wood pile, slightly behind the front logs.
        let flameScale = SIMD3<Float>(0.78, 0.50, 0.78)
            * SIMD3<Float>(1 + 0.14 * flare, 1 + 0.40 * flare, 1 + 0.14 * flare)
        let hearth = SIMD3<Float>(0.22, 0.12, -0.16)
        let target = SIMD3<Float>(hearth.x, 0.72, hearth.z)
        let eye = target + SIMD3<Float>(0, 1.84, 5.18)
        // Extend only the top of the frustum; retain the hearth's size and bottom margin.
        var proj = Mat.perspective(fovY: fov, aspect: aspect, near: 0.05, far: 60)
        proj.columns.0.x *= hearthFraction
        proj.columns.1.y *= hearthFraction
        proj.columns.2.y += 1 - hearthFraction
        let viewM = Mat.lookAt(eye: eye, center: target, up: [0, 1, 0])
        let viewProj = proj * viewM
        let flicker = 0.12 * sin(now * 11.3) * sin(now * 7.1 + 1.3) + 0.07 * sin(now * 23.7)
        var u = FrameUniforms(
            viewProj: viewProj,
            invViewProj: viewProj.inverse,
            camPos: SIMD4(eye, 1),
            light: SIMD4(0, 0.55 + flare * 0.3, 0, 1.25 + flicker + flare * 2.6),
            domainMin: SIMD4(hearth + frame.origin * flameScale, 0),
            domainSize: SIMD4(frame.size * flameScale, 0),
            misc: SIMD4(now, 1.0, 0.035, Float(frameIndex)),
            viewport: SIMD4(Float(size.width), Float(size.height), proj.columns.1.y * 0.5, 0)
        )

        let scenePass = MTLRenderPassDescriptor()
        scenePass.colorAttachments[0].texture = sceneColor
        scenePass.colorAttachments[0].loadAction = .clear
        scenePass.colorAttachments[0].storeAction = .store
        scenePass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        scenePass.depthAttachment.texture = sceneDepth
        scenePass.depthAttachment.loadAction = .clear
        scenePass.depthAttachment.storeAction = .store
        scenePass.depthAttachment.clearDepth = 1
        if let enc = cmd.makeRenderCommandEncoder(descriptor: scenePass) {
            enc.setDepthStencilState(depthWrite)
            enc.setFragmentBytes(&u, length: MemoryLayout<FrameUniforms>.stride, index: 0)
            enc.setVertexBytes(&u, length: MemoryLayout<FrameUniforms>.stride, index: 1)
            enc.setFragmentTexture(noise, index: 1)
            if let logVertices, let logIndices, logIndexCount > 0 {
                enc.setRenderPipelineState(logsPSO)
                enc.setCullMode(.back)
                enc.setFrontFacing(.counterClockwise)
                enc.setVertexBuffer(logVertices, offset: 0, index: 0)
                enc.setFragmentTexture(logAlbedo, index: 0)
                enc.drawIndexedPrimitives(type: .triangle, indexCount: logIndexCount, indexType: .uint32,
                                          indexBuffer: logIndices, indexBufferOffset: 0)
                enc.setCullMode(.none)
            }
            enc.endEncoding()
        }

        // 2. 炎の体積（半解像度でレイマーチ）
        let volPass = MTLRenderPassDescriptor()
        volPass.colorAttachments[0].texture = volumeTex
        volPass.colorAttachments[0].loadAction = .dontCare
        volPass.colorAttachments[0].storeAction = .store
        if let enc = cmd.makeRenderCommandEncoder(descriptor: volPass) {
            enc.setRenderPipelineState(volumePSO)
            enc.setFragmentBytes(&u, length: MemoryLayout<FrameUniforms>.stride, index: 0)
            enc.setFragmentTexture(volume, index: 0)
            enc.setFragmentTexture(noise, index: 1)
            enc.setFragmentTexture(sceneDepth, index: 2)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }

        // 3. 合成とトーンマップ
        let outPass = MTLRenderPassDescriptor()
        outPass.colorAttachments[0].texture = drawable.texture
        outPass.colorAttachments[0].loadAction = .dontCare
        outPass.colorAttachments[0].storeAction = .store
        if let enc = cmd.makeRenderCommandEncoder(descriptor: outPass) {
            enc.setRenderPipelineState(compositePSO)
            enc.setFragmentBytes(&u, length: MemoryLayout<FrameUniforms>.stride, index: 0)
            enc.setFragmentTexture(sceneColor, index: 0)
            enc.setFragmentTexture(volumeTex, index: 1)
            enc.setFragmentTexture(sceneDepth, index: 2)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }

        cmd.present(drawable)
        cmd.commit()
    }

}
