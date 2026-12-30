#if EMU
import AppKit

/// Numeric IDs persist across translations, edits, and copies.
struct SekaiCharacter: Identifiable, Hashable, Decodable {
    let id: Int
    let chinese, japanese, english, color: String
    let groups: [String:String]
    let unitSearchNames: [String]
    let preferredPartner: Int?
    let portraitSide, portraitTop: CGFloat?
    let fur, fur2, accent: String?
    var name: String {
        switch Lang.now?.code {
        case "zh-Hans", "zh-CN": return chinese
        case "ja": return japanese
        default: return english
        }
    }
    var group: String { CharacterPack.localized(groups)! }
    static let all = CharacterPack.active.manifest.characters
    private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    static func named(_ id: Int) -> Self {
        guard let c = byID[id] else { preconditionFailure("Unknown pack character \(id)") }
        return c
    }

    var style: Style { Style.sekai(self) }
    var directory: URL { CharacterPack.active.root.appendingPathComponent("Models/\(id)", isDirectory: true) }

    // Build the picker from the same GPU-rendered models as the cursor. No
    // high-resolution texture atlas is loaded just to show the grid of faces.
    private static var images: [URL:NSImage] = [:]
    private func icon(_ name: String) -> NSImage {
        let path = directory.appendingPathComponent(name + ".png")
        if let cached = Self.images[path] { return cached }
        guard let image = NSImage(contentsOf: path) else { preconditionFailure("Missing portrait: \(path)") }
        Self.images[path] = image
        return image
    }
    var portrait: NSImage { icon("portrait") }
    static func thumbnail(for s: Style) -> NSImage? {
        guard s.isEmu else { return nil }
        let c = named(s.characterID), base = c.style
        guard s.expression == nil && s.outline == base.outline && s.outlineWidth == base.outlineWidth else { return nil }
        return c.icon("thumb")
    }

}
#endif
