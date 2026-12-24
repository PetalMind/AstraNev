import Foundation
import MapLibre
import MetalKit
import OSLog
import simd

/// Natywne budynki dają bryłę i jej wysokość. Ta warstwa dokłada elewacje, dachy
/// i miękkie przejście w grunt, w tej samej palecie co bryła, pod etykietami i trasą.
/// Własny bufor głębi zapobiega prześwitywaniu okien przez dachy i inne budynki.
final class MapBuildingFacadeLayer: MLNCustomStyleLayer {
    static let layerID = "naviastra-building-procedural-facades"
    private let logger = Logger(subsystem: "NaviAstra", category: "BuildingFacades")
    private let lock = NSLock()
    private var mesh = BuildingFacadeMesh()
    private var enabled = false
    private var intensity: Float = 0
    private var quiet = false
    private var dark = false
    private var navigating = false
    private var device: MTLDevice?
    private var library: MTLLibrary?
    private var wallDepthPipeline: MTLRenderPipelineState?
    private var roofDepthPipeline: MTLRenderPipelineState?
    private var roofFinishPipeline: MTLRenderPipelineState?
    private var facadePipeline: MTLRenderPipelineState?
    private var groundPipeline: MTLRenderPipelineState?
    private var compositePipeline: MTLRenderPipelineState?
    private var writeDepth: MTLDepthStencilState?
    private var readDepth: MTLDepthStencilState?
    private var noDepth: MTLDepthStencilState?
    private var wallsBuffer: MTLBuffer?
    private var wallColorsBuffer: MTLBuffer?
    private var roofsBuffer: MTLBuffer?
    private var roofFinishesBuffer: MTLBuffer?
    private var groundBuffer: MTLBuffer?
    private var wallRampsBuffer: MTLBuffer?
    private var roofRampsBuffer: MTLBuffer?
    /// Siła wykończenia każdego budynku. Nowa wartość z następnego odczytu jest osiągana stopniowo.
    private var presence = MapPresence<Float>()
    private var rampRevision = 0
    private var uploadedRampRevision = 0
    private var uploadedSignature: Int?
    private var colorTarget: MTLTexture?
    private var depthTarget: MTLTexture?
    private var prepared = false
    private var failed = false

    func updateVisibility(on map: MLNMapView, settings: MapSettings, dark: Bool, renderingEnabled: Bool) {
        let lighting = MapBuildingLighting.resolve(appearance: settings.appearance, coordinate: map.centerCoordinate)
        let nextIntensity = dark ? Float((lighting.intensity * 20).rounded() / 20) : 0
        let nextNavigating = settings.context.isNavigating
        lock.lock()
        let visible = renderingEnabled && settings.overlays.buildings3D && settings.cameraMode == .threeD
            && settings.baseMap != .satellite && BuildingMeshGenerator.showsDetail(on: map, retained: enabled)
        let changed = enabled != visible || self.dark != dark || intensity != nextIntensity
            || quiet != lighting.quiet || navigating != nextNavigating
        enabled = visible
        self.dark = dark
        intensity = nextIntensity
        quiet = lighting.quiet
        navigating = nextNavigating
        lock.unlock()
        if changed { setNeedsDisplay() }
    }

    func updateGeometry(on map: MLNMapView, layerIDs: Set<String>) {
        lock.lock()
        let shouldUpdate = enabled
        lock.unlock()
        guard shouldUpdate else { return }
        let updated = BuildingMeshGenerator.make(
            features: map.visibleFeatures(in: MapDetailPolicy.reach(of: map.bounds), styleLayerIdentifiers: layerIDs), map: map)
        lock.lock()
        let changed = updated.signature != mesh.signature
        mesh = updated
        var targets: [Float: Float] = [:]
        for wall in updated.walls where wall.light.w != 0 { targets[wall.normal.z] = max(targets[wall.normal.z] ?? 0, wall.light.z) }
        let ramped = presence.update(targets)
        if ramped { rampRevision &+= 1 }
        lock.unlock()
        if changed || ramped { setNeedsDisplay() }
    }

    override func didMove(to mapView: MLNMapView) {
        super.didMove(to: mapView)
        setup(on: mapView)
    }

