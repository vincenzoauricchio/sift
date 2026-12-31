import AppKit
import Observation

/// Moves through the pages of a plugin and carries out its actions.
@Observable
final class PluginModel {
    /// What covers the page and takes the keys.
    enum Overlay {
        /// Keeps the actions, because the list below may change meanwhile.
        case actions([PluginAction], selection: Int)
        case confirmation(PluginAction)
    }

    private(set) var pages: [PluginPage] = []
    private(set) var overlay: Overlay?
    private(set) var message: PluginMessage?
    /// Title of the action that is running.
    private(set) var runningTitle: String?

    /// Called when there is nothing left to do here.
    @ObservationIgnored var onFinish: () -> Void = {}
    @ObservationIgnored private let library: PluginLibrary
    /// What commands showed last, so that they open without waiting.
    @ObservationIgnored private var lastContents: [PluginCall: PluginContent] = [:]

    init(library: PluginLibrary) {
        self.library = library
    }

    var page: PluginPage? { pages.last }

    func open(_ command: PluginCommand) {
        // Otherwise there may be news from an action that outlived its page.
        if !pages.isEmpty { close() }
        openPage(of: command)
    }

    private func openPage(of command: PluginCommand) {
        let call = PluginCall(command: command)
        push(PluginPage(call: call, content: lastContents[call]))
        page?.load()
    }

    /// Lets a running action finish, because it may be halfway through.
    func close() {
        pages.forEach { $0.stop() }
        pages = []
        overlay = nil
        message = nil
    }

    /// Returns false on the first page.
    func goBack() -> Bool {
        guard pages.count > 1 else { return false }
        pages.removeLast().stop()
        message = nil
        page?.load()
        return true
    }

    func reload() {
        // Would discard what the user entered.
        if case .form = page?.content { return }
        page?.load()
    }

    func toggleActions() {
        if overlay == nil, let actions = page?.actions, !actions.isEmpty {
            overlay = .actions(actions, selection: 0)
        } else {
            overlay = nil
        }
    }

    func moveActionSelection(by offset: Int) {
        guard case .actions(let actions, let selection) = overlay else { return }
        overlay = .actions(actions, selection: (selection + offset + actions.count) % actions.count)
    }

    func dismissOverlay() {
        overlay = nil
    }

    /// Does what Return means while something covers the page.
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
        return page?.actions ?? []
    }

    func perform(at index: Int) {
        let actions = currentActions
        guard actions.indices.contains(index) else { return }
        perform(actions[index])
    }

    func perform(_ action: PluginAction) {
        if action.confirm != nil {
            overlay = .confirmation(action)
        } else {
            carryOut(action)
        }
    }

    func submit() {
        guard case .form(let model) = page?.content, let command = page?.call.command else { return }
        let call = PluginCall(command: command, arguments: model.form.submit.run, values: model.entered)
        run(call, title: model.form.submit.title) { [weak self] response in
            guard response.message?.style != .failure else { return }
            self?.leaveForm()
            self?.follow(response, from: call, canReload: false)
        }
    }

    private func carryOut(_ action: PluginAction) {
        overlay = nil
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
            guard let command = page?.call.command else { return }
            let call = PluginCall(command: command, arguments: arguments)
            run(call, title: action.title) { [weak self] in
                self?.follow($0, from: call, canReload: action.confirm == nil)
            }
        case .command(let id):
            guard let current = page?.call.command else { return }
            message = nil
            do {
                openPage(of: try library.command(id, besides: current))
            } catch {
                message = PluginMessage(text: error.localizedDescription, style: .failure)
            }
        case .unknown:
            message = .unknown(action)
        }
    }

    /// One at a time, so that nothing is merged or started twice.
    private func run(_ call: PluginCall, title: String, onSuccess: @escaping (PluginResponse) -> Void) {
        guard runningTitle == nil else {
            NSSound.beep()
            return
        }
        runningTitle = title
        message = nil
        let origin = page
        _ = call.start { [weak self] result in
            guard let self else { return }
            runningTitle = nil
            switch result {
            case .success(let response):
                accept(response)
                // The user may have moved on.
                if page === origin { onSuccess(response) }
            case .failure(let error):
                message = PluginMessage(text: error.localizedDescription, style: .failure)
            }
        }
    }

    /// Shows the new page, or what changed on the current one. What the user
    /// submitted or confirmed must not run again just to reload its page.
    private func follow(_ response: PluginResponse, from call: PluginCall, canReload: Bool) {
        if let view = response.view {
            push(PluginPage(call: call, content: view, canReload: canReload))
            page?.resume()
        } else if response.copy == nil {
            page?.load()
        }
    }

    /// The first page stays, and shows what the command has to say now.
    private func leaveForm() {
        if pages.count > 1 { pages.removeLast() }
    }

    private func accept(_ response: PluginResponse) {
        if let newMessage = response.message { message = newMessage }
        if let copy = response.copy {
            NSPasteboard.general.replaceContents(with: copy.text, html: copy.html)
        }
    }

    private func push(_ newPage: PluginPage) {
        page?.stop()
        newPage.onResponse = { [weak self, call = newPage.call] response in
            self?.accept(response)
            if call.arguments.isEmpty, case .list = response.view { self?.lastContents[call] = response.view }
        }
        pages.append(newPage)
    }
}
