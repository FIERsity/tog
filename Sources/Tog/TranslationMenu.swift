//
//  TranslationMenu.swift
//  Tog
//

import AppKit

@MainActor
final class TranslationMenu: NSObject, NSMenuDelegate {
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
        let magpie = options.addItem(withTitle: "Magpie AI", action: nil, keyEquivalent: "")
        if case .magpie = preferences.current { magpie.state = .on }
        let models = NSMenu()
        models.addItem(withTitle: String(localized: "tog.discover"), action: nil, keyEquivalent: "")
        models.delegate = self
        magpie.submenu = models
        if preferences.googleConfigured {
            options.addItem(.separator())
            let manage = options.addItem(withTitle: String(localized: "tog.manage_key"),
                                         action: #selector(configureGoogle(_:)), keyEquivalent: "")
            manage.target = self
        }
    }

    private func add(_ engine: TranslationEngine, to menu: NSMenu, title: String? = nil) {
        let row = menu.addItem(withTitle: title ?? engine.title, action: #selector(choose(_:)), keyEquivalent: "")
        row.representedObject = engine
        row.target = self
        row.state = engine == preferences.current ? .on : .off
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard let engine = sender.representedObject as? TranslationEngine else { return }
        preferences.select(engine)
    }

    @objc private func configureGoogle(_ sender: NSMenuItem) {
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
                    preferences.setGoogleConfigured(true)
                    if !existing { preferences.select(.google) }
                case .alertThirdButtonReturn:
                    try GoogleKey.remove()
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

    // Only opening the Magpie submenu should contact the gateway.
    func menuWillOpen(_ menu: NSMenu) {
        menu.removeAllItems()
        if let saved = preferences.model {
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
        let providers = Dictionary(grouping: models) { id in
            id.firstIndex(of: "/").map { String(id[..<$0]) } ?? "Magpie"
        }
        for name in providers.keys.sorted() {
            let group = options.addItem(withTitle: name, action: nil, keyEquivalent: "")
            let choices = NSMenu()
            group.submenu = choices
            for id in providers[name] ?? [] {
                let label = id.firstIndex(of: "/").map { String(id[id.index(after: $0)...]) } ?? id
                add(.magpie(id), to: choices, title: label)
                if .magpie(id) == preferences.current { group.state = .on }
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
