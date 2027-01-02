import Foundation
import Metal
import MetalFX

extension BloomMetal.Device {
    static func probe(_ gpu: MTLDevice?) -> Self {
        guard let gpu else { return Self() }
        var result = Self(metal: true)
        if #available(iOS 16.0, macCatalyst 16.0, macOS 13.0, *) {
            result.spatial = MTLFXSpatialScalerDescriptor.supportsDevice(gpu)
            result.temporal = MTLFXTemporalScalerDescriptor.supportsDevice(gpu)
        }
        #if compiler(>=6.2)
        if #available(iOS 26.0, macCatalyst 26.0, macOS 26.0, *) {
            result.interpolation = MTLFXFrameInterpolatorDescriptor.supportsDevice(gpu)
        }
        #endif
        return result
    }
}

extension BloomMetal.Budget {
    static var current: Self {
        let process = ProcessInfo.processInfo
        let heat = process.thermalState
        return Self(hot: heat == .serious || heat == .critical,
                    lowPower: process.isLowPowerModeEnabled || heat == .fair,
                    memoryPressure: false)
    }
}

/// One bounded, offline sample. Only the synthetic scene can be submitted.
/// All blocking waits, shader compilation and readback run on the lab worker.
final class BloomMetalRenderer {
    typealias Effect = BloomMetal.Effect
    typealias Scene = BloomMetalScene
    enum Failure: Error { case unavailable, allocation, command, budget }

    struct Sample: Sendable {
        let rgba, reference: Data
        let referenceWidth, referenceHeight: Int
        let width, height: Int
        let real, generated: Int
        let midpointError: Double?
    }

    private let gpu: MTLDevice
    private let queue: MTLCommandQueue
    private let effect: Effect
    private let portrait: Bool
    private let cancelled: () -> Bool

    init(_ effect: Effect, portrait: Bool, cancelled: @escaping () -> Bool) throws {
        guard effect != .off, !cancelled(), BloomMetal.Budget.current.allows(effect),
              let device = MTLCreateSystemDefaultDevice(),
              BloomMetal.Device.probe(device).supports(effect),
              let queue = device.makeCommandQueue() else { throw Failure.unavailable }
        gpu = device
        self.queue = queue
        self.effect = effect
        self.portrait = portrait
        self.cancelled = cancelled
    }

    func run() throws -> Sample {
        try check()
        let image: MTLTexture
        switch effect {
        case .nearest, .linear, .sharp:
            image = try filter(Scene(portrait: portrait, time: 1))
        case .spatial:
            guard #available(iOS 16.0, macCatalyst 16.0, macOS 13.0, *) else { throw Failure.unavailable }
            image = try spatial(Scene(portrait: portrait, time: 1))
        case .temporal:
            guard #available(iOS 16.0, macCatalyst 16.0, macOS 13.0, *) else { throw Failure.unavailable }
            image = try temporal()
        case .interpolation:
            #if compiler(>=6.2)
            guard #available(iOS 26.0, macCatalyst 26.0, macOS 26.0, *) else { throw Failure.unavailable }
            image = try interpolate()
            #else
            throw Failure.unavailable
            #endif
        case .off: throw Failure.unavailable
        }
        try check()
        let count = image.width * image.height * 4
        guard let buffer = gpu.makeBuffer(length: count, options: .storageModeShared) else {
            throw Failure.allocation
        }
        let cmd = try command()
        guard let blit = cmd.makeBlitCommandEncoder() else { throw Failure.command }
        blit.copy(from: image, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                  sourceSize: MTLSize(width: image.width, height: image.height, depth: 1),
                  to: buffer, destinationOffset: 0, destinationBytesPerRow: image.width * 4,
                  destinationBytesPerImage: count)
        blit.endEncoding()
        try complete(cmd)
        var data = Data(bytes: buffer.contents(), count: count)
        if effect == .temporal {
            let table = Self.transfer(linear: false)
            for i in data.indices where i % 4 != 3 { data[i] = table[Int(data[i])] }
        }
        // An all-black/constant output is invalid for this particular test chart.
        let first = data[0]
        guard stride(from: 0, to: count, by: 4).contains(where: { data[$0] != first }) else {
            throw Failure.command
        }
        let reference = Scene(portrait: portrait, time: effect == .interpolation ? 0.5 : 1)
        let expected = reference.color.withUnsafeBytes { Data($0) }
        let error = effect == .interpolation ? BloomMetalComparison.meanRGBError(data, expected) : nil
        return Sample(rgba: data, reference: expected,
                      referenceWidth: reference.width, referenceHeight: reference.height,
                      width: image.width, height: image.height,
                      real: effect == .temporal ? 4 : (effect == .interpolation ? 2 : 1),
                      generated: effect == .interpolation ? 1 : 0, midpointError: error)
    }

