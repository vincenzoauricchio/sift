import Foundation
import Observation

/// Finds the plugins in the user's plugin folder.
@Observable
final class PluginLibrary {
    static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/sift/plugins")

    private(set) var commands: [PluginCommand] = []
    private(set) var widgets: [PluginCommand] = []
    private(set) var plugins: [InstalledPlugin] = []
    /// The ids of the widgets the user has turned on.
    var shownWidgets = PluginWidgetSetting.shown {
        didSet { PluginWidgetSetting.shown = shownWidgets }
    }

    /// Reads the folder again. Finds nothing while plugins are off.
    func reload() {
        commands = []
        widgets = []
        plugins = []
        guard PluginSetting.isOn else { return }
        for folder in Self.pluginFolders() {
            let manifest = Result {
                try PluginManifest.read(Data(contentsOf: folder.appendingPathComponent("plugin.json")), in: folder)
            }
            plugins.append(Self.makePlugin(of: manifest, in: folder))
            if let manifest = try? manifest.get() {
                commands += Self.makeCommands(manifest.commands, kind: "plugin", of: manifest, in: folder)
                widgets += Self.makeCommands(manifest.widgets ?? [], kind: "widget", of: manifest, in: folder)
            }
        }
    }

    /// The command with this id in the plugin that `other` belongs to.
    func command(_ id: String, besides other: PluginCommand) throws -> PluginCommand {
        guard let command = commands.first(where: { $0.id == "plugin:\(other.pluginID)/\(id)" }) else {
            throw PluginError("This plugin has no command “\(id)”.")
        }
        return command
    }

    /// Otherwise a new plugin in a folder with the same name could run its
    /// widgets without being asked.
    func turnOffWidgets(of pluginID: String) {
        shownWidgets = shownWidgets.filter { !$0.hasPrefix("widget:\(pluginID)/") }
    }

    static func createFolder() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private static func pluginFolders() -> [URL] {
        // Missing until the user adds the first plugin.
        let contents = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
        )
        return (contents ?? [])
            .filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent("plugin.json").path) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func makePlugin(of manifest: Result<PluginManifest, Error>, in folder: URL) -> InstalledPlugin {
        let hasRepository = PluginRepository.exists(in: folder)
        switch manifest {
        case .success(let manifest):
            return InstalledPlugin(
                folder: folder, name: manifest.name, commandNames: manifest.commands.map(\.name),
                problem: manifest.imageProblem, hasRepository: hasRepository
            )
        case .failure(let error):
            return InstalledPlugin(
                folder: folder, name: folder.lastPathComponent, commandNames: [],
                problem: PluginDecoding.explain(error), hasRepository: hasRepository
            )
        }
    }

    private static func makeCommands(
        _ commands: [PluginManifest.Command], kind: String, of manifest: PluginManifest, in folder: URL
    ) -> [PluginCommand] {
        commands.map { command in
            PluginCommand(
                id: "\(kind):\(folder.lastPathComponent)/\(command.id)",
                name: command.name,
                pluginName: manifest.name,
                symbol: command.symbol ?? "puzzlepiece.extension",
                image: manifest.image?.image,
                folder: folder,
                run: command.run
            )
        }
    }
}
