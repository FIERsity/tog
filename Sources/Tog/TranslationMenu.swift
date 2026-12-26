//
//  TranslationMenu.swift
//  Tog
//

import AppKit
import Combine

@MainActor
final class TranslationMenu: NSObject, NSMenuDelegate, ObservableObject {
    let preferences = EnginePreferences(defaults: .standard)
    private var refresh: Task<Void, Never>?

    func append(to menu: NSMenu) {
        let parent = menu.addItem(withTitle: String(localized: "tog.engine"), action: nil, keyEquivalent: "")
        let options = NSMenu()
        parent.submenu = options
        add(.youdao, to: options)
        if preferences.googleConfigured {
            add(.google, to: options)
        } else {
            let setup = options.addItem(withTitle: TranslationEngine.google.title + "…",
                                        action: #selector(configureGoogle(_:)), keyEquivalent: "")
            setup.target = self
        }
        addMagpie(to: options, comparison: false)
        let comparison = menu.addItem(withTitle: String(localized: "tog.compare"), action: nil, keyEquivalent: "")
        let list = NSMenu()
        list.autoenablesItems = false
        comparison.submenu = list
        comparison.state = preferences.compareByDefault ? .on : .off
        let toggle = list.addItem(withTitle: String(localized: "tog.compare_default"),
                                  action: #selector(toggleDefault), keyEquivalent: "")
        toggle.target = self
        toggle.state = comparison.state
        let selected = preferences.comparison
        toggle.isEnabled = selected.count >= 2
        list.addItem(.separator())
        let hint = list.addItem(withTitle: String(localized: selected.count >= 2 ? "tog.compare_hint" : "tog.compare_min"),
                                action: nil, keyEquivalent: "")
        hint.isEnabled = false
        for engine in selected {
            add(engine, to: list, title: engine.displayName(in: selected), comparison: true)
        }
        if !selected.isEmpty { list.addItem(.separator()) }
        for engine in preferences.choices where !selected.contains(engine) {
            add(engine, to: list, title: engine.displayName(in: preferences.choices), comparison: true)
        }
        addMagpie(to: list, comparison: true)
        if preferences.googleConfigured {
            options.addItem(.separator())
            let manage = options.addItem(withTitle: String(localized: "tog.manage_key"),
                                         action: #selector(configureGoogle(_:)), keyEquivalent: "")
            manage.target = self
        }
    }

    private weak var comparisonModels: NSMenu?

    private func addMagpie(to menu: NSMenu, comparison: Bool) {
        let item = menu.addItem(withTitle: "Magpie AI", action: nil, keyEquivalent: "")
        if !comparison, case .magpie = preferences.current { item.state = .on }
        let models = NSMenu()
        if comparison { comparisonModels = models }
        models.addItem(withTitle: String(localized: "tog.discover"), action: nil, keyEquivalent: "")
        models.delegate = self
        item.submenu = models
    }

    private func add(_ engine: TranslationEngine, to menu: NSMenu, title: String? = nil, comparison: Bool = false) {
        let action = comparison ? #selector(toggleEngine(_:)) : #selector(choose(_:))
        let row = menu.addItem(withTitle: title ?? engine.title, action: action, keyEquivalent: "")
        row.representedObject = engine
        row.target = self
        let checked = comparison ? preferences.comparison.contains(engine) : engine == preferences.current
        row.state = checked ? .on : .off
        if case let .magpie(id) = engine { row.toolTip = id }
    }

    @objc private func toggleDefault() {
        objectWillChange.send()
        preferences.setCompareByDefault(!preferences.compareByDefault)
    }

    @objc private func toggleEngine(_ sender: NSMenuItem) {
        guard let engine = sender.representedObject as? TranslationEngine else { return }
        objectWillChange.send()
        preferences.toggleComparison(engine)
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard let engine = sender.representedObject as? TranslationEngine else { return }
        objectWillChange.send()
        preferences.select(engine)
    }

    @objc private func configureGoogle(_ sender: NSMenuItem) {
        configureGoogle()
    }

    func configureGoogle() {
        defer { objectWillChange.send() }
        let existing = preferences.googleConfigured
        NSApp.activate(ignoringOtherApps: true)
        let dialog = NSAlert()
        dialog.icon = NSImage(systemSymbolName: "key.fill", accessibilityDescription: nil)
        dialog.messageText = String(localized: "tog.google_key")
        dialog.informativeText = String(localized: "tog.key_info")
        let input = KeyField(frame: NSRect(x: 0, y: 0, width: 310, height: 24))
        input.placeholderString = existing ? String(localized: "tog.replace_key") : "API Key"
        input.isAutomaticTextCompletionEnabled = false
        let link = NSTextField(labelWithString: "")
        link.isSelectable = true
        link.allowsEditingTextAttributes = true
        link.attributedStringValue = NSAttributedString(
            string: String(localized: "tog.key_help"),
            attributes: [.link: URL(string: "https://console.cloud.google.com/apis/credentials")!,
                         .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)]
        )
        let fields = NSStackView(views: [input, link])
        fields.orientation = .vertical
        fields.alignment = .leading
        fields.spacing = 8
        input.widthAnchor.constraint(equalToConstant: 310).isActive = true
        fields.frame.size = fields.fittingSize
        dialog.accessoryView = fields
        dialog.window.initialFirstResponder = input
        dialog.addButton(withTitle: existing ? String(localized: "tog.save") : String(localized: "tog.save_use"))
        dialog.addButton(withTitle: String(localized: "tog.cancel"))
        if existing {
            dialog.addButton(withTitle: String(localized: "tog.remove_key")).hasDestructiveAction = true
        }
        defer { input.stringValue = "" }
        while true {
            do {
                switch dialog.runModal() {
                case .alertFirstButtonReturn:
                    try GoogleKey.save(input.stringValue)
                    TranslationCache.shared.removeAll()
                    preferences.setGoogleConfigured(true)
                    if !existing { preferences.select(.google) }
                case .alertThirdButtonReturn:
                    try GoogleKey.remove()
                    TranslationCache.shared.removeAll()
                    preferences.setGoogleConfigured(false)
                default: break
                }
                return
            } catch {
                dialog.informativeText = (error as? GoogleTranslator.Failure) == .missingKey
                    ? String(localized: "tog.key_invalid") : String(localized: "tog.keychain_error")
            }
        }
    }

    // Load the menu catalog on demand. Settings keeps its own refreshable catalog.
    func menuWillOpen(_ menu: NSMenu) {
        menu.removeAllItems()
        if menu !== comparisonModels, let saved = preferences.model {
            add(.magpie(saved), to: menu, title: saved)
            menu.addItem(.separator())
        }
        let status = menu.addItem(withTitle: String(localized: "tog.discover"), action: nil, keyEquivalent: "")
        refresh?.cancel()
        // Keep updating while AppKit is tracking the open menu.
        let populate: @MainActor @Sendable ([String]?) -> Void = { [weak self, weak menu] models in
            guard let self, let menu, status.menu === menu else { return }
            self.populate(menu, status: status, models: models)
        }
        refresh = Task.detached {
            let models = try? await MagpieTranslator.models()
            guard !Task.isCancelled else { return }
            RunLoop.main.perform(inModes: [.common, .eventTracking]) {
                MainActor.assumeIsolated { populate(models) }
            }
        }
    }

    private func populate(_ options: NSMenu, status: NSMenuItem, models: [String]?) {
        guard let models, !models.isEmpty else {
            status.title = String(localized: "tog.gateway_unavailable")
            return
        }
        status.title = String(localized: "tog.upstream")
        let comparison = options === comparisonModels
        let providers = Dictionary(grouping: models) { id in
            id.firstIndex(of: "/").map { String(id[..<$0]) } ?? "Magpie"
        }
        for name in providers.keys.sorted() {
            let group = options.addItem(withTitle: name, action: nil, keyEquivalent: "")
            let choices = NSMenu()
            group.submenu = choices
            for id in providers[name] ?? [] {
                let label = id.firstIndex(of: "/").map { String(id[id.index(after: $0)...]) } ?? id
                add(.magpie(id), to: choices, title: label, comparison: comparison)
                if choices.items.last?.state == .on { group.state = .on }
            }
        }
    }
}

/// An accessory app has no Edit menu to handle paste in a modal text field.
private final class KeyField: NSSecureTextField {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "v", let editor = currentEditor() {
            editor.paste(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
