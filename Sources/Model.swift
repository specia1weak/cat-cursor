import AppKit
import Combine
import ServiceManagement

final class Model: ObservableObject {
    /// Tests set CATCURSOR_DIR and get their own settings, so they never touch the real ones.
    private let d = ProcessInfo.processInfo.environment["CATCURSOR_DIR"] == nil ? UserDefaults.standard : UserDefaults(suiteName: (Bundle.main.bundleIdentifier ?? "local.catcursor") + ".test")!
    private let file = Store.folder.appendingPathComponent("styles.json")
    @Published var custom: [Style] = [] { didSet { scheduleSave() } }
    @Published var selected: String { didSet { d.set(selected, forKey: "selected"); changed() } }
    @Published var enabled: Bool { didSet { d.set(enabled, forKey: "enabled"); onToggle?(enabled) } }
    @Published var size: Double { didSet { d.set(size, forKey: "size") } }
    @Published var opacity: Double { didSet { d.set(opacity, forKey: "opacity") } }
    @Published var hidePointer: Bool { didSet { d.set(hidePointer, forKey: "hidePointer") } }
    @Published var showDot: Bool { didSet { d.set(showDot, forKey: "showDot") } }
    @Published var hideTyping: Bool { didSet { d.set(hideTyping, forKey: "hideTyping") } }
    @Published var naps: Bool { didSet { d.set(naps, forKey: "naps") } }
    @Published var sounds: Bool { didSet { d.set(sounds, forKey: "sounds") } }
    #if EMU
    @Published private var solos: [Int: EmuVoiceMode] = [:]
    @Published private var duets: [Int: EmuVoiceMode] = [:]
    @Published private var muted: Set<Int> = []
    private static let characterDefaults = SekaiCharacter.all.map(\.style)
    @Published private var characterStyles: [String: Style]
    private var unavailableCopies = Set<String>()

    private static func soloKey(_ n: Int) -> String { n == CharacterPack.featured ? "emuVoice" : "sekai-\(n)-voice" }
    private static func muteKey(_ n: Int) -> String { n == CharacterPack.featured ? "wonderhoy" : "sekai-\(n)-enabled" }
    private static func duetKey(_ n: Int) -> String { "sekai-\(n)-duet" }
    func soloMode(_ n: Int) -> EmuVoiceMode { solos[n] ?? (n == CharacterPack.featured ? .fixed(VoiceBook.defaultTake) : .random) }
    func lastDuet(_ n: Int) -> EmuVoiceMode? {
        if let active = duets[n] { return active }
        guard let raw = d.string(forKey: Self.duetKey(n) + "-last"),
              let value = EmuVoiceMode(saved: raw, for:n), case .duet = value else { return nil }
        return value
    }
    func mode(_ n: Int) -> EmuVoiceMode { duets[n] ?? soloMode(n) }
    var activeVoice: EmuVoiceMode? {
        let style = current
        return style.isEmu ? mode(style.characterID) : nil
    }
    func chooseVoice(_ value: EmuVoiceMode, for n: Int) {
        precondition(EmuVoiceMode(saved: value.rawValue, for: n) == value, "Invalid voice for character")
        if case .duet = value {
            duets[n] = value
            d.set(value.rawValue, forKey: Self.duetKey(n))
        } else {
            if let previous = duets[n] { d.set(previous.rawValue, forKey: Self.duetKey(n) + "-last") }
            duets[n] = nil
            d.removeObject(forKey: Self.duetKey(n))
            solos[n] = value
            d.set(value.rawValue, forKey: Self.soloKey(n))
        }
    }
    /// Keep the original preference keys for the featured character.
    var emuVoice: EmuVoiceMode {
        get { soloMode(CharacterPack.featured) }
        set { chooseVoice(newValue, for: CharacterPack.featured) }
    }
    #endif
    @Published var soundVolume: Double { didSet { d.set(soundVolume, forKey: "soundVolume") } }
    @Published var language: String { didSet { d.set(language, forKey: "language"); Lang.use(language); onLanguage?() } }     // "" follows the computer
    @Published var look: Look { didSet { d.set(look.rawValue, forKey: "look"); Look.now = look; onLook?() } }
    @Published var toy: Plaything { didSet { d.set(toy.rawValue, forKey: "toy") } }      // what it plays with when left alone
    @Published var loginError: String?
    var onToggle: ((Bool) -> Void)?, onStyle: (() -> Void)?, onLanguage: (() -> Void)?, onLook: (() -> Void)?
    private var saving: DispatchWorkItem?

