#if EMU
import AppKit
import AVFoundation
import simd

/// Uses the production skinning, Metal passes and mouse state machine. No
/// synthetic events are sent to the desktop. Failures are fatal in release too.
enum EmuTest {
    private static let canvas = CGRect(x:0,y:0,width:240,height:220)

    /// These regression tests exercise known identities, cue sequencing and
    /// saved settings from the original local cast. --check-pack accepts any cast.
    static func requireReferencePack() throws {
        let ids = Set(SekaiCharacter.all.map(\.id))
        guard ids.count == 31, ids.isSuperset(of: [101,106,114,115,116,121]),
              CharacterPack.featured == 114, CharacterPack.active.manifest.cheer["ja"] != nil,
              VoiceBook.lines.count == 1573, ids.allSatisfy({ VoiceBook.solos($0).count == 4 }),
              VoiceBook.dialogue(115, 114).contains(where: { $0.key == "2" }) else {
            throw PackError("This regression suite requires the 31-character reference pack. Use --check-pack for other packs.")
        }
    }

    static func check(_ dir: String) throws {
        let r = EmuRenderer.shared
        precondition(r.rig.number == 114 && r.rig.vertices == 4122 && r.rig.counts == [15753,696,168] && r.rig.joints.count == 74)
        let root = URL(fileURLWithPath: dir)
        try FileManager.default.createDirectory(at:root, withIntermediateDirectories:true)
        let a = Animator(), motion = EmuMotion()
        var i = 0
        for act in Act.allCases + [.idle,.walk,.run] {
            let heading: Float = i == 17 ? -1.57 : i == 18 ? 0 : i == 19 ? 1.57 : -1.98
            let t: Float = act == .sleep ? 2.32 : act == .fall ? 1.4 : (act.duration ?? 0.88)*0.46
            let image = Still.image(.emu,act:act,t:t,heading:heading,scale:2,crop:canvas)!
            let data = NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])!
            try data.write(to:root.appendingPathComponent(String(format:"%02d.png",i)))
            a.play(act,restart:true)
            for j in 0..<65 {
                a.heading = Float(j) * .pi / 32
                a.step(1/60)
                let f = motion.frame(a,r.rig,bones:true)
                precondition(f.face.x >= 0 && f.face.x < 32 && f.face.y >= 0 && f.face.y < 16)
                precondition(f.anchors.bones.flatMap { $0 }.allSatisfy { canvas.contains(CGPoint(x:CGFloat($0.x),y:CGFloat($0.y))) })
                for (k,m) in f.palette.enumerated() {
                    let p = m.transpose
                    let rotation = simd_float3x3(p.columns.0,p.columns.1,p.columns.2)
                    precondition(abs(simd_determinant(rotation) - 1) < 0.0001, "Non-rigid joint")
                    let parent = r.rig.joints[k].parent
                    if parent >= 0 {
                        let pivot = SIMD4(r.rig.joints[k].pivot,1)
                        precondition(simd_distance(p * pivot, f.palette[parent].transpose * pivot) < 0.0001, "Broken hierarchy")
                    }
                }
            }
            i += 1
        }
        let f = Follower()
        f.characterID = 114
        f.emuVoice = .fixed(VoiceBook.defaultTake)
        var mouse = MouseSample(p:CGPoint(x:500,y:350))
        f.jump(to:mouse.p)
        func tick(_ count: Int = 1) {
            for _ in 0..<count { f.step(1/60, mouse); mouse.leftClicks = 0 }
        }
        tick(120)
        mouse.left = true; mouse.leftClicks = 1; tick()
        precondition(f.anim.act == .leftPaw && f.cue == .leftPaw)
        mouse.left = false; tick(3)
        mouse.left = true; mouse.leftClicks = 1; tick()
        precondition(f.anim.act == .meow && f.cue == .meow)
        mouse.p.x += 12; tick()
        precondition(f.anim.act == .drag)
        mouse.left = false; tick(480)
        precondition(f.anim.act == .sit)
        tick(2400)
        precondition(f.anim.act == .sleep)
        let frontal = Animator(); frontal.heading = -.pi/2
        let pose = EmuMotion().frame(frontal,r.rig)
        var variants = Set<Data>()
        for e in EmuExpression.allCases {
            var s = Style.emu; s.expression = e
            let raw = try JSONEncoder().encode(s)
            let decoded = try JSONDecoder().decode(Style.self,from:raw)
            precondition(decoded == s)
            let img = r.image(pose,s,crop:canvas,scale:1,shadow:0)
            let bytes = img.dataProvider!.data! as Data
            let opaque = stride(from:3,to:bytes.count,by:4).filter { bytes[$0] > 127 }
            precondition((2850...6000).contains(opaque.count), "Unexpected coverage: \(opaque.count)")
            precondition(opaque.allSatisfy { $0/4%240 > 64 && $0/4%240 < 176 && $0/960 > 40 && $0/960 < 180 })
            variants.insert(bytes)
        }
        precondition(variants.count == EmuExpression.allCases.count, "Identical expressions")
        for sign in [CGFloat(-1), CGFloat(1)] {
            let walker = Follower()
            walker.characterID = 114
            walker.emuVoice = .fixed(VoiceBook.defaultTake)
            walker.jump(to:.zero)
            for j in 0..<120 {
                walker.step(1/60,MouseSample(p:CGPoint(x:CGFloat(j)*sign*2,y:0)))
            }
            precondition(walker.anim.act == .walk && CGFloat(cos(walker.anim.heading)) * sign > 0.8)
            precondition(sin(walker.anim.heading) < -0.2)
        }
        let probe = Animator()
        probe.play(.walk)
        probe.seek(0.18)
        let walk = EmuMotion().frame(probe,r.rig)
        let feet = [EmuRig.rightHip+2, EmuRig.leftHip+2].map { walk.palette[$0].transpose * SIMD4(r.rig.joints[$0].pivot,1) }
        precondition(feet[1].z - feet[0].z > 0.06, "Foot tracks out of phase")
        try checkVoice(r.rig)
        try checkCastVoices()
        print("PASS: \(i) views, \(i*65) skeleton samples, \(variants.count) expressions, click, double-click, drag, sit, sleep")
    }

    private static func checkCastVoices() throws {
        let lines = VoiceBook.lines
        precondition(lines.count == 1573 && lines.filter { $0.motion == nil }.count == 1569)
        let solos = SekaiCharacter.all.flatMap { VoiceBook.solos($0.id) }
        precondition(solos.count == 124 && Set(solos.map(\.file)).count == 124)
        precondition(VoiceBook.partners(121).isEmpty && EmuVoiceMode(saved:"duet-114-1", for:121) == nil)
        let pairs = lines.filter(\.paired)
        precondition(pairs.count == 1449 && Set(pairs.map { $0.number * 1000 + $0.partner }).count == 414)
        precondition(Set(pairs.map(\.number)).count == 30)
        for line in lines {
            try autoreleasepool {
                let mode: EmuVoiceMode = line.paired ? .duet(line.partner, line.key) : .fixed(line)
                precondition(EmuVoiceMode(saved: mode.rawValue, for: line.number) == mode)
                precondition(mode.pick(for:line.number) == line)
                guard let url = Sounds.voiceFile(line.file) else { preconditionFailure("missing \(line.file)") }
                let audio = try AVAudioPlayer(contentsOf:url)
                let delta = abs(audio.duration - Double(line.duration))
                precondition(audio.numberOfChannels == 1 && audio.format.sampleRate == 44100)
                // An AAC container can include the last, partly filled 1024-sample packet.
                precondition(delta < (line.paired ? 1024.0 / 44100 : 0.0001), "\(line.file) delta \(delta)")
                precondition(line.speaking(line.number, at:line.leadEnd/2))
                if let track = line.motion {
                    precondition(line.number == CharacterPack.featured && track.tiles.contains(3))
                    precondition(line.lift((track.start + line.duration) / 2) > 0)
                } else {
                    precondition(line.mouth.allSatisfy { [2,3,5,6,7].contains($0) } && line.mouth.contains(3))
                    precondition(line.lift(line.leadEnd*0.25) > 0)
                }
                if line.paired {
                    let answer = (line.guestStart + line.duration) / 2
                    precondition(!line.speaking(line.number, at:answer) && line.speaking(line.partner, at:answer))
                    precondition(!line.speaking(line.partner, at:line.leadEnd/2))
                    precondition(!line.speaking(line.number, at:line.leadEnd+0.05) && !line.speaking(line.partner, at:line.leadEnd+0.05))
                    let random = EmuVoiceMode.duet(line.partner, nil).pick(for:line.number)
                    precondition(random.number == line.number && random.partner == line.partner)
                }
            }
        }
        print("PASS: 124 solo recordings, 1449 conversations, 414 directed pairs, duration and speaker boundaries")
    }

    private static func checkVoice(_ rig: EmuRig) throws {
        let previous = Lang.now?.id ?? ""
        defer { Lang.use(previous) }
        Lang.use("zh-Hans")
        precondition(Style.emu.says == CharacterPack.active.manifest.cheer["zh-Hans"] && Style.emu.moveLabel(.meow) == Style.emu.says)
        var mine = Style.emu
        mine.word = "早安！"
        precondition(mine.says == "早安！")
        Lang.use("ja")
        precondition(Style.emu.says == CharacterPack.active.manifest.cheer["ja"])
        precondition(Sounds.name(.meow, .picture) == "voice-picture")
        precondition(Bundle.main.url(forResource:"voice-emu", withExtension:"wav", subdirectory:"Sounds") == nil)
        precondition(Set(VoiceBook.featured.map(\.file)).count == 4)
        for voice in VoiceBook.featured {
            let file = Sounds.voiceFile(voice.file)!
            let audio = try AVAudioPlayer(contentsOf:file)
            precondition(abs(audio.duration - Double(voice.duration)) < 0.0001 && audio.numberOfChannels == 1)
            let player = Follower()
            player.characterID = 114
            player.emuVoice = .fixed(voice)
            player.jump(to:.zero)
            player.step(1/60, MouseSample(leftClicks:2))
            precondition(player.cue == .meow && player.anim.emuVoice == voice)
            let motion = EmuMotion()
            var peak: Float = 0
            let count = Int(ceil(audio.duration * 60))
            for frame in 1...count {
                precondition(player.anim.act == .meow && player.anim.finished == (frame == count))
                let pose = motion.frame(player.anim,rig)
                precondition((0..<16).contains(pose.face.y))
                peak = max(peak, pose.lift)
                player.step(1/60, MouseSample())
                precondition(player.cue == nil)
            }
            precondition(player.anim.act != .meow && peak > 0.05)
        }
        let f = Follower()
        f.characterID = 114
        f.emuVoice = .fixed(VoiceBook.defaultTake)
        f.jump(to: .zero)
        func send(_ m: MouseSample = MouseSample()) { f.step(1/60, m) }
        send(MouseSample(volume:0.7))
        precondition(f.cue == nil && f.anim.act != .meow)
        send(MouseSample(leftClicks:1))
        send(MouseSample(rightClicks:1))
        send(MouseSample(leftClicks:1))
        precondition(f.cue == .leftPaw)
        send(MouseSample(p:CGPoint(x:20,y:0),leftClicks:1))
        precondition(f.cue == .leftPaw)
        for _ in 0...Int(60 * NSEvent.doubleClickInterval) { send() }
        send(MouseSample(p:CGPoint(x:20,y:0),leftClicks:1))
        precondition(f.cue == .leftPaw)
        send(MouseSample(leftClicks:2))
        precondition(f.cue == .meow)
        let motion = EmuMotion()
        var mouths = [Float]()
        for _ in 0..<72 {
            send()
            precondition(f.cue == nil && f.anim.act == .meow)
            let v = motion.frame(f.anim,rig).face
            if mouths.last != v.y { mouths.append(v.y) }
        }
        precondition(mouths == [6,7,5,7,2,3,14,5] && abs(f.anim.heading + .pi/2) < 0.03)
        print("PASS: Featured audio, timing, localized speech, click filtering, single cue, front-facing cheer")
    }
}
#endif
