//
//  TranslationMenu.swift
//  Tog
//

import AppKit

/// Opening the menu only requests the model list, never the current selection.
@MainActor
final class TranslationMenu {
    private static let preference = "tog.magpie.model"
    private var refresh: Task<Void, Never>?

    private var model: String? {
        get { UserDefaults.standard.string(forKey: Self.preference) }
        set { UserDefaults.standard.set(newValue, forKey: Self.preference) }
    }

    var translator: any TranslationProvider {
        if let model { return MagpieTranslator(model: model) }
        return YoudaoTranslator()
    }

    func append(to menu: NSMenu) {
        let title = model == nil ? String(localized: "tog.youdao") : String(localized: "tog.magpie")
        let parent = menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
        let options = NSMenu()
        parent.submenu = options
        let standard = options.addItem(withTitle: String(localized: "tog.standard"), action: #selector(choose(_:)), keyEquivalent: "")
        standard.target = self
        standard.state = model == nil ? .on : .off
        options.addItem(.separator())
        options.addItem(withTitle: "Magpie AI", action: nil, keyEquivalent: "")
        if let model {
            options.addItem(withTitle: model, action: nil, keyEquivalent: "").state = .on
        }
        let status = options.addItem(withTitle: String(localized: "tog.discover"), action: nil, keyEquivalent: "")
        refresh?.cancel()
        // AppKit tracks menus in a nested run loop. MainActor tasks may otherwise
        // stay queued until the menu closes, leaving the model list permanently empty.
        let populate: @MainActor @Sendable ([String]?) -> Void = { [weak self, weak options] models in
            guard let self, let options else { return }
            self.populate(options, status: status, models: models)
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
                let row = choices.addItem(withTitle: label, action: #selector(choose(_:)), keyEquivalent: "")
                row.representedObject = id
                row.target = self
                if id == model {
                    row.state = .on
                    group.state = .on
                }
            }
        }
    }

    @objc private func choose(_ sender: NSMenuItem) {
        model = sender.representedObject as? String
    }
}