    #if EMU
    static let appName = "Emu Cursor", shortcut = "E"
    static let initial = Style.emu
    #else
    static let appName = "Cat Cursor", shortcut = "C"
    static let initial = Style.builtins[0]
    #endif

    init() {
        d.register(defaults: ["selected": Self.initial.id, "enabled": true, "size": Style.extras.isEmpty ? 72 : 88, "opacity": 1, "hidePointer": Style.extras.isEmpty, "showDot": true, "hideTyping": true, "naps": true, "sounds": Style.extras.isEmpty, "soundVolume": 0.5])
        selected = d.string(forKey: "selected") ?? Self.initial.id; enabled = d.bool(forKey: "enabled")
        size = d.double(forKey: "size"); opacity = d.double(forKey: "opacity")
        hidePointer = d.bool(forKey: "hidePointer"); showDot = d.bool(forKey: "showDot"); hideTyping = d.bool(forKey: "hideTyping"); naps = d.bool(forKey: "naps")
        sounds = d.bool(forKey: "sounds"); soundVolume = d.double(forKey: "soundVolume")
        #if EMU
        var savedSolo = [Int: EmuVoiceMode](), savedDuets = [Int: EmuVoiceMode](), silent = Set<Int>()
        for c in SekaiCharacter.all {
            let n = c.id
            if let raw = d.string(forKey: Self.soloKey(n)) {
                if let mode = EmuVoiceMode(saved: raw, for: n), !raw.hasPrefix("duet-") { savedSolo[n] = mode }
                else { NSLog("Unrecognized solo recording for %ld: %@", n, raw) }
            }
            if let raw = d.string(forKey: Self.duetKey(n)) {
                if let mode = EmuVoiceMode(saved: raw, for: n), case .duet = mode { savedDuets[n] = mode }
                else { NSLog("Unrecognized duet for %ld: %@", n, raw) }
            }
            if d.object(forKey: Self.muteKey(n)) as? Bool == false { silent.insert(n) }
        }
        solos = savedSolo; duets = savedDuets; muted = silent
        var slots = [String: Style]()
        for preset in Self.characterDefaults {
            slots[preset.id] = preset
            // Preserve the original "emuStyle" key and isolate each character.
            guard let data = d.data(forKey: preset.id + "Style") else { continue }
            do {
                let saved = try JSONDecoder().decode(Style.self, from: data)
                guard saved.id == preset.id, saved.characterID == preset.characterID else { throw CocoaError(.fileReadCorruptFile) }
                slots[preset.id] = saved
            } catch { NSLog("Failed to read saved style %@: %@", preset.id, error.localizedDescription) }
        }
        characterStyles = slots
        #endif
        look = Look(rawValue: d.string(forKey: "look") ?? "") ?? .yarn; toy = Plaything(rawValue: d.string(forKey: "toy") ?? "") ?? .yarn
        language = d.string(forKey: "language") ?? ""; Lang.use(language); Look.now = look
        if let x = try? Data(contentsOf: file) {
            do {
                custom = try JSONDecoder().decode([Style].self, from: x)
                #if EMU
                // A copy from a different roster must survive a save, but its
                // missing model can't be handed to the renderer.
                for s in custom where s.isEmu && slots[s.characterSlot] == nil {
                    NSLog("Unavailable pack character %ld in style %@", s.characterID, s.id)
                    unavailableCopies.insert(s.id)
                }
                if unavailableCopies.contains(selected) { selected = Self.initial.id }
                #endif
            } catch {
                NSLog("Failed to read custom styles: %@", error.localizedDescription)
                try? FileManager.default.copyItem(at: file, to: Store.folder.appendingPathComponent("styles-unreadable-\(Int(Date().timeIntervalSince1970)).json"))
            }
        }
    }
    private var availableCopies: [Style] {
        #if EMU
        if !unavailableCopies.isEmpty { return custom.filter { !unavailableCopies.contains($0.id) } }
        #endif
        return custom
    }
    var gallery: [Style] {
        #if EMU
        // The character picker covers the roster. Keep its active main slot
        // accessible alongside every user copy and the original animal presets.
        let style = current
        let featured = [characterStyles[style.isEmu ? style.characterSlot : Style.emu.id]!]
        #else
        let featured = Style.extras
        #endif
        return featured + Array(availableCopies.reversed()) + Style.standard
    }
    var all: [Style] {
        #if EMU
        return Style.standard + Self.characterDefaults.map { characterStyles[$0.id]! } + availableCopies
        #else
        return Style.builtins + custom
        #endif
    }
    var current: Style {
        #if EMU
        if let style = characterStyles[selected] { return style }
        #endif
        return availableCopies.first { $0.id == selected } ?? Style.builtins.first { $0.id == selected } ?? Style.builtins[0]
    }