    private func check() throws {
        guard !cancelled(), BloomMetal.Budget.current.allows(effect) else { throw Failure.budget }
        // Extra headroom for opaque framework allocations. Fixed scene sizes bound our own textures.
        if #available(iOS 16.0, macCatalyst 16.0, macOS 13.0, *) {
            let limit = gpu.recommendedMaxWorkingSetSize
            if limit > 0 && UInt64(gpu.currentAllocatedSize) >= limit - limit / 4 { throw Failure.budget }
        }
    }

    private func command() throws -> MTLCommandBuffer {
        try check()
        guard let cmd = queue.makeCommandBuffer() else { throw Failure.command }
        return cmd
    }

    private func complete(_ cmd: MTLCommandBuffer) throws {
        try check()
        cmd.commit()
        cmd.waitUntilCompleted()
        guard cmd.status == .completed, cmd.error == nil else { throw Failure.command }
        try check()
    }

    private func texture(_ scene: Scene, _ format: MTLPixelFormat, _ usage: MTLTextureUsage,
                         scale: Int = 1) throws -> MTLTexture {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format,
            width: scene.width * scale, height: scene.height * scale, mipmapped: false)
        desc.storageMode = .private
        desc.usage = usage
        guard let texture = gpu.makeTexture(descriptor: desc) else { throw Failure.allocation }
        return texture
    }

    // All three planes are four bytes per pixel. Both orientations have 256-byte aligned rows.
    private func upload<T>(_ values: [T], _ scene: Scene, _ format: MTLPixelFormat,
                           _ usage: MTLTextureUsage, _ cmd: MTLCommandBuffer) throws -> MTLTexture {
        let texture = try texture(scene, format, usage)
        let count = scene.width * scene.height * 4
        let staging = values.withUnsafeBytes { bytes -> MTLBuffer? in
            guard bytes.count == count, let base = bytes.baseAddress else { return nil }
            return gpu.makeBuffer(bytes: base, length: count, options: .storageModeShared)
        }
        guard let staging, let blit = cmd.makeBlitCommandEncoder() else { throw Failure.allocation }
        blit.copy(from: staging, sourceOffset: 0, sourceBytesPerRow: scene.width * 4,
                  sourceBytesPerImage: count,
                  sourceSize: MTLSize(width: scene.width, height: scene.height, depth: 1),
                  to: texture, destinationSlice: 0, destinationLevel: 0,
                  destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        blit.endEncoding()
        return texture
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    kernel void bloomScale(texture2d<float, access::sample> src [[texture(0)]],
                           texture2d<float, access::write> dst [[texture(1)]],
                           constant uint &mode [[buffer(0)]], uint2 p [[thread_position_in_grid]]) {
        if (p.x >= dst.get_width() || p.y >= dst.get_height()) return;
        constexpr sampler nearestSample(coord::normalized, address::clamp_to_edge, filter::nearest);
        constexpr sampler smoothSample(coord::normalized, address::clamp_to_edge, filter::linear);
        float2 uv = (float2(p) + 0.5f) / float2(dst.get_width(), dst.get_height());
        float4 value = mode == 0 ? src.sample(nearestSample, uv) : src.sample(smoothSample, uv);
        if (mode == 2) {
            float2 d = 1.0f / float2(src.get_width(), src.get_height());
            float4 sum = src.sample(smoothSample, uv + float2(d.x, 0.0f))
                       + src.sample(smoothSample, uv - float2(d.x, 0.0f))
                       + src.sample(smoothSample, uv + float2(0.0f, d.y))
                       + src.sample(smoothSample, uv - float2(0.0f, d.y));
            value = saturate(value + 0.35f * (value - sum * 0.25f));
        }
        dst.write(value, p);
    }
    """

    private func filter(_ scene: Scene) throws -> MTLTexture {
        let library = try gpu.makeLibrary(source: Self.source, options: nil)
        guard let kernel = library.makeFunction(name: "bloomScale") else { throw Failure.unavailable }
        let pipeline = try gpu.makeComputePipelineState(function: kernel)
        let cmd = try command()
        let input = try upload(scene.color, scene, .rgba8Unorm, .shaderRead, cmd)
        let out = try texture(scene, .rgba8Unorm, .shaderWrite, scale: 2)
        guard let encoder = cmd.makeComputeCommandEncoder() else { throw Failure.command }
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(input, index: 0)
        encoder.setTexture(out, index: 1)
        var mode: UInt32 = effect == .nearest ? 0 : (effect == .linear ? 1 : 2)
        encoder.setBytes(&mode, length: MemoryLayout<UInt32>.size, index: 0)
        encoder.dispatchThreadgroups(MTLSize(width: out.width/8, height: out.height/8, depth: 1),
                                     threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        encoder.endEncoding()
        try complete(cmd)
        return out
    }

    @available(iOS 16.0, macCatalyst 16.0, macOS 13.0, *)
    private func spatial(_ scene: Scene) throws -> MTLTexture {
        let desc = MTLFXSpatialScalerDescriptor()
        desc.inputWidth = scene.width
        desc.inputHeight = scene.height
        desc.outputWidth = scene.width * 2
        desc.outputHeight = scene.height * 2
        desc.colorTextureFormat = .rgba8Unorm
        desc.outputTextureFormat = .rgba8Unorm
        desc.colorProcessingMode = .perceptual
        guard let fx = desc.makeSpatialScaler(device: gpu) else { throw Failure.unavailable }
        let cmd = try command()
        let output = try texture(scene, .rgba8Unorm, fx.outputTextureUsage, scale: 2)
        fx.colorTexture = try upload(scene.color, scene, .rgba8Unorm, fx.colorTextureUsage, cmd)
        fx.inputContentWidth = scene.width
        fx.inputContentHeight = scene.height
        fx.outputTexture = output
        fx.encode(commandBuffer: cmd)
        try complete(cmd)
        return output
    }

    private static func transfer(linear: Bool) -> [UInt8] {
        (0...255).map { i in
            let x = Double(i) / 255
            let y: Double
            if linear {
                y = x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
            } else {
                y = x <= 0.0031308 ? x * 12.92 : 1.055 * pow(x, 1 / 2.4) - 0.055
            }
            return UInt8(clamping: Int((y * 255).rounded()))
        }
    }

    @available(iOS 16.0, macCatalyst 16.0, macOS 13.0, *)
    private func temporal() throws -> MTLTexture {
        if #available(iOS 17.0, macCatalyst 17.0, macOS 14.0, *) {
            guard MTLFXTemporalScalerDescriptor.supportedInputContentMinScale(device: gpu) <= 2,
                  MTLFXTemporalScalerDescriptor.supportedInputContentMaxScale(device: gpu) >= 2 else {
                throw Failure.unavailable
            }
        }
        let offsets: [SIMD2<Float>] = [SIMD2(-0.25, -0.25), SIMD2(0.25, 0.25),
                                       SIMD2(0.25, -0.25), SIMD2(-0.25, 0.25)]
        let first = Scene(portrait: portrait, time: -2, jitter: offsets[0], aa: false)
        let desc = MTLFXTemporalScalerDescriptor()
        desc.inputWidth = first.width
        desc.inputHeight = first.height
        desc.outputWidth = first.width * 2
        desc.outputHeight = first.height * 2
        desc.colorTextureFormat = .rgba8Unorm
        desc.depthTextureFormat = .r32Float
        desc.motionTextureFormat = .rg16Float
        desc.outputTextureFormat = .rgba8Unorm
        desc.isAutoExposureEnabled = false
        guard let fx = desc.makeTemporalScaler(device: gpu) else { throw Failure.unavailable }
        let output = try texture(first, .rgba8Unorm, fx.outputTextureUsage, scale: 2)
        let table = Self.transfer(linear: true)
        fx.inputContentWidth = first.width
        fx.inputContentHeight = first.height
        fx.motionVectorScaleX = 1
        fx.motionVectorScaleY = 1
        fx.isDepthReversed = false
        fx.preExposure = 1
        // Our synthetic lighting has constant exposure. R16Float 0x3c00 is 1.0.
        let exposureDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float,
            width: 1, height: 1, mipmapped: false)
        exposureDesc.storageMode = .shared
        exposureDesc.usage = .shaderRead
        guard let exposure = gpu.makeTexture(descriptor: exposureDesc) else { throw Failure.allocation }
        var unity: UInt16 = 0x3c00
        exposure.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0,
                         withBytes: &unity, bytesPerRow: 2)
        fx.exposureTexture = exposure
        for (i, offset) in offsets.enumerated() {
            let cmd = try command()
            let frame = i == 0 ? first : Scene(portrait: portrait, time: Float(i-2), jitter: offset, aa: false)
            let linear: [SIMD4<UInt8>] = frame.color.map { p in
                SIMD4(table[Int(p.x)], table[Int(p.y)], table[Int(p.z)], 255)
            }
            fx.colorTexture = try upload(linear, frame, .rgba8Unorm, fx.colorTextureUsage, cmd)
            fx.depthTexture = try upload(frame.depth, frame, .r32Float, fx.depthTextureUsage, cmd)
            fx.motionTexture = try upload(frame.motion, frame, .rg16Float, fx.motionTextureUsage, cmd)
            fx.outputTexture = output
            fx.reset = i == 0
            fx.jitterOffsetX = offset.x
            fx.jitterOffsetY = offset.y
            fx.encode(commandBuffer: cmd)
            try complete(cmd)
        }
        return output
    }

    #if compiler(>=6.2)
    @available(iOS 26.0, macCatalyst 26.0, macOS 26.0, *)
    private func interpolate() throws -> MTLTexture {
        let a = Scene(portrait: portrait, time: 0)
        let b = Scene(portrait: portrait, time: 1)
        let desc = MTLFXFrameInterpolatorDescriptor()
        desc.inputWidth = a.width
        desc.inputHeight = a.height
        desc.outputWidth = a.width
        desc.outputHeight = a.height
        desc.colorTextureFormat = .rgba8Unorm
        desc.outputTextureFormat = .rgba8Unorm
        desc.depthTextureFormat = .r32Float
        desc.motionTextureFormat = .rg16Float
        guard let fx = desc.makeFrameInterpolator(device: gpu) else { throw Failure.unavailable }
        let output = try texture(a, .rgba8Unorm, fx.outputTextureUsage)
        fx.nearPlane = Scene.near
        fx.farPlane = Scene.far
        fx.fieldOfView = Scene.verticalFOV
        fx.aspectRatio = Float(a.width) / Float(a.height)
        fx.deltaTime = Scene.step
        fx.isDepthReversed = false
        fx.motionVectorScaleX = 1
        fx.motionVectorScaleY = 1
        fx.jitterOffsetX = 0
        fx.jitterOffsetY = 0
        var previous: MTLTexture?
        for frame in [a, b] {
            let cmd = try command()
            let color = try upload(frame.color, frame, .rgba8Unorm, fx.colorTextureUsage, cmd)
            fx.shouldResetHistory = previous == nil
            fx.prevColorTexture = previous ?? color
            fx.colorTexture = color
            fx.motionTexture = try upload(frame.motion, frame, .rg16Float, fx.motionTextureUsage, cmd)
            fx.depthTexture = try upload(frame.depth, frame, .r32Float, fx.depthTextureUsage, cmd)
            fx.outputTexture = output
            fx.encode(commandBuffer: cmd)
            try complete(cmd)
            previous = color
        }
        return output
    }
    #endif
}
