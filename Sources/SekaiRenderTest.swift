#if EMU
import AppKit
import simd

/// Exercise both the gallery path and a live motion state across model changes.
enum SekaiRenderTest {
    private static let canvas = CGRect(x: 0, y: 0, width: 240, height: 220)
    private static let front: Float = -.pi / 2
    private struct Failure: LocalizedError, CustomStringConvertible {
        let description: String
        var errorDescription: String? { description }
        init(_ message: String) { description = message }
    }

    static func check(_ dir: String, ids: [Int]) throws {
        let catalog = SekaiCharacter.all.map(\.id)
        guard catalog.count == 31, Set(catalog).count == catalog.count else {
            throw Failure("Expected 31 distinct characters, got \(catalog)")
        }
        let requested = ids.isEmpty ? catalog : ids
        for id in requested where !catalog.contains(id) { throw Failure("Unknown character \(id)") }
        for (a, b) in zip(requested, requested.dropFirst()) where a == b {
            throw Failure("Consecutive visits to \(a) do not switch rigs")
        }
        let root = URL(fileURLWithPath: dir, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let renderer = EmuRenderer.shared, motion = EmuMotion()
        var portraits = [Int: Data]()
        for id in requested {
            try autoreleasepool {
                let character = SekaiCharacter.named(id), style = character.style
                let rig = renderer.rig(for: style)
                guard character.id == id, style.isEmu, rig.number == id else {
                    throw Failure("\(id) resolved to \(character.id), rig \(rig.number)")
                }
                let label = "\(id) \(character.name)"
                let pose = try checkSwitch(motion, rig, label)
                let portrait = try checkFaces(renderer, pose, style, label)
                if let previous = portraits.first(where: { $0.key != id && $0.value == portrait })?.key {
                    throw Failure("\(label) has the same unstyled front render as \(previous)")
                }

                if let previous = portraits.updateValue(portrait, forKey: id), previous != portrait {
                    throw Failure("\(label) changed appearance on return")
                }

                // Hold the same idle pose for all three camera angles.
                var angles = Set<Data>()
                for (name, heading) in [("front", front), ("side", Float(0)), ("back", -front)] {
                    let data = try sample(root, id, style, name, .idle, 0.4, heading)
                    guard angles.insert(data).inserted else { throw Failure("\(label) duplicate view \(name)") }
                }
                for act in Act.allCases where act != .idle {
                    try autoreleasepool {
                        var time = (act.duration ?? 0.88) * 0.46
                        var heading: Float = -2.16
                        switch act {
                        case .walk: time = 0.18
                        case .run: time = 0.11
                        case .fall: time = 1.4
                        case .sleep: time = 2.32
                        case .meow: time = 0.58; heading = front
                        case .sit: heading = front
                        default: break
                        }
                        _ = try sample(root, id, style, act == .meow ? "cheer" : act.rawValue, act, time, heading)
                    }
                }
                print("PASS \(label) • \(rig.joints.count) joints")
            }
        }
        print("PASS \(portraits.count) distinct characters, \(requested.count) visits, " +
              "\(Act.allCases.count) actions, 3 idle angles, \(EmuExpression.allCases.count) expression modes per visit")
    }

    private static func checkSwitch(_ motion: EmuMotion, _ rig: EmuRig, _ label: String) throws -> EmuFrame {
        let a = Animator()
        a.heading = front
        a.seek(0.4)
        let pose = motion.frame(a, rig, bones: true)
        let fresh = EmuMotion().frame(a, rig, bones: true)
        guard pose.number == rig.number, pose.palette.count == rig.joints.count,
              pose.palette == fresh.palette, pose.view == fresh.view, pose.face == fresh.face else {
            throw Failure("\(label) retained another character's pose after switching rigs")
        }
        // Leave rotation and blend state dirty at the next switch's exact clock
        // time. A reset based only on clock rollback would miss this transition.
        a.emuVoice = VoiceBook.solos(rig.number)[0]
        for act in Act.allCases.filter({ $0 != .roll }) + [.roll] {
            a.play(act, restart: true)
            for step in 0...24 {
                a.heading = Float(step) * .pi / 12
                a.step(1 / 60)
                if act == .roll && step == 24 { a.seek(0.4) }
                let f = motion.frame(a, rig, bones: true)
                guard f.number == rig.number, f.palette.count == rig.joints.count,
                      (0..<32).contains(f.face.x), (0..<16).contains(f.face.y),
                      !f.anchors.bones.isEmpty, f.anchors.bones.joined().allSatisfy({
                          canvas.contains(CGPoint(x: CGFloat($0.x), y: CGFloat($0.y)))
                      }) else {
                    throw Failure("\(label) invalid \(act.rawValue) frame at step \(step)")
                }
            }
        }
        return pose
    }

    private static func checkFaces(_ renderer: EmuRenderer, _ pose: EmuFrame, _ style: Style,
                                   _ label: String) throws -> Data {
        var s = style, variants = [Data: EmuExpression]()
        s.outlineWidth = 0
        for expression in EmuExpression.allCases {
            s.expression = expression
            let image = renderer.image(pose, s, crop: canvas, scale: 1, shadow: 0)
            let data = try pixels(image, "\(label) \(expression.rawValue)", scale: 1, bubble: false)
            // Auto can legitimately select one of the fixed tiles.
            if expression == .auto { continue }
            if let other = variants.updateValue(expression, forKey: data) {
                throw Failure("\(label) identical fixed expressions \(other) and \(expression)")
            }
        }
        guard let portrait = variants.first(where: { $0.value == .smile })?.key else {
            throw Failure("\(label) missing fixed smile")
        }
        return portrait
    }

    private static func sample(_ root: URL, _ id: Int, _ style: Style, _ name: String, _ act: Act,
                               _ t: Float, _ heading: Float) throws -> Data {
        let label = "\(id)-\(name)"
        guard let image = Still.image(style, act: act, t: t, heading: heading, scale: 2, crop: canvas) else {
            throw Failure("Couldn't render \(label)")
        }
        let data = try pixels(image, label, scale: 2, bubble: act == .meow)
        if [.idle, .walk, .run, .sit, .sleep, .meow].contains(act) {
            guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                throw Failure("Couldn't encode \(label)")
            }
            try png.write(to: root.appendingPathComponent(label + ".png"), options: .atomic)
        }
        return data
    }