    #if EMU
    func selectCharacter(_ character: SekaiCharacter) {
        let id = character.style.id
        if selected != id { selected = id }
    }
    /// A saved copy keeps its identity and name when its appearance is reset.
    var emuDefaults: Style {
        let active = current
        guard active.isEmu else { return Style.emu }
        var style = SekaiCharacter.named(active.characterID).style
        if !active.isBuiltin { style.id = active.id; style.name = active.name }
        return style
    }
    func resetEmuStyle() {
        guard current.isEmu else { return }
        let defaults = emuDefaults
        edit { $0 = defaults }
    }
    #endif

    /// Each MYSEKAI character has one editable slot. Animals still copy on edit.
    func edit(_ change: (inout Style) -> Void) {
        var s = current; let old = s; change(&s)
        guard s != old else { return }
        #if EMU
        if characterStyles[old.id] != nil {
            guard s.id == old.id, s.characterID == old.characterID else {
                NSLog("Refusing to replace character slot %@ with %@", old.id, s.id)
                return
            }
            let key = old.id + "Style"
            if s == emuDefaults { d.removeObject(forKey: key) }
            else {
                do { d.set(try JSONEncoder().encode(s), forKey: key) }
                catch { tell(error.localizedDescription); return }
            }
            characterStyles[old.id] = s
            changed()
            return
        }
        #endif
        if s.isBuiltin { s.id = UUID().uuidString; if s.name == old.name { s.name = L("edit.copyName", ["name": old.title]) }; custom.append(s); selected = s.id }
        else if let i = custom.firstIndex(where: { $0.id == s.id }) { custom[i] = s; changed() }
    }
    func add(_ s: Style) { custom.append(s); selected = s.id }
    func duplicate() { var s = current; s.id = UUID().uuidString; s.name = Model.copyName(current.title); add(s) }
    /// "My Fox", and not "My My Fox" for a copy of a copy.
    static func copyName(_ n: String) -> String {
        let around = L("edit.copyName").components(separatedBy: "{name}"), a = around.first ?? "", b = around.last ?? ""
        return !(a + b).isEmpty && n.hasPrefix(a) && n.hasSuffix(b) && n.count > a.count + b.count ? n : L("edit.copyName", ["name": n])
    }
    func remove(_ s: Style) {
        custom.removeAll { $0.id == s.id }
        guard selected == s.id else { return }
        #if EMU
        if s.isEmu { selected = s.characterSlot; return }
        #endif
        selected = "midnight"
    }

