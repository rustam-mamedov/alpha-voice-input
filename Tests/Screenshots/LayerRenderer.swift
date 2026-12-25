import AppKit
import Metal
import QuartzCore

/// Copies a SwiftUI hosting view from its live layer tree, including blurs and running animations.
///
/// `cacheDisplay(in:to:)` ignores layer filters and `ImageRenderer` shows only the first frame of an
/// animation. Core Animation can draw the same tree into a texture without any access to the screen.
@MainActor
final class LayerRenderer {
    private static let scale: CGFloat = 2

    private let size: CGSize
    private let texture: any MTLTexture
    private let queue: any MTLCommandQueue
    private let renderer: CARenderer

    init?(view: NSView) {
        size = CGSize(width: view.bounds.width * Self.scale, height: view.bounds.height * Self.scale)
        view.wantsLayer = true
        guard let layer = view.layer, let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue()
        else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: Int(size.width), height: Int(size.height), mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        self.texture = texture
        self.queue = queue

        // Fill the larger texture, and turn the picture over: Core Animation puts the origin at the bottom.
        var transform = CATransform3DMakeTranslation(0, view.bounds.height, 0)
        transform = CATransform3DScale(transform, Self.scale, -Self.scale, 1)
        layer.sublayerTransform = transform

        renderer = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue: queue])
        renderer.layer = layer
        renderer.bounds = CGRect(origin: .zero, size: size)
    }

    func image() -> CGImage? {
        clear()
        renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
        renderer.addUpdate(renderer.bounds)
        renderer.render()
        renderer.endFrame()
        guard let end = queue.makeCommandBuffer() else { return nil }
        end.commit()
        end.waitUntilCompleted()

        guard
            let context = CGContext(
                data: nil, width: texture.width, height: texture.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ), let data = context.data
        else { return nil }
        texture.getBytes(
            data, bytesPerRow: context.bytesPerRow,
            from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0
        )
        return context.makeImage()
    }

    private func clear() {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let buffer = queue.makeCommandBuffer(),
            let encoder = buffer.makeRenderCommandEncoder(descriptor: pass)
        else { return }
        encoder.endEncoding()
        buffer.commit()
    }
}
