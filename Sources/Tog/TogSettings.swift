//
//  TogSettings.swift
//  Tog
//

import AppKit
import SwiftUI

/// The menu extra remains an accessory even while its preferences are frontmost.
@MainActor
final class TogSettingsWindow: NSWindowController {
    init(engines: TranslationMenu, shortcut: @escaping (Bool) -> Void, requestAccess: @escaping () -> Void) {
        let view = TogSettings(engines: engines, shortcut: shortcut, requestAccess: requestAccess)
        let window = SettingsPanel(contentViewController: NSHostingController(rootView: view))
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.title = String(localized: "tog.settings")
        window.isReleasedWhenClosed = false
        window.setContentSize(TogSettings.size)
        window.center()
        window.setFrameAutosaveName("TogSettings")
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

private final class SettingsPanel: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
struct TogSettings: View {
    static let size = CGSize(width: 408, height: 350)
    @ObservedObject var engines: TranslationMenu
    let shortcut: (Bool) -> Void
    let requestAccess: () -> Void
    @AppStorage("tog.alternate") private var alternate = false
    @AppStorage("EZConfiguration_kAutoPlayAudioKey") private var speech = false
    @AppStorage("tog.autoTranslateWord") private var autoTranslateWord = false
    @AppStorage("tog.mergeDuplicates") private var mergeDuplicates = false
    @AppStorage("tog.cacheDisabled") private var cacheDisabled = false
    @State private var comparisonTab = false
    @State private var selection: TranslationEngine?
    @State private var trusted = AXIsProcessTrusted()
    @State private var models: [String]?
    @State private var revision = 0
    private var preferences: EnginePreferences { engines.preferences }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $comparisonTab) {
                Text("tog.general").tag(false)
                Text("tog.compare").tag(true)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 220)
            .padding(.top, 14)
            if comparisonTab {
                comparison
            } else {
                general
            }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            guard note.object is SettingsPanel else { return }
            trusted = AXIsProcessTrusted()
            revision += 1
        }
        .task(id: revision) {
            let catalog = try? await MagpieTranslator.models()
            if !Task.isCancelled { models = catalog ?? [] }
        }
    }

    private var general: some View {
        Form {
            Section {
                Picker("tog.shortcut", selection: Binding(get: { alternate }, set: { shortcut($0) })) {
                    Text("⌃A").tag(false)
                    Text("⌥D").tag(true)
                }.pickerStyle(.menu).help(Text("tog.shortcut_help"))
                Toggle("tog.speech", isOn: $speech)
                Toggle("tog.cache", isOn: Binding(get: { !cacheDisabled }, set: { enabled in
                    cacheDisabled = !enabled
                    if !enabled { TranslationCache.shared.removeAll() }
                })).help(Text("tog.cache_help"))
            }
            Section {
                LabeledContent("tog.primary") {
                    Menu {
                        engineChoices(adding: false)
                    } label: {
                        Text(verbatim: preferences.current.modelName)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 202, alignment: .trailing)
                    .help(preferences.current.identifier)
                }
                Toggle("tog.auto_translate_word", isOn: $autoTranslateWord)
                    .help(Text("tog.auto_translate_word_help"))
                LabeledContent("tog.google_key") {
                    Button(preferences.googleConfigured ? "tog.manage" : "tog.google_setup") {
                        engines.configureGoogle()
                    }
                }
            }
            LabeledContent("tog.access") {
                if trusted {
                    Label("tog.allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)
                } else {
                    Button("tog.allow", action: requestAccess)
                }
            }
        }
        .formStyle(.grouped)
        .toggleStyle(.switch)
    }

    private var comparison: some View {
        let list = preferences.comparison
        let index = selection.flatMap { list.firstIndex(of: $0) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("tog.compare_default")
                Spacer()
                Toggle("tog.compare_default", isOn: Binding(
                    get: { preferences.compareByDefault },
                    set: { enabled in update { preferences.setCompareByDefault(enabled) } }
                ))
                .toggleStyle(.switch).labelsHidden().controlSize(.small)
                .disabled(list.count < 2)
            }
            HStack {
                Text("tog.merge")
                Spacer()
                Toggle("tog.merge", isOn: $mergeDuplicates)
                    .toggleStyle(.switch).labelsHidden().controlSize(.small)
            }
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    List(selection: $selection) {
                        ForEach(list, id: \.self) { engine in
                            HStack(spacing: 9) {
                                Image(systemName: "line.3.horizontal")
                                    .foregroundStyle(.secondary).accessibilityHidden(true)
                                Text(verbatim: engine.displayName(in: list))
                                    .lineLimit(1).truncationMode(.middle)
                                Spacer()
                                if case .magpie = engine {
                                    Text("Magpie").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .frame(height: 26)
                            .contentShape(Rectangle())
                            .help(engine.identifier)
                            .tag(engine)
                        }
                        .onMove { rows, offset in
                            update { preferences.moveComparison(list, from: rows, to: offset) }
                        }
                    }
                    .listStyle(.inset)
                    .accessibilityLabel(Text("tog.engine_order"))
                    .overlay {
                        if list.isEmpty { Text("tog.empty_engines").foregroundStyle(.secondary) }
                    }
                    .onDeleteCommand { remove(selection) }
                    .task(id: selection) {
                        if let selection { proxy.scrollTo(selection) }
                    }
                }
                Divider()
                HStack(spacing: 10) {
                    Menu {
                        engineChoices(adding: true)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .accessibilityLabel(Text("tog.add_engine")).help(Text("tog.add_engine"))
                    control("minus", "tog.remove_engine", index == nil) { remove(selection) }
                    Divider().frame(height: 14)
                    control("chevron.up", "tog.up", (index ?? 0) == 0) {
                        if let index { move(list, index, index - 1) }
                    }
                    control("chevron.down", "tog.down", (index ?? list.count) >= list.count - 1) {
                        if let index { move(list, index, index + 2) }
                    }
                    Spacer()
                    control("arrow.clockwise", "tog.refresh_models", models == nil) {
                        models = nil
                        revision += 1
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 30)
            }
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.quaternary))
            Text(list.count < 2 ? "tog.compare_min" : "tog.order")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
    }

    private func control(_ icon: String, _ label: LocalizedStringKey, _ disabled: Bool,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).frame(width: 20, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.borderless).disabled(disabled).accessibilityLabel(Text(label)).help(Text(label))
    }

    @ViewBuilder private func engineChoices(adding: Bool) -> some View {
        ForEach(preferences.choices, id: \.self) { engine in
            choice(engine, engine.modelName, adding: adding)
        }
        Divider()
        Menu("Magpie AI") {
            if let models, !models.isEmpty {
                let groups = Dictionary(grouping: models) { String($0.split(separator: "/", maxSplits: 1).first ?? "") }
                ForEach(groups.keys.sorted(), id: \.self) { provider in
                    Menu(provider) {
                        ForEach(groups[provider] ?? [], id: \.self) { id in
                            choice(.magpie(id), String(id.split(separator: "/", maxSplits: 1).last ?? ""), adding: adding)
                        }
                    }
                }
            } else {
                Text(models == nil ? "tog.discover" : "tog.no_models")
                Button("tog.refresh_models") { revision += 1 }
            }
        }
    }

    private func choice(_ engine: TranslationEngine, _ title: String, adding: Bool) -> some View {
        let checked = adding ? preferences.comparison.contains(engine) : preferences.current == engine
        return Button {
            update {
                if adding {
                    guard !preferences.comparison.contains(engine) else { return }
                    preferences.toggleComparison(engine)
                    selection = engine
                } else {
                    preferences.select(engine)
                }
            }
        } label: {
            if checked { Label(title, systemImage: "checkmark") } else { Text(verbatim: title) }
        }.disabled(adding && checked)
    }

    private func move(_ list: [TranslationEngine], _ index: Int, _ offset: Int) {
        update { preferences.moveComparison(list, from: IndexSet(integer: index), to: offset) }
    }

    private func remove(_ engine: TranslationEngine?) {
        guard let engine, preferences.comparison.contains(engine) else { return }
        update { preferences.toggleComparison(engine) }
        selection = nil
    }

    private func update(_ action: () -> Void) {
        engines.objectWillChange.send()
        action()
    }
}
