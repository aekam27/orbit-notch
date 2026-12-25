import AppKit
import Metal

// Offscreen shader checks. No window is shown and no display setting changes.
@main struct PrismChecks {
    static func main() throws {
        guard MTLCreateSystemDefaultDevice() != nil else {
            print("No Metal device, using Core Animation fallback")
            return
        }
        let source = URL(fileURLWithPath: CommandLine.arguments[1])
        let render = try Prism(source: source)
        let size = CGSize(width: 1512, height: 982)
        let tip = CGPoint(x: 756, y: 31)
        let native = CommandLine.arguments.contains("--retina")
        let scale = native ? 2 : 1
        let width = 1512 * scale
        let height = 982 * scale
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Prism.format, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        let target = render.device.makeTexture(descriptor: descriptor)!
        let ports: [ChargingPort] = [.magSafe, .leftRear, .leftFront, .right]
        var cases: [(String, PrismScene)] = [("opening", .opening)]
        for jack in ports {
            for state in [true, false] {
                cases.append(
                    (
                        jack.rawValue + (state ? " in" : " out"),
                        .charging(port: jack.origin(in: size), connected: state)
                    ))
            }
        }
        for (name, cue) in cases {
            func paint(_ phase: Double) -> Double {
                let scene = PrismFrame(cue, size: size, tip: tip, cutout: 185, phase: phase)
                let cmd = render.draw(scene, to: target)!
                cmd.waitUntilCompleted()
                precondition(cmd.status == .completed)
                return (cmd.gpuEndTime - cmd.gpuStartTime) * 1000
            }
            func opacity(_ area: MTLRegion) -> UInt8 {
                var bytes = [UInt8](repeating: 0, count: area.size.width * area.size.height * 4)
                target.getBytes(&bytes, bytesPerRow: 4 * area.size.width, from: area, mipmapLevel: 0)
                var result: UInt8 = 0
                for i in stride(from: 3, to: bytes.count, by: 4) {
                    precondition(bytes[i - 1] <= bytes[i] && bytes[i - 2] <= bytes[i] && bytes[i - 3] <= bytes[i])
                    result = max(result, bytes[i])
                }
                return result
            }
            let all = MTLRegionMake2D(0, 0, width, height)
            let camera = MTLRegionMake2D((756 - 23) * scale, 32 * scale, 46 * scale, 7 * scale)
            _ = paint(0)
            precondition(opacity(all) == 0)
            _ = paint(0.34)
            precondition(opacity(all) > 220)
            switch cue {
            case .opening:
                _ = paint(0.797)
                precondition(opacity(camera) > 230)
            case .charging(let port, let connected):
                let x = port.x > 0 ? width - 12 * scale : 0
                let source = MTLRegionMake2D(x, (Int(port.y) - 5) * scale, 12 * scale, 10 * scale)
                let start = connected ? source : camera
                let finish = connected ? camera : source
                _ = paint(0.047)
                precondition(opacity(start) > 190 && opacity(finish) < 15)
                _ = paint(0.585)
                precondition(opacity(finish) > 230)
                _ = paint(0.82)
                precondition(opacity(finish) > 80 && opacity(start) < 25)
            }
            _ = paint(1)
            precondition(opacity(all) == 0)
            let samples = (1...24).map { paint(Double($0) / 27) }.sorted()
            print(
                name, width, height, "endpoints and transparency passed. Median GPU ms", samples[12], "p95",
                samples[22])
            fflush(stdout)
        }
    }
}
