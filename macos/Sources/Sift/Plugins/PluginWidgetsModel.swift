import AppKit
import Observation

/// The widgets above the favorites, and what the user does with them.
@Observable
final class PluginWidgetsModel {
    enum State {
        /// The user sees them. Only then does anything run.
        case visible
        /// The search is closed. They stay in place, so that it opens fast.
        case paused
        /// The search shows something else.
        case hidden
    }

    private(set) var state = State.hidden
    private(set) var overlay: PluginModel.Overlay?
    private(set) var message: PluginMessage?
    private var widgets: [PluginWidgetModel] = []
    private var selectedID: String?

    @ObservationIgnored var onLayoutChanged: () -> Void = {}
    /// Called when the user is done here.
    @ObservationIgnored var onFinish: () -> Void = {}
    @ObservationIgnored var onCommand: (PluginCommand) -> Void = { _ in }
    @ObservationIgnored private let library: PluginLibrary

    init(library: PluginLibrary) {
        self.library = library
    }

    /// Those with something to show.
    var shown: [PluginWidgetModel] {
        state == .hidden ? [] : widgets.filter { $0.content != nil }
    }

    var selected: PluginWidgetModel? {
        shown.first { $0.id == selectedID }
    }

    func change(to newState: State) {
        guard newState != state else { return }
        state = newState
        selectedID = nil
        overlay = nil
        message = nil
        if state == .visible {
            update()
            widgets.forEach { $0.start() }
        } else {
            widgets.forEach { $0.stop() }
        }
    }

    func select(_ widget: PluginWidgetModel?) {
        selectedID = widget?.id
    }

    func moveSelection(by offset: Int) {
        guard let index = shown.firstIndex(where: { $0.id == selectedID }) else { return }
        selectedID = shown[(index + offset + shown.count) % shown.count].id
    }

    func toggleActions() {
        if overlay == nil, let actions = selected?.actions.returnFirst, !actions.isEmpty {
            overlay = .actions(actions, selection: 0)
        } else {
            overlay = nil
        }
        onLayoutChanged()
    }

    func moveActionSelection(by offset: Int) {
        guard case .actions(let actions, let selection) = overlay else { return }
        overlay = .actions(actions, selection: (selection + offset + actions.count) % actions.count)
    }

    func dismissOverlay() {
        overlay = nil
        onLayoutChanged()
    }

    /// Does what Return means while something covers the search.
    func acceptOverlay() {
        switch overlay {
        case .actions(let actions, let selection): perform(actions[selection])
        case .confirmation(let action): carryOut(action)
        case nil: break
        }
    }

    /// Those in the menu while it is open.
    var currentActions: [PluginAction] {
        if case .actions(let actions, _) = overlay { return actions }
        return selected?.actions.returnFirst ?? []
    }

    /// Without any action, tries again to get something to show.
    func perform(at index: Int) {
        let actions = currentActions
        if actions.indices.contains(index) {
            perform(actions[index])
        } else if actions.isEmpty {
            selected?.load()
        }
    }

    /// For the selected widget.
    func perform(_ action: PluginAction) {
        if action.confirm != nil {
            overlay = .confirmation(action)
            onLayoutChanged()
        } else {
            carryOut(action)
        }
    }

    private func carryOut(_ action: PluginAction) {
        dismissOverlay()
        message = nil
        switch action.effect {
        case .open(let url):
            guard NSWorkspace.shared.open(url) else {
                message = PluginMessage(text: "Nothing can open \(url.absoluteString)", style: .failure)
                return
            }
            onFinish()
        case .copy(let copy):
            NSPasteboard.general.replaceContents(with: copy.text, html: copy.html)
            onFinish()
        case .run(let arguments):
            let hasStarted = selected?.run(arguments) { [weak self] in self?.accept($0) }
            if hasStarted != true { NSSound.beep() }
        case .command(let id):
            guard let widget = selected?.command else { return }
            do {
                onCommand(try library.command(id, besides: widget))
                onFinish()
            } catch {
                message = PluginMessage(text: error.localizedDescription, style: .failure)
            }
        case .unknown:
            message = .unknown(action)
        }
    }

    private func accept(_ result: Result<PluginResponse, Error>) {
        switch result {
        case .success(let response):
            if let copy = response.copy { NSPasteboard.general.replaceContents(with: copy.text, html: copy.html) }
            if state == .visible { message = response.message }
        case .failure(let error):
            if state == .visible { message = PluginMessage(text: error.localizedDescription, style: .failure) }
        }
    }

    /// Keeps those that are still there, with what they showed last.
    private func update() {
        let turnedOn = library.shownWidgets
        let commands = library.widgets.filter { turnedOn.contains($0.id) }.prefix(PluginWidgetSetting.maxCount)
        guard widgets.map(\.command) != Array(commands) else { return }
        widgets = commands.map { command in
            if let widget = widgets.first(where: { $0.command == command }) { return widget }
            let widget = PluginWidgetModel(command: command)
            widget.onChanged = { [weak self] in self?.onLayoutChanged() }
            return widget
        }
    }
}
