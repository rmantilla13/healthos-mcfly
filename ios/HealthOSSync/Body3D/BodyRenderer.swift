import MetalKit
import SwiftUI

/// What one frame needs, laid out as Draw in BodyShaders.metal.
struct BodyDraw {
    var turn = matrix_identity_float4x4
    var mid = SIMD4<Float>(), look = SIMD4<Float>(), light = SIMD4<Float>(), shade = SIMD4<Float>(), rim = SIMD4<Float>()
    var edges = SIMD4<Float>(0, 0, 0.09, 1)
    var glow = (SIMD4<Float>(0, -9, 0, 0.01), SIMD4<Float>(0, -9, 0, 0.01), SIMD4<Float>(0, -9, 0, 0.01), SIMD4<Float>(0, -9, 0, 0.01))
    var glowColor = (SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>(), SIMD4<Float>())
}

struct BodyGlow {
    let at: SIMD3<Float>
    let color: SIMD3<Float>
    let size: Float
    let strength: Double
}

/// The parts every body shares, made once.
@MainActor private enum BodyGPU {
    static let device = MTLCreateSystemDefaultDevice()
    static let queue = device?.makeCommandQueue()
    static let pipeline: MTLRenderPipelineState? = {
        guard let device, let library = device.makeDefaultLibrary() else { return nil }
        let points = MTLVertexDescriptor()
        for (i, (format, stride)) in [(MTLVertexFormat.short3Normalized, 8), (.char3Normalized, 4), (.uchar4Normalized, 4)].enumerated() {
            points.attributes[i].format = format
            points.attributes[i].bufferIndex = i
            points.layouts[i].stride = stride
        }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "bodyVertex")
        d.fragmentFunction = library.makeFunction(name: "bodyFragment")
        d.vertexDescriptor = points
        d.rasterSampleCount = 4
        d.depthAttachmentPixelFormat = .depth32Float
        let color = d.colorAttachments[0]!
        color.pixelFormat = .bgra8Unorm
        color.isBlendingEnabled = true
        (color.sourceRGBBlendFactor, color.sourceAlphaBlendFactor) = (.one, .one)
        (color.destinationRGBBlendFactor, color.destinationAlphaBlendFactor) = (.oneMinusSourceAlpha, .oneMinusSourceAlpha)
        return try? device.makeRenderPipelineState(descriptor: d)
    }()
    static let depth: MTLDepthStencilState? = {
        let d = MTLDepthStencilDescriptor()
        d.depthCompareFunction = .less
        d.isDepthWriteEnabled = true
        return device?.makeDepthStencilState(descriptor: d)
    }()
}

/// Draws one mesh into one view, with whatever `frame` says to draw; nil leaves the last picture up.
@MainActor final class BodyRenderer: NSObject, MTKViewDelegate {
    private let buffers: [MTLBuffer]
    private let corners: MTLBuffer
    private let mesh: BodyMesh
    var frame: (_ size: CGSize) -> BodyDraw? = { _ in nil }

    /// Nil where Metal isn't there; the readings beside the body say the same without it.
    init?(_ mesh: BodyMesh) {
        guard let device = BodyGPU.device, BodyGPU.pipeline != nil else { return nil }
        let made = [mesh.places, mesh.normals, mesh.skin, mesh.corners].compactMap { data in
            data.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }
        }
        guard made.count == 4 else { return nil }
        self.mesh = mesh
        buffers = Array(made.prefix(3))
        corners = made[3]
    }

    func attach(to view: MTKView) {
        view.device = BodyGPU.device
        view.colorPixelFormat = .bgra8Unorm
        view.depthStencilPixelFormat = .depth32Float
        view.sampleCount = 4
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.preferredFramesPerSecond = 60
        view.delegate = self
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard view.bounds.width > 0, view.bounds.height > 0, var draw = frame(view.bounds.size), let pipeline = BodyGPU.pipeline,
              let pass = view.currentRenderPassDescriptor, let commands = BodyGPU.queue?.makeCommandBuffer(),
              let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        draw.mid = SIMD4(mesh.mid, mesh.half)
        draw.shade.w = Float(view.bounds.height / view.bounds.width)
        draw.rim.w = BodyCamera.lens
        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(BodyGPU.depth)
        // glTF's triangles turn the other way from Metal's default.
        encoder.setFrontFacing(.counterClockwise)
        for (i, buffer) in buffers.enumerated() { encoder.setVertexBuffer(buffer, offset: 0, index: i) }
        encoder.setVertexBytes(&draw, length: MemoryLayout<BodyDraw>.stride, index: 3)
        encoder.setFragmentBytes(&draw, length: MemoryLayout<BodyDraw>.stride, index: 3)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: mesh.cornerCount, indexType: .uint16, indexBuffer: corners, indexBufferOffset: 0)
        encoder.endEncoding()
        if let drawable = view.currentDrawable { commands.present(drawable) }
        commands.commit()
    }
}
