import Compression
import Foundation
import Metal

/// Each sample has its own world bounds because Mantaflow uses an adaptive domain.
final class BakedFire {
    struct Frame: Decodable {
        let offset, length: Int
        let dims: SIMD3<Int32>
        let origin, size: SIMD3<Float>
    }
    private struct Manifest: Decodable {
        let fps: Double
        let frames: [Frame]
    }
    private let manifest: Manifest
    private let bytes: Data
    private var lastIndex = -1
    private var texture: MTLTexture?

    init() throws {
        guard let index = Bundle.main.url(forResource: "BakedFire", withExtension: "json"),
              let volume = Bundle.main.url(forResource: "BakedFire", withExtension: "bin") else {
            throw CocoaError(.fileNoSuchFile)
        }
        manifest = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: index))
        bytes = try Data(contentsOf: volume, options: .mappedIfSafe)
        guard manifest.fps > 0, !manifest.frames.isEmpty, manifest.frames.allSatisfy({ f in
            f.offset >= 0 && f.length > 0 && f.offset <= bytes.count - f.length &&
                (1...256).contains(f.dims.x) && (1...256).contains(f.dims.y) && (1...256).contains(f.dims.z)
        }) else { throw CocoaError(.fileReadCorruptFile) }
    }

    func sample(at seconds: Double, device: MTLDevice) -> (Frame, MTLTexture)? {
        // The final baked frames already transition into the mature fire.
        // Subsequent cycles stay within that burning section.
        let bakedFrame = Int(max(0, seconds) * manifest.fps)
        let index = bakedFrame < manifest.frames.count ? bakedFrame :
            160 + (bakedFrame - manifest.frames.count) % (manifest.frames.count - 160)
        let frame = manifest.frames[index]
        if lastIndex == index, let texture { return (frame, texture) }
        let w = Int(frame.dims.x), h = Int(frame.dims.y), d = Int(frame.dims.z)
        func decode(_ frame: Frame) -> [UInt8]? {
            var pixels = [UInt8](repeating: 0, count: w*h*d*4)
            let decoded = bytes.withUnsafeBytes { raw in
                compression_decode_buffer(&pixels, pixels.count,
                                          raw.bindMemory(to: UInt8.self).baseAddress! + frame.offset,
                                          frame.length, nil, COMPRESSION_ZLIB)
            }
            return decoded == pixels.count ? pixels : nil
        }
        guard let pixels = decode(frame) else { return nil }
        let desc = MTLTextureDescriptor()
        desc.textureType = .type3D
        desc.pixelFormat = .rgba8Unorm
        desc.width = w
        desc.height = h
        desc.depth = d
        desc.storageMode = .shared
        desc.usage = .shaderRead
        // A fresh texture leaves earlier command buffers' frames intact.
        guard let next = device.makeTexture(descriptor: desc) else { return nil }
        next.replace(region: MTLRegionMake3D(0,0,0,w,h,d), mipmapLevel: 0, slice: 0,
                     withBytes: pixels, bytesPerRow: w*4, bytesPerImage: w*h*4)
        texture = next
        lastIndex = index
        return (frame, next)
    }
}