    func choosePicture() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.png, .jpeg, .gif, .webP, .heic, .tiff]; p.message = L("picture.pick")
        guard p.runModal() == .OK, let u = p.url else { return }
        let name = UUID().uuidString + "." + u.pathExtension
        do { try FileManager.default.copyItem(at: u, to: Store.folder.appendingPathComponent(name)); edit { $0.animal = .picture; $0.imageFile = name } }
        catch { NSAlert(error: error).runModal() }
    }

    // ---- languages
    func addLanguage() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.json]; p.message = L("language.pick")
        guard p.runModal() == .OK, let u = p.url else { return }
        do {
            let l = try Lang.add(u), e = Lang.english?.texts ?? [:], total = e.keys.filter { Language.base($0) == $0 }.count
            language = l.id; tell(L("language.added", ["name": l.name, "done": "\(l.texts.keys.filter { e[$0] != nil && Language.base($0) == $0 }.count)", "total": "\(total)"]))
        } catch { tell(L("language.bad", ["reason": (error as? Language.Problem).map { L($0 == .json ? "language.badJson" : "language.badEmpty") } ?? error.localizedDescription])) }
    }
    func createLanguage() {
        let p = NSSavePanel(); p.allowedContentTypes = [.json]; p.nameFieldStringValue = "my-language.json"
        guard p.runModal() == .OK, let u = p.url else { return }
        do { try Lang.template().write(to: u, atomically: true, encoding: .utf8); NSWorkspace.shared.activateFileViewerSelecting([u]); tell(L("language.created")) } catch { NSAlert(error: error).runModal() }
    }
    func removeLanguage() { if let l = Lang.now, l.file != nil { do { try Lang.remove(l); language = "" } catch { NSAlert(error: error).runModal() } } }
    private func tell(_ s: String) { let a = NSAlert(); a.messageText = s; a.runModal() }

    var atLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send(); loginError = nil
            do { if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { loginError = error.localizedDescription }
        }
    }
    // Each character has independent voice preferences. Ordinary effects are shared.
    var voiceEnabled: Bool {
        get {
            #if EMU
            let style = current
            if style.isEmu { return !muted.contains(style.characterID) }
            #endif
            return sounds
        }
        set {
            #if EMU
            let style = current
            if style.isEmu {
                let n = style.characterID
                if newValue { muted.remove(n) }
                else { muted.insert(n); Sounds.shared.cancelVoice() }
                d.set(newValue, forKey: Self.muteKey(n))
                return
            }
            #endif
            sounds = newValue
        }
    }
    func canPlay(_ a: Act) -> Bool { a == .meow ? voiceEnabled : sounds }
    func soundName(_ a: Act, animator: Animator? = nil) -> String? {
        #if EMU
        if a == .meow && current.isEmu {
            let n = current.characterID
            // The animator already picked a take. Only sound-only previews
            // (the volume slider and unmute switch) need a fresh pick here.
            guard let animator else { return mode(n).pick(for: n).file }
            guard let voice = animator.emuVoice, voice.number == n else { preconditionFailure("Voice and character disagree") }
            return voice.file
        }
        #endif
        return Sounds.name(a, current.animal)
    }
    func sound(_ a: Act, animator: Animator? = nil) {
        if canPlay(a), let name = soundName(a, animator: animator) {
            Sounds.shared.play(name, volume: soundVolume, owner: animator.map(ObjectIdentifier.init))
        }
    }
    func actionLabel(_ a: Act) -> String {
        #if EMU
        if a == .meow, case .duet = activeVoice { return L("sekai.duet") }
        #endif
        return current.moveLabel(a)
    }
    private func changed() { onStyle?() }
    private func scheduleSave() {
        saving?.cancel(); let w = DispatchWorkItem { [weak self] in self?.save() }; saving = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }
    func save() {
        do { try JSONEncoder().encode(custom).write(to: file, options: .atomic) }
        catch { NSLog("Failed to save custom styles: %@", error.localizedDescription) }
    }
}
