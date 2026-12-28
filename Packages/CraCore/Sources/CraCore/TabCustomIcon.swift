import Foundation

/// A tab's own icon from Change Icon… (GitHub #640). Arc 1.17x opens the same Emoji | Icon picker over a
/// favorite (and a tab's row) as over a space (checked live 20 Nov 2026, offline Arc, a favorite's menu).
/// Cra keeps its picture choice in that picker too. Whatever is picked is drawn into a picture kept in the
/// favicon cache under a key of its own (`TabData.customIconKey`), so every place that shows a tab's icon
/// shows it.
public enum TabCustomIcon {
    /// The cache keys' prefixes: an emoji, a symbol, a picture (and an older custom icon).
    public static let emojiPrefix = "custom-emoji-"
    public static let symbolPrefix = "custom-symbol-"
    public static let imagePrefix = "custom-"

    /// Whether a custom icon turns light on a dark space, as a site's dark glyph does: only a picked
    /// symbol, which is drawn in black. An emoji and a picture keep their own colours.
    public static func followsTheme(key: String) -> Bool { key.hasPrefix(symbolPrefix) }

    /// What a new key for `icon` starts with, a fresh UUID after it: its kind, then the emoji or the symbol's name, so
    /// Change Icon… can open on what was picked ("custom-symbol-star.fill-<uuid>"). nil for Remove.
    public static func keyStart(for icon: SpaceIcon) -> String? {
        switch icon {
        case .emoji(let emoji): "\(emojiPrefix)\(emoji)-"
        case .symbol(let name): "\(symbolPrefix)\(name)-"
        case .image, .none: keyPrefix(for: icon)
        }
    }

    /// The emoji or symbol a key was made for (`keyStart`). `.none` for a picture, and for a key from before keys said it.
    public static func pick(of key: String) -> SpaceIcon {
        guard let prefix = [emojiPrefix, symbolPrefix].first(where: { key.hasPrefix($0) }),
              UUID(uuidString: String(key.suffix(36))) != nil else { return .none }
        let name = key.dropFirst(prefix.count).dropLast(36)
        guard name.count > 1, name.hasSuffix("-") else { return .none }
        return prefix == emojiPrefix ? .emoji(String(name.dropLast())) : .symbol(String(name.dropLast()))
    }

    /// Whether `key` is a picture's the user chose, neither an emoji's nor a symbol's.
    public static func isPicture(key: String) -> Bool {
        key.hasPrefix(imagePrefix) && !key.hasPrefix(emojiPrefix) && !key.hasPrefix(symbolPrefix)
    }

    /// A new key of the same kind and pick as `key`, for a copy of its picture: a group's Duplicate gives its copy a
    /// picture of its own (TabGroupEdits.Duplicate.icons), so a later pick on either one throws away only its own.
    public static func copyKey(of key: String) -> String {
        let start = keyStart(for: pick(of: key)) ?? [emojiPrefix, symbolPrefix].first { key.hasPrefix($0) } ?? imagePrefix
        return start + UUID().uuidString.lowercased()
    }
}