    // Both the little-endian Metal BGRA readback and Still's RGBA context
    // place alpha last in memory. Respect row padding when testing the edges.
    private static func pixels(_ image: CGImage, _ label: String, scale: Int, bubble: Bool) throws -> Data {
        let w = image.width, h = image.height, row = image.bytesPerRow
        guard w == 240 * scale, h == 220 * scale, image.bitsPerPixel == 32, row >= w * 4,
              let bytes = image.dataProvider?.data, CFDataGetLength(bytes) >= row * h,
              let p = CFDataGetBytePtr(bytes) else { throw Failure("\(label) invalid bitmap") }
        var solid = 0, center = 0
        for y in 0..<h {
            for x in 0..<w {
                let alpha = p[y * row + x * 4 + 3]
                if alpha > 0 && (x == 0 || x == w-1 || y == 0 || y == h-1) {
                    throw Failure("\(label) clipped at (\(x), \(y)), alpha \(alpha)")
                }
                if alpha > 127 { solid += 1 }
                if alpha > 240 && x >= 90*scale && x < 150*scale && y >= 70*scale && y < 160*scale {
                    center += 1
                }
            }
        }
        // Measure in square points. A bubble or shadow alone must never pass.
        let area = solid / (scale * scale), body = center / (scale * scale)
        guard (2500...(bubble ? 18000 : 10500)).contains(area), body >= 1400 else {
            throw Failure("\(label) unexpected coverage \(area), opaque center \(body)")
        }
        return bytes as Data
    }
}
#endif
