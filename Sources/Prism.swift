import AppKit
import Metal
import QuartzCore

// Both directions use the same screen-space contact. The GPU measures the
// position along this path from the port, even on the return journey.
enum PrismScene {
    case opening
    case charging(port: CGPoint, connected: Bool)

    var duration: TimeInterval {
        switch self {
        case .opening: return DisplayCue.lidUp.duration
        case .charging: return 1.28
        }
    }
}

struct PrismFrame {
    var panel: SIMD4<Float>
    var geometry: SIMD4<Float>
    var gesture: SIMD4<Float>
    init(_ scene: PrismScene, size: CGSize, tip: CGPoint, cutout: CGFloat, phase: Double) {
        panel = .init(0, 0, Float(tip.x), Float(tip.y))
        geometry = .init(Float(size.width), Float(size.height), Float(cutout / 2), Float(min(1, max(0, phase))))
        let time = Float(phase * scene.duration)
        switch scene {
        case .opening: gesture = .init(0, 0, 0, time)
        case .charging(let port, let connected):
            gesture = .init(connected ? 1 : 2, Float(port.x), Float(port.y), time)
        }
    }
}

final class Prism {
    let device: MTLDevice
    private let pipeline: MTLRenderPipelineState
    private let queue: MTLCommandQueue
    static let format: MTLPixelFormat = .bgra8Unorm
    enum Issue: Error { case unavailable, compilation }

    init(source: URL) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw Issue.unavailable
        }
        self.device = device
        self.queue = queue
        let library = try device.makeLibrary(source: String(contentsOf: source, encoding: .utf8), options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.colorAttachments[0].pixelFormat = Self.format
        descriptor.vertexFunction = library.makeFunction(name: "fieldVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "prismFragment")
        guard descriptor.vertexFunction != nil, descriptor.fragmentFunction != nil else { throw Issue.compilation }
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
    }

    // Compile once, off the UI thread. Existing vector effects are available
    // immediately and remain the fallback if the GPU is unavailable.
    private(set) static var ready: Prism?
    private static var requested = false
    static func warmUp() {
        guard !requested, let url = Bundle.main.url(forResource: "Prism", withExtension: "metal") else { return }
        requested = true
        DispatchQueue.global(qos: .utility).async {
            let engine = try? Prism(source: url)
            DispatchQueue.main.async { ready = engine }
        }
    }

    @discardableResult
    func draw(_ frame: PrismFrame, to texture: MTLTexture, present: CAMetalDrawable? = nil) -> MTLCommandBuffer? {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let buffer = queue.makeCommandBuffer(), let enc = buffer.makeRenderCommandEncoder(descriptor: pass)
        else {
            return nil
        }
        var data = frame
        data.panel.x = Float(texture.width)
        data.panel.y = Float(texture.height)
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentBytes(&data, length: MemoryLayout<PrismFrame>.stride, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        if let present { buffer.present(present) }
        buffer.commit()
        return buffer
    }
}

// Render only during an effect. Back pressure skips a frame instead of
// blocking hover, media controls, or the menu on a busy drawable queue.
final class PrismPlayback: NSObject {
    private let engine: Prism
    let layer: CAMetalLayer
    private let screenSize: CGSize
    private let target: CGPoint
    private let cutout: CGFloat
    private let output = DispatchQueue(label: "local.orbit.light", qos: .userInteractive)
    private let slot = DispatchSemaphore(value: 1)
    private var link: CADisplayLink?
    private let scene: PrismScene
    private var start = 0.0
    var end: Double { start + scene.duration }
    private var lastFrame = -Double.infinity

    init(engine: Prism, scene: PrismScene, screen: NSScreen, tip: CGPoint, cutout: CGFloat) {
        self.scene = scene
        self.engine = engine
        screenSize = screen.frame.size
        target = tip
        self.cutout = cutout
        let scale = min(2, screen.backingScaleFactor)
        layer = CAMetalLayer()
        layer.device = engine.device
        layer.isOpaque = false
        layer.backgroundColor = NSColor.clear.cgColor
        layer.pixelFormat = Prism.format
        layer.framebufferOnly = true
        layer.frame = CGRect(origin: .zero, size: screenSize)
        layer.contentsScale = scale
        layer.drawableSize = CGSize(width: screenSize.width * scale, height: screenSize.height * scale)
        layer.displaySyncEnabled = true
        layer.maximumDrawableCount = 3
        super.init()
    }
    func play(in view: NSView) {
        start = CACurrentMediaTime()
        let pulse = view.displayLink(target: self, selector: #selector(tick(_:)))
        let hz = Float(min(120, max(60, view.window?.screen?.maximumFramesPerSecond ?? 60)))
        let preferred: Float = ProcessInfo.processInfo.isLowPowerModeEnabled ? 60 : hz
        pulse.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: preferred, preferred: preferred)
        link = pulse
        pulse.add(to: .main, forMode: .common)
        draw(at: CACurrentMediaTime() + 1 / Double(preferred))
    }
    func stop() {
        link?.invalidate()
        link = nil
    }
    @objc private func tick(_ sender: CADisplayLink) {
        let now = max(CACurrentMediaTime(), sender.targetTimestamp)
        draw(at: now)
        if now >= end { stop() }
    }
    private func draw(at now: Double) {
        guard now > lastFrame, slot.wait(timeout: .now()) == .success else { return }
        let data = PrismFrame(
            scene, size: screenSize, tip: target, cutout: cutout, phase: (now - start) / scene.duration)
        lastFrame = now
        output.async { [engine, layer, slot] in
            defer { slot.signal() }
            autoreleasepool {
                guard let drawable = layer.nextDrawable() else { return }
                engine.draw(data, to: drawable.texture, present: drawable)
            }
        }
    }
}