    private func setup(on map: MLNMapView) {
        guard library == nil, !failed else { return }
        let resource = map.backendResource()
        device = resource.device
        guard let device else { return }
        do {
            let library = try device.makeLibrary(source: Self.shader, options: nil)
            self.library = library
            func pipeline(vertex: String, fragment: String?, mapTarget: Bool = false) throws -> MTLRenderPipelineState {
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = library.makeFunction(name: vertex)
                descriptor.fragmentFunction = fragment.flatMap { library.makeFunction(name: $0) }
                descriptor.colorAttachments[0].pixelFormat = mapTarget ? resource.mtkView.colorPixelFormat : .bgra8Unorm
                descriptor.depthAttachmentPixelFormat = mapTarget ? resource.mtkView.depthStencilPixelFormat : .depth32Float
                descriptor.stencilAttachmentPixelFormat = mapTarget ? resource.mtkView.depthStencilPixelFormat : .invalid
                descriptor.rasterSampleCount = mapTarget ? max(1, resource.mtkView.sampleCount) : 1
                let color = descriptor.colorAttachments[0]!
                color.writeMask = fragment == nil ? [] : .all
                color.isBlendingEnabled = fragment != nil
                color.sourceRGBBlendFactor = .one
                color.destinationRGBBlendFactor = .oneMinusSourceAlpha
                color.sourceAlphaBlendFactor = .one
                color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                return try device.makeRenderPipelineState(descriptor: descriptor)
            }
            wallDepthPipeline = try pipeline(vertex: "facadeVertex", fragment: nil)
            roofDepthPipeline = try pipeline(vertex: "roofFinishVertex", fragment: nil)
            roofFinishPipeline = try pipeline(vertex: "roofFinishVertex", fragment: "roofFinishFragment")
            facadePipeline = try pipeline(vertex: "facadeVertex", fragment: "facadeFragment")
            groundPipeline = try pipeline(vertex: "groundVertex", fragment: "groundFragment")
            compositePipeline = try pipeline(vertex: "compositeVertex", fragment: "compositeFragment", mapTarget: true)
            let depth = MTLDepthStencilDescriptor()
            depth.depthCompareFunction = .lessEqual
            depth.isDepthWriteEnabled = true
            writeDepth = device.makeDepthStencilState(descriptor: depth)
            depth.isDepthWriteEnabled = false
            readDepth = device.makeDepthStencilState(descriptor: depth)
            depth.depthCompareFunction = .always
            noDepth = device.makeDepthStencilState(descriptor: depth)
        } catch {
            failed = true
            logger.error("Nie udało się przygotować warstwy fasad: \(error.localizedDescription, privacy: .private)")
        }
    }

    override func willMove(from mapView: MLNMapView) {
        prepared = false
        wallsBuffer = nil
        wallColorsBuffer = nil
        roofsBuffer = nil
        roofFinishesBuffer = nil
        groundBuffer = nil
        wallRampsBuffer = nil
        roofRampsBuffer = nil
        colorTarget = nil
        depthTarget = nil
        library = nil
        device = nil
        wallDepthPipeline = nil
        roofDepthPipeline = nil
        roofFinishPipeline = nil
        facadePipeline = nil
        groundPipeline = nil
        compositePipeline = nil
        writeDepth = nil
        readDepth = nil
        noDepth = nil
        uploadedSignature = nil
        failed = false
        super.willMove(from: mapView)
    }

