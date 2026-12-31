import AppKit

/// Something the user can do with an entry.
struct PluginAction: Decodable {
    enum Effect {
        case open(URL)
        case copy(PluginCopy)
        /// Runs the plugin again with these arguments.
        case run([String])
        /// Opens the command of the same plugin with this id.
        case command(String)
        /// Something that only newer versions of Sift can do. The action keeps
        /// its place, because without it Return would run the next one.
        case unknown
    }

    let title: String
    /// Name of an SF Symbol. Makes it a button.
    let icon: String?
    /// Whether Return runs it, wherever its button is.
    let isDefault: Bool
    let shortcut: PluginShortcut?
    /// Asked before the action runs.
    let confirm: String?
    let effect: Effect

    private enum CodingKeys: String, CodingKey {
        case title, icon, shortcut, confirm, command, open, copy, run
        case isDefault = "default"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decode(String.self, forKey: .title)
        icon = try container.decodeIfPresent(String.self, forKey: .icon)
        isDefault = try container.decodeIfPresent(Bool.self, forKey: .isDefault) ?? false
        shortcut = try container.decodeIfPresent(PluginShortcut.self, forKey: .shortcut)
        confirm = try container.decodeIfPresent(String.self, forKey: .confirm)
        // First, so that a plugin can add another key for versions of Sift
        // that don't know this one.
        if let id = try container.decodeIfPresent(String.self, forKey: .command) {
            effect = .command(id)
        } else if let url = try container.decodeIfPresent(URL.self, forKey: .open) {
            effect = .open(url)
        } else if let copy = try container.decodeIfPresent(PluginCopy.self, forKey: .copy) {
            effect = .copy(copy)
        } else if let arguments = try container.decodeIfPresent([String].self, forKey: .run) {
            effect = .run(arguments)
        } else {
            effect = .unknown
        }
    }
}

extension PluginMessage {
    static func unknown(_ action: PluginAction) -> PluginMessage {
        PluginMessage(text: "This version of Sift can’t do “\(action.title)”.", style: .failure)
    }
}

extension [PluginAction] {
    /// The one for Return first, then as the plugin ordered them.
    var returnFirst: [PluginAction] {
        guard let index = firstIndex(where: \.isDefault) else { return self }
        return [self[index]] + self[..<index] + self[(index + 1)...]
    }

    /// In the plugin's order. If there are too many, the one for Return stays.
    func buttons(atMost limit: Int) -> [PluginAction] {
        let buttons = filter { $0.icon != nil }
        guard let index = buttons.firstIndex(where: \.isDefault), index >= limit else { return Array(buttons.prefix(limit)) }
        return buttons.prefix(limit - 1) + [buttons[index]]
    }
}

/// Keys such as "cmd+shift+m", or a key that works alone, such as "left".
struct PluginShortcut: Decodable {
    let character: String
    let modifiers: NSEvent.ModifierFlags

    private static let soloKeys: [String: (character: String, label: String)] = [
        "left": ("\u{F702}", "←"), "right": ("\u{F703}", "→"), "space": (" ", "Space"),
    ]

    private static let modifierNames: [String: NSEvent.ModifierFlags] = [
        "cmd": .command, "shift": .shift, "opt": .option, "ctrl": .control,
    ]

    init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        if let key = Self.soloKeys[text.lowercased()] {
            character = key.character
            modifiers = []
            return
        }
        let keys = text.lowercased().split(separator: "+").map(String.init)
        let modifiers = keys.dropLast().compactMap { Self.modifierNames[$0] }
        guard let character = keys.last, character.count == 1, modifiers.count == keys.count - 1, !modifiers.isEmpty else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath, debugDescription: "“\(text)” isn’t a shortcut like “cmd+shift+m” or “left”"
            ))
        }
        self.character = character
        self.modifiers = NSEvent.ModifierFlags(modifiers)
    }

    /// As menus show it, such as "⇧⌘M".
    var label: String {
        if let key = Self.soloKeys.values.first(where: { $0.character == character }) { return key.label }
        let symbols: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return symbols.filter { modifiers.contains($0.0) }.map(\.1).joined() + character.uppercased()
    }
}
