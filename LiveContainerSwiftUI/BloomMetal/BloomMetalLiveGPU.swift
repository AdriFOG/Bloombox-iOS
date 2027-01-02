import Foundation
import Metal
import MetalFX

/// A small, fixed-resolution test renderer. Constructed on a worker, then
/// transferred to one main-actor owner. A single queue orders tracked resources.
final class BloomMetalLiveGPU: @unchecked Sendable {
    enum Failure: Error { case unavailable, allocation, encode }
    typealias Mode = BloomMetalPacer.Mode
    typealias Interpolate = (MTLCommandBuffer, MTLTexture, MTLTexture, Bool) -> Void
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let scenePipeline: MTLComputePipelineState
    private let screenPipeline: MTLRenderPipelineState
    private let colors: [MTLTexture]
    private let motion, depth: MTLTexture
    private let midpoint: MTLTexture?
    private let interpolate: Interpolate?
    private var step = 0
    private var previousX: Float = 0
    private var previousTime: Double?
    private let mode: Mode

    // Native-only mode uses exactly the same pattern. Scene-space motion
    // excludes the stationary foreground bar and background. No jitter.
    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    kernel void liveChart(texture2d<float, access::write> color [[texture(0)]],
                          texture2d<float, access::write> depth [[texture(1)]],
                          texture2d<float, access::write> motion [[texture(2)]],
                          constant float2 &centers [[buffer(0)]], uint2 p [[thread_position_in_grid]]) {
        float2 xy = float2(p) + 0.5f - float2(160.0f, 96.0f);
        float2 disc = xy - float2(centers.x, 0.0f);
        float r = length(disc);
        bool post = abs(xy.x - 23.0f) < 2.0f && abs(xy.y) < 75.0f;
        bool ball = r < 48.0f && !post;
        float z = post ? 2.0f : (ball ? 3.0f : 8.0f);
        float3 grid = ((p.x/12u + p.y/12u) % 2u) ? float3(0.15f,0.20f,0.31f) : float3(0.08f,0.10f,0.20f);
        float3 tint = float3(0.09f, 0.67f - disc.y/320.0f, 0.75f + disc.x/320.0f);
        if (abs(disc.x + 0.45f * disc.y) < 2.5f || r > 45.0f) tint = float3(0.9f,1.0f,1.0f);
        float3 rgb = post ? float3(1.0f,0.8f,0.35f) : (ball ? tint : grid);
        color.write(float4(rgb, 1.0f), p);
        depth.write(float4(20.0f/19.9f * (1.0f - 0.1f/z)), p);
        motion.write(float4(ball ? centers.y - centers.x : 0.0f, 0.0f, 0.0f, 0.0f), p);
    }
    vertex float4 liveTriangle(uint id [[vertex_id]]) {
        float2 v = float2((id << 1u) & 2u, id & 2u);
        return float4(v * 2.0f - 1.0f, 0.0f, 1.0f);
    }
    fragment float4 livePresent(float4 p [[position]], texture2d<float, access::read> src [[texture(0)]]) {
        return float4(src.read(uint2(p.xy)).rgb, 1.0f);
    }
    """

    init(mode: Mode) throws {
        guard let gpu = MTLCreateSystemDefaultDevice(),
              let commands = gpu.makeCommandQueue() else { throw Failure.unavailable }
        if #available(iOS 16, macOS 13, *) {
            let limit = gpu.recommendedMaxWorkingSetSize
            if limit > 0 && UInt64(gpu.currentAllocatedSize) >= limit - limit / 4 { throw Failure.allocation }
        }
        self.device = gpu
        self.queue = commands
        self.mode = mode
        let library = try gpu.makeLibrary(source: Self.source, options: nil)
        guard let kernel = library.makeFunction(name: "liveChart") else { throw Failure.encode }
        scenePipeline = try gpu.makeComputePipelineState(function: kernel)
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "liveTriangle")
        desc.fragmentFunction = library.makeFunction(name: "livePresent")
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        screenPipeline = try gpu.makeRenderPipelineState(descriptor: desc)

        func make(_ format: MTLPixelFormat, _ usage: MTLTextureUsage) throws -> MTLTexture {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format,
                width: 320, height: 192, mipmapped: false)
            descriptor.usage = usage
            descriptor.storageMode = .private
            guard let result = gpu.makeTexture(descriptor: descriptor) else { throw Failure.allocation }
            return result
        }
        if mode.paired {
            #if compiler(>=6.2)
            guard #available(iOS 26.0, macOS 26.0, macCatalyst 26.0, *),
                  MTLFXFrameInterpolatorDescriptor.supportsDevice(gpu) else { throw Failure.unavailable }
            let config = MTLFXFrameInterpolatorDescriptor()
            config.inputWidth = 320
            config.inputHeight = 192
            config.outputWidth = 320
            config.outputHeight = 192
            config.colorTextureFormat = .rgba8Unorm
            config.outputTextureFormat = .rgba8Unorm
            config.depthTextureFormat = .r32Float
            config.motionTextureFormat = .rg16Float
            guard let fx = config.makeFrameInterpolator(device: gpu) else { throw Failure.unavailable }
            let usage = fx.colorTextureUsage.union([.shaderRead, .shaderWrite])
            colors = try [make(.rgba8Unorm, usage), make(.rgba8Unorm, usage)]
            let z = try make(.r32Float, fx.depthTextureUsage.union(.shaderWrite))
            let mv = try make(.rg16Float, fx.motionTextureUsage.union(.shaderWrite))
            let target = try make(.rgba8Unorm, fx.outputTextureUsage.union(.shaderRead))
            depth = z
            motion = mv
            midpoint = target
            fx.nearPlane = 0.1
            fx.farPlane = 20
            fx.fieldOfView = 60
            fx.aspectRatio = 320.0 / 192.0
            fx.deltaTime = 1 / Float(mode.frequency)
            fx.isDepthReversed = false
            fx.motionVectorScaleX = 1
            fx.motionVectorScaleY = 1
            fx.jitterOffsetX = 0
            fx.jitterOffsetY = 0
            interpolate = { cmd, a, b, reset in
                fx.shouldResetHistory = reset
                fx.prevColorTexture = a
                fx.colorTexture = b
                fx.depthTexture = z
                fx.motionTexture = mv
                fx.outputTexture = target
                fx.encode(commandBuffer: cmd)
            }
            #else
            throw Failure.unavailable
            #endif
        } else {
            colors = [try make(.rgba8Unorm, [.shaderRead, .shaderWrite])]
            depth = try make(.r32Float, .shaderWrite)
            motion = try make(.rg16Float, .shaderWrite)
            interpolate = nil
            midpoint = nil
        }
    }

    struct Work {
        let command: MTLCommandBuffer
        let kind: BloomMetalFPS.Kind?
        let simulationTime: Double?
        let rendered, generated: Bool
    }

    /// A paired step renders B, prepares A→B and shows A. The next slot can
    /// present the midpoint, or skip it and show B on the next native step.
    func encode(_ action: BloomMetalPacer.Action, at time: Double,
                destination: MTLTexture?) throws -> Work {
        guard let cmd = queue.makeCommandBuffer() else { throw Failure.encode }
        let kind: BloomMetalFPS.Kind
        let source: MTLTexture
        let simulated: Double?
        switch action {
        case .idle: throw Failure.encode
        case .repeatFrame:
            guard mode == .repeat30, step > 0 else { throw Failure.encode }
            source = colors[0]
            kind = .repeated
            simulated = nil
        case .midpoint:
            guard let midpoint else { throw Failure.encode }
            source = midpoint
            kind = .generated
            simulated = nil
        case .prime, .native:
            guard let encoder = cmd.makeComputeCommandEncoder() else { throw Failure.encode }
            let b = colors[step % colors.count]
            let a = step == 0 ? b : colors[(step - 1) % colors.count]
            let x = 91 * sin(Float(step) * 2 * Float.pi / (3 * Float(mode.frequency)))
            var centers = SIMD2<Float>(x, step == 0 ? x : previousX)
            encoder.setComputePipelineState(scenePipeline)
            encoder.setTexture(b, index: 0)
            encoder.setTexture(depth, index: 1)
            encoder.setTexture(motion, index: 2)
            encoder.setBytes(&centers, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
            encoder.dispatchThreadgroups(MTLSize(width: 40, height: 24, depth: 1),
                                         threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
            encoder.endEncoding()
            interpolate?(cmd, a, b, step == 0)
            simulated = mode.paired ? previousTime : time
            previousTime = time
            previousX = x
            step += 1
            if action == .prime {
                return Work(command: cmd, kind: nil, simulationTime: nil, rendered: true, generated: false)
            }
            source = mode.paired ? a : b
            kind = .native
        }
        guard let destination, destination.width == 320, destination.height == 192 else {
            throw Failure.encode
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = destination
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = cmd.makeRenderCommandEncoder(descriptor: pass) else { throw Failure.encode }
        encoder.setRenderPipelineState(screenPipeline)
        encoder.setFragmentTexture(source, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        return Work(command: cmd, kind: kind, simulationTime: simulated, rendered: kind == .native,
                    generated: kind == .native && mode.paired)
    }
}