    override func preDraw(in mapView: MLNMapView, with context: MLNStyleLayerDrawingContext) {
        prepared = false
        lock.lock()
        let mesh = self.mesh, enabled = self.enabled, intensity = self.intensity
        let dark = self.dark, quiet = self.quiet, navigating = self.navigating
        let presence = self.presence, rampRevision = self.rampRevision
        lock.unlock()
        // MapLibre 6.29 passes pitch in radians through the native drawing context.
        guard enabled, context.zoomLevel >= 16.8, context.pitch > 22 * .pi / 180, !mesh.walls.isEmpty else {
            colorTarget = nil
            depthTarget = nil
            return
        }
        setup(on: mapView)
        guard let device, let commandBuffer, let wallDepthPipeline, let roofDepthPipeline, let facadePipeline,
              let roofFinishPipeline, let groundPipeline, let writeDepth, let readDepth else { return }
        let resource = mapView.backendResource()
        let size = resource.mtkView.drawableSize
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return }
        // Bound the two private attachments to at most 32 MiB even on large iPads.
        let targetScale = min(1, 2_048 / max(size.width, size.height))
        let width = max(1, Int(size.width * targetScale)), height = max(1, Int(size.height * targetScale))
        if colorTarget?.width != width || colorTarget?.height != height {
            let color = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
            color.usage = [.renderTarget, .shaderRead]
            color.storageMode = .private
            colorTarget = device.makeTexture(descriptor: color)
            let depth = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: width, height: height, mipmapped: false)
            depth.usage = .renderTarget
            depth.storageMode = .private
            depthTarget = device.makeTexture(descriptor: depth)
        }
        if uploadedSignature != mesh.signature || uploadedRampRevision != rampRevision {
            func buffer<T>(_ values: [T]) -> MTLBuffer? {
                guard !values.isEmpty else { return nil }
                return values.withUnsafeBytes { bytes in
                    bytes.baseAddress.flatMap { device.makeBuffer(bytes: $0, length: bytes.count, options: .storageModeShared) }
                }
            }
            wallsBuffer = buffer(mesh.walls)
            wallColorsBuffer = buffer(mesh.wallColors)
            roofsBuffer = buffer(mesh.roofs)
            roofFinishesBuffer = buffer(mesh.roofFinishes)
            groundBuffer = buffer(mesh.ground)
            wallRampsBuffer = buffer(mesh.walls.map { presence.ramp(of: $0.normal.z) })
            roofRampsBuffer = buffer(mesh.roofOwners.flatMap {
                Array(repeating: presence.ramp(of: $0.building), count: $0.vertices)
            })
            uploadedSignature = mesh.signature
            uploadedRampRevision = rampRevision
        }
        guard let colorTarget, let depthTarget, let wallsBuffer, let wallColorsBuffer, let wallRampsBuffer else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = colorTarget
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.depthAttachment.texture = depthTarget
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth = 1
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.label = "NaviAstra — wykończenie fasad i dachów"
        var matrix = Self.localMatrix(context.projectionMatrix, mesh: mesh, zoom: context.zoomLevel,
                                      longitude: context.centerCoordinate.longitude)
        var lighting = SIMD4<Float>(dark ? 1 : 0, intensity * (quiet ? 0.55 : 1),
                                     navigating ? 0.72 : 1, Float(min(1, max(0, (context.zoomLevel - 16.8) / 0.8))
                                        * min(1, max(0, (context.pitch * 180 / .pi - 22) / 13))))
        var night = SIMD4<Float>(MapBuildingAppearance.rgb(MapBuildingAppearance.nightTint),
                                 Float(MapBuildingAppearance.nightRetention))
        let now = CACurrentMediaTime()
        var clock = SIMD2<Float>(presence.time(now), Float(1 / MapPresence<Float>.duration))
        if presence.isAnimating(now) { DispatchQueue.main.async { [weak self] in self?.setNeedsDisplay() } }
        encoder.setCullMode(.none)
        encoder.setVertexBytes(&matrix, length: MemoryLayout<simd_float4x4>.stride, index: 1)
        encoder.setVertexBytes(&clock, length: MemoryLayout<SIMD2<Float>>.stride, index: 4)
        encoder.setFragmentBytes(&lighting, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
        encoder.setFragmentBytes(&night, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
        func drawWalls(_ pipeline: MTLRenderPipelineState) {
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBuffer(wallsBuffer, offset: 0, index: 0)
            encoder.setVertexBuffer(wallColorsBuffer, offset: 0, index: 2)
            encoder.setVertexBuffer(wallRampsBuffer, offset: 0, index: 3)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: mesh.walls.count)
        }
        func drawRoofs(_ pipeline: MTLRenderPipelineState) {
            guard let roofsBuffer, let roofFinishesBuffer, let roofRampsBuffer else { return }
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBuffer(roofsBuffer, offset: 0, index: 0)
            encoder.setVertexBuffer(roofFinishesBuffer, offset: 0, index: 2)
            encoder.setVertexBuffer(roofRampsBuffer, offset: 0, index: 3)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: mesh.roofs.count)
        }
        encoder.setDepthStencilState(writeDepth)
        drawWalls(wallDepthPipeline)
        drawRoofs(roofDepthPipeline)
        encoder.setDepthStencilState(readDepth)
        encoder.setDepthBias(-4, slopeScale: -0.5, clamp: 0)
        if let groundBuffer {
            encoder.setRenderPipelineState(groundPipeline)
            encoder.setVertexBuffer(groundBuffer, offset: 0, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: mesh.ground.count)
        }
        drawWalls(facadePipeline)
        drawRoofs(roofFinishPipeline)
        encoder.endEncoding()
        prepared = true
    }

    override func draw(in mapView: MLNMapView, with context: MLNStyleLayerDrawingContext) {
        guard prepared, let renderEncoder, let compositePipeline, let noDepth, let colorTarget else { return }
        renderEncoder.setRenderPipelineState(compositePipeline)
        renderEncoder.setDepthStencilState(noDepth)
        renderEncoder.setCullMode(.none)
        renderEncoder.setDepthBias(0, slopeScale: 0, clamp: 0)
        renderEncoder.setFragmentTexture(colorTarget, index: 0)
        renderEncoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
    }

    static func localMatrix(_ value: MLNMatrix4, mesh: BuildingFacadeMesh, zoom: Double,
                                    longitude: Double) -> simd_float4x4 {
        let projection = simd_double4x4(columns: (
            SIMD4(value.m00, value.m01, value.m02, value.m03),
            SIMD4(value.m10, value.m11, value.m12, value.m13),
            SIMD4(value.m20, value.m21, value.m22, value.m23),
            SIMD4(value.m30, value.m31, value.m32, value.m33)))
        let world = 512 * pow(2, zoom)
        let scale = world / mesh.metersPerWorld
        var originX = mesh.origin.x
        originX += (((longitude + 180) / 360) - originX).rounded()
        let local = simd_double4x4(columns: (
            SIMD4(scale, 0, 0, 0), SIMD4(0, scale, 0, 0), SIMD4(0, 0, 1, 0),
            SIMD4(originX * world, mesh.origin.y * world, 0, 1)))
        // Translate in double precision before converting local coordinates for Metal.
        let result = projection * local
        return simd_float4x4(columns: (SIMD4<Float>(result.columns.0), SIMD4<Float>(result.columns.1),
                                       SIMD4<Float>(result.columns.2), SIMD4<Float>(result.columns.3)))
    }

    /// `lighting`: noc, siła świateł, spokój podczas nawigacji, wejście detalu z kamerą.
    /// `night`: odcień nocy i udział barwy dziennej, jak w natywnej bryle.
    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Wall { float4 origin; float4 edge; float4 layout; float4 light; float4 normal; };
    struct FacadeOut {
        float4 position [[position]];
        float2 meters;
        float4 layout [[flat]];
        float4 light [[flat]];
        float4 dimensions [[flat]];
        float4 color [[flat]];
        float3 normal [[flat]];
        float appearance [[flat]];
    };
    constant float2 corners[6] = {float2(0,0), float2(1,0), float2(1,1), float2(0,0), float2(1,1), float2(0,1)};
    constant float3 warmLight = float3(1.0, 0.84, 0.62);
    float4 clip(float4 p) { p.z = (p.z + p.w) * 0.5; return p; }
    uint hashCell(uint x) { x ^= x >> 16; x *= 0x7feb352du; x ^= x >> 15; x *= 0x846ca68bu; return x ^ (x >> 16); }

    // Słońce z południowego zachodu, jak MLNLight w MapLibreStyle.
    float3 lit(float3 color, float3 normal, float4 lighting, float4 night) {
        float sun = saturate(dot(normal, float3(-0.62, 0.62, 0.74)));
        float3 base = mix(color, mix(night.rgb, color, night.w), lighting.x);
        float3 tint = mix(float3(1.02, 1.0, 0.965), float3(0.80, 0.86, 0.94), lighting.x);
        return base * tint * mix(mix(0.70, 0.80, lighting.x), 1.04, sun);
    }
    // Przejście od poprzedniej do nowej siły wykończenia: początek, cel, czas startu.
    float rampValue(float4 ramp, float2 clock) { return mix(ramp.x, ramp.y, saturate((clock.x - ramp.z) * clock.y)); }
    float presence(float detail, float4 lighting) { return smoothstep(0.02, 0.55, detail) * lighting.w; }

    vertex FacadeOut facadeVertex(uint v [[vertex_id]], uint i [[instance_id]],
                                  const device Wall *walls [[buffer(0)]], constant float4x4 &matrix [[buffer(1)]],
                                  const device float4 *colors [[buffer(2)]],
                                  const device float4 *ramps [[buffer(3)]], constant float2 &clock [[buffer(4)]]) {
        Wall wall = walls[i]; float2 uv = corners[v];
        FacadeOut out;
        float h = wall.origin.w - wall.origin.z;
        out.position = clip(matrix * float4(wall.origin.xy + wall.edge.xy * uv.x, wall.origin.z + uv.y * h, 1));
        out.meters = float2(uv.x * wall.edge.z, uv.y * h);
        out.dimensions = float4(wall.edge.z, wall.edge.w, h, wall.origin.z);
        out.layout = wall.layout; out.light = wall.light;
        out.color = colors[i];
        out.normal = float3(wall.normal.xy, 0);
        out.appearance = rampValue(ramps[i], clock);
        return out;
    }
    fragment float4 facadeFragment(FacadeOut in [[stage_in]], constant float4 &lighting [[buffer(0)]],
                                   constant float4 &night [[buffer(1)]]) {
        if (abs(in.light.w) < 0.5) discard_fragment();
        int profile = int(abs(in.light.w) + 0.5);
        bool residential = profile == 1 || profile == 8, office = profile == 2, retail = profile == 4;
        bool industrial = profile == 6, landmark = profile == 7;
        float fade = presence(in.appearance, lighting);
        float contrast = lighting.z;
        float2 m = in.meters;
        float span = in.dimensions.x, story = in.dimensions.y, height = in.dimensions.z;
        float2 pixel = max(float2(0.02), fwidth(m));
        bool grounded = in.dimensions.w < 0.5;
        float3 wall = lit(in.color.rgb, in.normal, lighting, night);
        // Odbite niebo rozjaśnia górę ściany, a przy gruncie zostaje cień.
        wall *= mix(0.93, 1.03, saturate(m.y / max(6.0, height)));
        if (grounded) wall *= mix(0.86, 1.0, smoothstep(0.0, 1.8, m.y));
        float3 color = wall;
        float cornice = smoothstep(height - 0.34 - pixel.y, height - 0.34, m.y);
        color = mix(color, wall * 1.06, cornice * contrast);
        if (grounded && !office) color = mix(color, wall * 0.84, (1 - smoothstep(0.5, 0.5 + pixel.y, m.y)) * contrast);
        float fine = 1 - smoothstep(0.25, 1.1, max(pixel.x, pixel.y));
        if (industrial) {
            float rib = abs(fract(m.x / 0.9) - 0.5) * 2;
            color *= 1 - 0.07 * smoothstep(0.55, 0.95, rib) * fine * contrast;
        } else if (landmark) {
            float pier = abs(fract(m.x / 4.2) - 0.5) * 4.2;
            color = mix(color, wall * 1.05, smoothstep(1.55, 1.62 + pixel.x, pier) * fine * contrast);
        }
        if (in.light.w < 0 || in.layout.z < 1) return float4(color, 1) * fade;

        float pitch = max(0.1, (span - 1.0) / in.layout.z);
        float2 grid = float2((m.x - 0.5) / pitch, m.y / story);
        int2 cell = int2(floor(grid));
        if (cell.x < 0 || cell.x >= int(in.layout.z) || cell.y < 0 || cell.y >= int(in.layout.w)) return float4(color, 1) * fade;
        uint wallSeed = hashCell(uint(in.light.x));
        uint seed = hashCell(uint(in.light.x) ^ (uint(cell.x) * 73856093u) ^ (uint(cell.y) * 19349663u));
        float random = float((seed >> 16) & 255u) / 255.0;

        bool shop = grounded && cell.y == 0 && in.layout.w > 1.5 && (retail || profile == 3 || office);
        float2 local = float2((fract(grid.x) - 0.5) * pitch, fract(grid.y) * story);
        float2 size = float2(in.layout.x, in.layout.y);
        float sill = office ? 0.55 : 0.85;
        if (office) size.x = pitch - 0.28;
        if (shop) { size = float2(pitch - 0.45, story - 1.15); sill = 0.35; }
        size.y = min(size.y, story - sill - 0.35);
        // Wysokie bloki mieszkalne mają balkony w co trzeciej osi; portfenetr sięga podłogi.
        bool balcony = residential && in.layout.w >= 4 && cell.y > 0 && span > 9 && (uint(cell.x) + wallSeed) % 3u == 0u;
        if (balcony) { size.y += sill - 0.12; sill = 0.12; }
        float2 center = float2(local.x, local.y - sill - size.y * 0.5);
        float2 edge = abs(center) - size * 0.5;
        float2 cover = 1 - smoothstep(-pixel * 0.7, pixel * 0.7, edge);
        float opening = cover.x * cover.y;
        float2 outer = 1 - smoothstep(0.11 - pixel * 0.7, 0.11 + pixel * 0.7, edge);
        float frame = max(0.0, outer.x * outer.y - opening);

        // Szyba odbija jaśniejsze niebo u góry i ciemniejszą ulicę u dołu.
        float sky = saturate(0.30 + 0.45 * (center.y / size.y + 0.5) + 0.30 * m.y / max(12.0, height) + (random - 0.5) * 0.22);
        float3 glass = mix(float3(0.27, 0.36, 0.43), float3(0.66, 0.77, 0.84), sky);
        if (residential && !balcony && (seed % 5u) < 2u) {
            // Zasłony i rolety w części mieszkań.
            float drop = 0.35 + 0.45 * random;
            glass = mix(glass, float3(0.86, 0.84, 0.79), 0.55 * step(1 - drop, center.y / size.y + 0.5));
        }
        glass *= mix(0.86, 1.0, saturate(dot(in.normal, float3(-0.62, 0.62, 0)) + 0.6));
        glass = mix(glass, float3(0.075, 0.105, 0.15) + sky * 0.035, lighting.x);
        bool isLit = lighting.y > 0 && float(seed & 65535u) / 65535.0 < (shop ? 0.75 : in.light.y) * mix(0.6, 1.0, lighting.y);
        float3 lamp = (seed % 7u == 0u) ? float3(0.88, 0.92, 1.0) : mix(warmLight, float3(1.0, 0.92, 0.80), random);
        if (isLit) glass = mix(glass, lamp * (0.72 + 0.28 * random), 0.88 * lighting.y);
        // Głębokość ościeża: cień nadproża i lewego boku.
        float reveal = max(smoothstep(size.y * 0.5 - 0.22, size.y * 0.5 - 0.08, center.y),
                           smoothstep(size.x * 0.5 - 0.14, size.x * 0.5 - 0.05, -center.x));
        glass *= 1 - 0.30 * reveal * (isLit ? 0.4 : 1.0);
        float3 frameColor = office ? mix(wall * 0.62, float3(0.20, 0.25, 0.29), 0.35 * (1 - lighting.x)) : min(wall * 1.13, float3(1));
        bool split = !shop && (office || size.x > 1.0);
        float bar = split ? 1 - smoothstep(0.045 - pixel.x * 0.7, 0.045 + pixel.x * 0.7, abs(center.x)) : 0;
        glass = mix(glass, frameColor, bar * 0.85 * opening);

        float3 detailed = mix(color, frameColor, frame * 0.9);
        float under = cover.x * smoothstep(-size.y * 0.5 - 0.42, -size.y * 0.5 - 0.10, center.y) * step(center.y, -size.y * 0.5);
        detailed = mix(detailed, wall * 0.86, under * 0.55 * (1 - frame) * (office || balcony ? 0 : 1));
        detailed = mix(detailed, glass, opening);
        if (shop) {
            float fascia = smoothstep(story - 0.62 - pixel.y, story - 0.62, local.y) * step(local.y, story - 0.12);
            detailed = mix(detailed, wall * 0.70, fascia * 0.8);
        }
        if (balcony) {
            float wide = 1 - smoothstep(pitch * 0.47 - pixel.x, pitch * 0.47, abs(local.x));
            float rail = wide * (1 - smoothstep(1.02 - pixel.y, 1.02, local.y));
            float slab = wide * (1 - smoothstep(0.16 - pixel.y, 0.16, local.y));
            float post = smoothstep(0.35, 0.6, abs(fract(local.x / 0.42) - 0.5) * 2) * 0.10 * fine;
            detailed = mix(detailed, wall * (0.90 - post), rail * 0.90);
            detailed = mix(detailed, wall * 1.10, slab);
        }
        float shade = residential && in.layout.w >= 4 && cell.y < int(in.layout.w) - 1 && cell.y >= 0
            && (uint(cell.x) + wallSeed) % 3u == 0u && span > 9 ? smoothstep(story - 0.7, story, local.y) : 0;
        detailed *= 1 - 0.22 * shade;
        // Z daleka siatka przechodzi w średnią barwę zamiast migotać.
        float share = saturate(size.x * size.y / (pitch * story));
        float3 mean = mix(color, mix(float3(0.50, 0.60, 0.67), float3(0.09, 0.12, 0.17), lighting.x), share * 0.75);
        mean += warmLight * in.light.y * lighting.y * share * 0.45;
        detailed = mix(mean, detailed, fine);
        if (isLit) {
            float2 away = max(edge, float2(0));
            detailed += lamp * exp(-dot(away, away) / 0.12) * (1 - opening) * 0.10 * lighting.y;
        }
        return float4(mix(color, detailed, contrast), 1) * fade;
    }

    struct RoofFinish { float4 color; float4 normal; };
    struct RoofOut { float4 position [[position]]; float3 meters; float4 color [[flat]]; float4 normal [[flat]]; float appearance [[flat]]; };
    vertex RoofOut roofFinishVertex(uint v [[vertex_id]], const device float4 *vertices [[buffer(0)]],
                                    constant float4x4 &matrix [[buffer(1)]], const device RoofFinish *finishes [[buffer(2)]],
                                    const device float4 *ramps [[buffer(3)]], constant float2 &clock [[buffer(4)]]) {
        RoofOut out;
        out.position = clip(matrix * vertices[v]);
        out.meters = vertices[v].xyz;
        out.color = finishes[v].color; out.normal = finishes[v].normal;
        out.appearance = rampValue(ramps[v], clock);
        return out;
    }
    fragment float4 roofFinishFragment(RoofOut in [[stage_in]], constant float4 &lighting [[buffer(0)]],
                                       constant float4 &night [[buffer(1)]]) {
        if (in.normal.w < 0.02 || in.appearance < 0.02) discard_fragment();
        float3 normal = in.normal.xyz;
        float3 color = lit(in.color.rgb, normal, lighting, night);
        int material = int(in.color.w + 0.5);
        float slope = length(normal.xy);
        // Rzędy dachówek leżą na stałej wysokości, a rąbki blachy biegną w dół połaci.
        float2 across = slope > 0.05 ? float2(-normal.y, normal.x) / slope : float2(1, 0);
        float2 m = float2(dot(in.meters.xy, across), slope > 0.05 ? in.meters.z / slope : dot(in.meters.xy, float2(-across.y, across.x)));
        float2 pixel = max(float2(0.02), fwidth(m));
        float pattern = 0;
        if (material == 1) {
            float row = fract(m.y / 0.42);
            pattern = smoothstep(0.55, 1.0, row) * 0.16 * (1 - smoothstep(0.12, 0.4, pixel.y));
        } else if (material == 2) {
            float seam = abs(fract(m.x / 0.7) - 0.5) * 0.7;
            pattern = (1 - smoothstep(0.03, 0.03 + pixel.x, seam)) * 0.18 * (1 - smoothstep(0.2, 0.6, pixel.x));
        } else if (material == 3) {
            color *= 1.05;
        }
        color *= 1 - pattern * lighting.z;
        return float4(color, 1) * presence(in.appearance, lighting);
    }

    struct GroundOut { float4 position [[position]]; float2 light; };
    vertex GroundOut groundVertex(uint v [[vertex_id]], const device float4 *vertices [[buffer(0)]],
                                  constant float4x4 &matrix [[buffer(1)]]) {
        GroundOut out; float4 point = vertices[v];
        out.position = clip(matrix * float4(point.xy, 0.03, 1));
        out.light = point.zw;
        return out;
    }
    fragment float4 groundFragment(GroundOut in [[stage_in]], constant float4 &lighting [[buffer(0)]]) {
        float falloff = in.light.y * in.light.y * lighting.w;
        float shadow = falloff * mix(0.20, 0.34, lighting.x);
        float glow = falloff * in.light.x * lighting.y * 0.30;
        return float4(warmLight * glow, shadow * (1 - glow));
    }

    struct CompositeOut { float4 position [[position]]; float2 uv; };
    vertex CompositeOut compositeVertex(uint v [[vertex_id]]) {
        CompositeOut out;
        out.position = float4(corners[v] * 2 - 1, 1, 1);
        out.uv = float2(corners[v].x, 1 - corners[v].y);
        return out;
    }
    fragment float4 compositeFragment(CompositeOut in [[stage_in]], texture2d<float> image [[texture(0)]]) {
        constexpr sampler sampleFilter(filter::linear, address::clamp_to_edge);
        return image.sample(sampleFilter, in.uv);
    }
    """
}
