#if EMU
import AppKit
import ImageIO
import AVFoundation

struct PackError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Resolve a single local directory before any styles, settings or audio are loaded.
/// The same binary and bundle can be used with different packs across launches.
struct CharacterPack {
    struct Manifest: Decodable {
        let format, featured: Int
        let characters: [SekaiCharacter]
        let cheer: [String:String]
        let shortcut, reactions: [String:String]?
    }
    let root: URL
    let manifest: Manifest
    let lines: [VoiceLine]
    private(set) static var active: Self!
    static var featured: Int { active.manifest.featured }

    static func localized(_ texts: [String:String]) -> String? {
        let code = Lang.now?.code ?? "en"
        return texts[code == "zh-CN" ? "zh-Hans" : code] ?? texts["en"]
    }

    static func load(_ args: [String]) throws {
        let env = ProcessInfo.processInfo.environment
        let preferred = Store.folder.appendingPathComponent("Packs/active.cursorpack", isDirectory: true)
        let key = "characterPackDirectory"
        let defaults = UserDefaults.standard
        let saved = env["CATCURSOR_DIR"] == nil ? defaults.url(forKey: key) : nil
        if env["CATCURSOR_PACK"] == "" { throw PackError("CATCURSOR_PACK cannot be empty.") }
        let explicit = env["CATCURSOR_PACK"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        let root = explicit ?? saved ?? preferred
        let choose = args.contains("--choose-pack")
        let interactive = args.dropFirst().allSatisfy { $0.hasPrefix("-psn_") }
        if choose || (interactive && explicit == nil && !FileManager.default.fileExists(atPath: root.path)) {
            let app = NSApplication.shared
            app.setActivationPolicy(.regular)
            app.activate(ignoringOtherApps: true)
            let dialog = NSOpenPanel()
            dialog.title = "Choose a local character pack"
            dialog.message = "Select the folder containing pack.json, Models and Voices. Its files stay in place."
            dialog.canChooseDirectories = true
            dialog.canChooseFiles = false
            dialog.treatsFilePackagesAsDirectories = true
            guard dialog.runModal() == .OK, let url = dialog.url else { exit(0) }
            active = try Self(root: url)
            if env["CATCURSOR_DIR"] == nil { defaults.set(url, forKey: key) }
        } else {
            active = try Self(root: root)
        }
    }

    private init(root: URL) throws {
        self.root = root.standardizedFileURL.resolvingSymlinksInPath()
        let json = JSONDecoder()
        let metadata = self.root.appendingPathComponent("pack.json")
        guard FileManager.default.fileExists(atPath: metadata.path) else {
            throw PackError("Missing \(metadata.path). Choose a pack with --choose-pack or set CATCURSOR_PACK.")
        }
        manifest = try json.decode(Manifest.self, from: Self.read(metadata, limit: 1_000_000))
        let cast = manifest.characters, ids = Set(cast.map(\.id))
        guard manifest.format == 1, (1...256).contains(cast.count), ids.count == cast.count,
              ids.contains(manifest.featured), manifest.cheer["en"]?.isEmpty == false else {
            throw PackError("Invalid pack format, featured character, cheer or duplicate character IDs.")
        }
        for name in ["Models", "Voices"] + cast.map({ "Models/\($0.id)" }) {
            let dir = self.root.appendingPathComponent(name, isDirectory: true)
            let info = try dir.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard info.isDirectory == true, info.isSymbolicLink == false else {
                throw PackError("Expected a local directory at \(dir.path).")
            }
        }
        lines = try json.decode([VoiceLine].self, from: Self.read(
            self.root.appendingPathComponent("Voices/voices.json"), limit: 32_000_000))
        guard Set(lines).count == lines.count else { throw PackError("Duplicate voice keys.") }
        var solos = Set<Int>()
        for line in lines {
            try line.validate(ids)
            if !line.paired { solos.insert(line.number) }
            _ = try Self.fileSize(self.root.appendingPathComponent("Voices/" + line.filename), limit: 64_000_000)
        }
        guard ids == solos else { throw PackError("Each character needs at least one solo recording.") }
        for c in cast {
            guard (1...999999).contains(c.id), !c.english.isEmpty, !c.chinese.isEmpty, !c.japanese.isEmpty,
                  c.groups["en"]?.isEmpty == false, (1...220).contains(c.portraitSide ?? 72),
                  (1...220).contains(c.portraitTop ?? 168),
                  [c.color, c.fur, c.fur2, c.accent].compactMap({ $0 }).allSatisfy({
                      $0.wholeMatch(of: #/[0-9a-fA-F]{6}/#) != nil
                  }) else {
                throw PackError("Invalid character metadata for \(c.id).")
            }
            if let p = c.preferredPartner, !lines.contains(where: { $0.number == c.id && $0.partner == p && $0.paired }) {
                throw PackError("Character \(c.id) has no duet with preferred partner \(p).")
            }
            let dir = self.root.appendingPathComponent("Models/\(c.id)", isDirectory: true)
            _ = try EmuRig.load(dir, number: c.id)
            for name in ["body", "eye", "mouth", "eye_mask", "portrait", "thumb"] {
                let url = dir.appendingPathComponent(name + ".png")
                _ = try Self.fileSize(url, limit: 32_000_000)
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString:Any],
                      let w = props[kCGImagePropertyPixelWidth] as? Int, (1...4096).contains(w),
                      let h = props[kCGImagePropertyPixelHeight] as? Int, (1...4096).contains(h) else {
                    throw PackError("Invalid or oversized image at \(url.path).")
                }
            }
        }
    }

    /// Optional deeper check for pack authors. Normal launch only indexes the voices.
    func checkAudio() throws {
        for line in lines {
            try autoreleasepool {
                let url = root.appendingPathComponent("Voices/" + line.filename)
                let player: AVAudioPlayer
                do { player = try AVAudioPlayer(contentsOf: url) }
                catch { throw PackError("Cannot read \(line.filename): \(error.localizedDescription)") }
                let tolerance = line.paired ? 1024.0 / 44100 : 0.0001
                guard player.numberOfChannels == 1, player.format.sampleRate == 44100,
                      abs(player.duration - Double(line.frames) / 44100) < tolerance else {
                    throw PackError("Audio format or duration mismatch in \(line.filename).")
                }
            }
        }
    }

    static func fileSize(_ url: URL, limit: Int) throws -> Int {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey])
        guard info.isRegularFile == true, info.isSymbolicLink == false,
              let size = info.fileSize, (1...limit).contains(size) else {
            throw PackError("Missing, empty or oversized pack file at \(url.path).")
        }
        return size
    }
    static func read(_ url: URL, limit: Int) throws -> Data {
        _ = try fileSize(url, limit: limit)
        return try Data(contentsOf: url)
    }
}
#endif
