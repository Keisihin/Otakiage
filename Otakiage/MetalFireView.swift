import SwiftUI
import MetalKit

struct MetalFireView: UIViewRepresentable {
    let burn: FireEnvelope?
    let paused: Bool

    func makeCoordinator() -> FireRenderer? { FireRenderer() }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: context.coordinator?.device)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.colorPixelFormat = .bgra8Unorm_srgb
        view.preferredFramesPerSecond = 30
        view.isUserInteractionEnabled = false
        view.delegate = context.coordinator
        if context.coordinator == nil {
            let image = UIImageView(image: UIImage(named: "FireSmall"))
            image.contentMode = .scaleAspectFit
            image.frame = view.bounds
            image.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(image)
        }
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator?.burn = burn
        view.isPaused = paused || context.coordinator == nil
    }

    static func dismantleUIView(_ view: MTKView, coordinator: FireRenderer?) {
        view.isPaused = true
        view.delegate = nil
    }
}
