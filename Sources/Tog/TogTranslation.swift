//
//  TogTranslation.swift
//  Tog
//

import AppKit
import AVFoundation
import Carbon
import NaturalLanguage
import SwiftUI

// MARK: - TogTranslation

/// AppKit supplies the arrow, material, edge placement and transient dismissal.
@MainActor
final class TogTranslation: NSObject, NSPopoverDelegate {
    // MARK: Internal

    func show(
        _ request: LookupRequest,
        dictionary: OxfordDictionary,
        preferences: EnginePreferences,
        from anchor: NSView,
        placement: SelectionLookup.Placement,
        onDismiss: @escaping () -> ()
    ) {
        self.onDismiss = onDismiss
        let content = TranslationContent(
            request: request, dictionary: dictionary, choices: preferences.choices,
            limit: placement.limit, engine: preferences.current
        ) { [weak self] regions in
            self?.regions = regions
        }
        let controller = NSHostingController(rootView: content)
        controller.sizingOptions = [.preferredContentSize]
        popover.contentViewController = controller
        popover.behavior = .transient
        popover.delegate = self
        popover.animates = false
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: placement.edge)
        guard popover.isShown else {
            onDismiss()
            return
        }
        monitorDismissal()
    }

    func close() {
        stopMonitoring()
        if popover.isShown { popover.close() }
    }

    func popoverDidClose(_ notification: Notification) {
        stopMonitoring()
        popover.contentViewController = nil
        let finish = onDismiss
        onDismiss = nil
        finish?()
    }

    // MARK: Private

    private let popover = NSPopover()
    private var regions: [CGRect] = []
    private var monitors: [Any] = []
    private var onDismiss: (() -> ())?

    // A nonactivating anchor never resigns key when the user clicks the original app.
    // Observe the outside mouse-down without consuming the source app's click.
    private func monitorDismissal() {
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]
        let global = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            if event.type != .keyDown || event.keyCode == kVK_Escape { self?.close() }
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown {
                if event.keyCode == kVK_Escape {
                    close()
                    return nil
                }
            } else if let view = popover.contentViewController?.view, event.window === view.window {
                let point = view.convert(event.locationInWindow, from: nil)
                let local = CGPoint(x: point.x, y: view.isFlipped ? point.y : view.bounds.height - point.y)
                if event.type == .leftMouseDown, !regions.isEmpty,
                   !regions.contains(where: { $0.insetBy(dx: -2, dy: -2).contains(local) }) {
                    close()
                    return nil
                }
            } else {
                close()
            }
            return event
        }
        monitors = [global, local].compactMap { $0 }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            center.addObserver(self, selector: #selector(contextChanged), name: name, object: nil)
        }
    }

    @objc
    private func contextChanged(_ notification: Notification) {
        if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
           app == NSRunningApplication.current { return }
        close()
    }

    private func stopMonitoring() {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors.removeAll()
    }
}

// MARK: - ReadingArea

/// Report only selectable text, controls and scroll areas. Whitespace can then dismiss
/// on the first mouse-down without swallowing clicks or drags on actual content.
private struct ReadingArea: PreferenceKey {
    static let space = "TogReading"
    static let defaultValue: [CGRect] = []

    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) {
        value += nextValue()
    }
}

extension View {
    fileprivate func readingArea() -> some View {
        background(GeometryReader { geometry in
            Color.clear.preference(key: ReadingArea.self, value: [geometry.frame(in: .named(ReadingArea.space))])
        })
    }
}

// MARK: - TranslationContent

private struct TranslationContent: View {
    // MARK: Internal

    let request: LookupRequest
    let dictionary: OxfordDictionary
    let choices: [TranslationEngine]
    let limit: CGSize
    @State var engine: TranslationEngine
    let updateRegions: ([CGRect]) -> ()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if request.isWord {
                wordContent
            } else {
                section(request.target, text: translation, isTranslation: true)
                section(request.source, text: text, isTranslation: false)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
        .frame(width: limit.width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .coordinateSpace(name: ReadingArea.space)
        .onPreferenceChange(ReadingArea.self, perform: updateRegions)
        .task(id: attempt) { await translate() }
        .onDisappear { speech.stopSpeaking(at: .immediate) }
    }

    // MARK: Private

    @State private var word: TogWord?
    @State private var translation = ""
    @State private var attempt = 0
    @State private var failure: String?
    @State private var cache: [TranslationEngine: String] = [:]
    @Environment(\.colorScheme) private var colorScheme
    @State private var copied = false
    @State private var speech = AVSpeechSynthesizer()

    private var text: String { request.text }

    @ViewBuilder private var wordContent: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 8) {
                Text(verbatim: text)
                    .font(.system(size: 22, weight: .semibold, design: .serif))
                    .textSelection(.enabled)
                    .lineLimit(2)
                    .readingArea()
                Spacer(minLength: 0)
                actions(for: text, language: request.source, copyText: translation)
            }
            if let word, !word.phonetic.isEmpty {
                Text(verbatim: word.phonetic).font(.system(size: 14)).foregroundStyle(.secondary)
                    .textSelection(.enabled).readingArea()
            }
        }
        if let word {
            let details = VStack(alignment: .leading, spacing: 13) {
                if !word.meanings.isEmpty {
                    passage(word.meanings, emphasized: true)
                } else if attempt == 0 {
                    Button(String(format: String(localized: "tog.online_engine"), engine.title)) {
                        attempt += 1
                    }.buttonStyle(.link).readingArea()
                } else {
                    enginePicker
                    onlineResult
                    googleAttribution
                }
                if !word.example.isEmpty {
                    Divider()
                    let lines = word.example.split(separator: "\n", maxSplits: 1)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: String(lines.first ?? ""))
                            .font(.system(size: 15, design: .serif)).italic()
                        if lines.count == 2 {
                            Text(verbatim: String(lines[1])).font(.system(size: 14))
                        }
                    }
                    .lineSpacing(3)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .readingArea()
                }
                if let encoded = text.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
                   let url = URL(string: "dict://" + encoded) {
                    Link("tog.dictionary", destination: url).font(.callout).readingArea()
                }
            }
            fitted(details, height: max(88, limit.height - 150))
        } else {
            ProgressView().controlSize(.small)
        }
    }

    @ViewBuilder private var onlineResult: some View {
        if !translation.isEmpty {
            passage(translation, emphasized: true)
        } else if request.tooLong {
            Text("tog.long").foregroundStyle(.secondary)
        } else if let failure {
            HStack {
                Text(verbatim: failure).foregroundStyle(.secondary)
                Button("tog.retry") { attempt += 1 }.buttonStyle(.link).readingArea()
            }
        } else {
            HStack {
                ProgressView().controlSize(.small)
                Text("tog.loading").foregroundStyle(.secondary)
            }
        }
    }

    private func section(_ language: NLLanguage, text value: String, isTranslation: Bool) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 9) {
                Text(verbatim: Locale.current.localizedString(forIdentifier: language.rawValue) ?? language.rawValue)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.secondary)
                Rectangle().fill(.quaternary).frame(height: 1)
                if isTranslation, !request.tooLong { enginePicker }
                if !value.isEmpty {
                    actions(for: value, language: language, copyText: isTranslation ? value : "")
                }
            }
            .frame(height: 22)
            if !value.isEmpty {
                let badge: CGFloat = engine == .google ? 23 : 0
                let available = max(100, limit.height - 114 - badge)
                fitted(passage(value, emphasized: isTranslation), height: available * (isTranslation ? 0.58 : 0.42))
                    .padding(.leading, 10)
                if isTranslation { googleAttribution.padding(.leading, 10) }
            } else {
                onlineResult.padding(.leading, 10)
            }
        }
    }

    @ViewBuilder private var enginePicker: some View {
        if choices.count == 1 {
            Text(verbatim: engine.title).font(.callout).foregroundStyle(.secondary)
        } else {
            Menu {
                ForEach(choices, id: \.self) { choice in
                    Button {
                        guard choice != engine else { return }
                        speech.stopSpeaking(at: .immediate)
                        engine = choice
                        copied = false
                        failure = nil
                        translation = cache[choice] ?? ""
                        attempt += 1
                    } label: {
                        if choice == engine {
                            Label(choice.title, systemImage: "checkmark")
                        } else {
                            Text(verbatim: choice.title)
                        }
                    }
                }
            } label: {
                Text(verbatim: engine.title).font(.callout)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(String(localized: "tog.once"))
            .readingArea()
        }
    }

    @ViewBuilder private var googleAttribution: some View {
        if engine == .google, !translation.isEmpty {
            let image = colorScheme == .dark ? "google-white@2x" : "google-color@2x"
            if let url = Bundle.main.url(forResource: image, withExtension: "png"),
               let badge = NSImage(contentsOf: url) {
                Image(nsImage: badge).resizable().frame(width: 176, height: 16)
                    .accessibilityLabel("Powered by Google Translate")
            }
        }
    }

    private func actions(for value: String, language: NLLanguage, copyText: String) -> some View {
        HStack(spacing: 7) {
            Button { play(value, language: language) } label: {
                Image(systemName: "speaker.wave.2").frame(width: 22, height: 22)
            }
            .help(String(localized: "tog.listen"))
            .accessibilityLabel(Text("tog.listen"))
            if !copyText.isEmpty {
                Button {
                    copy(copyText)
                    copied = true
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc").frame(width: 22, height: 22)
                }
                .help(String(localized: copied ? "tog.copied" : "tog.copy"))
                .accessibilityLabel(Text(copied ? "tog.copied" : "tog.copy"))
                .task(id: copied) {
                    guard copied else { return }
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    if !Task.isCancelled { copied = false }
                }
            }
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .readingArea()
    }

    private func passage(_ value: String, emphasized: Bool) -> some View {
        Text(verbatim: value)
            .font(.system(size: emphasized ? 17 : 16, weight: emphasized ? .medium : .regular, design: .serif))
            .foregroundStyle(emphasized ? .primary : .secondary)
            .lineSpacing(4)
            .textSelection(.enabled)
            .multilineTextAlignment(.leading)
            .readingArea()
    }

    private func fitted(_ content: some View, height: CGFloat) -> some View {
        let body = content
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        return ViewThatFits(in: .vertical) {
            body
            ScrollView { body.padding(.trailing, 10).padding(.bottom, 14) }
                // Offscreen text must not intercept clicks in the next section.
                .transformPreference(ReadingArea.self) { $0.removeAll() }
                .mask(LinearGradient(
                    stops: [.init(color: .black, location: 0.93), .init(color: .clear, location: 1)],
                    startPoint: .top, endPoint: .bottom
                ))
                .readingArea()
        }
        .frame(maxHeight: height, alignment: .top)
    }

    private func play(_ value: String, language: NLLanguage) {
        if speech.isSpeaking { speech.stopSpeaking(at: .immediate) }
        let utterance = AVSpeechUtterance(string: value)
        utterance.voice = AVSpeechSynthesisVoice(language: language.rawValue)
        speech.speak(utterance)
    }

    private func copy(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }

    private func translate() async {
        failure = nil
        let selected = engine
        if let cached = cache[selected] {
            translation = cached
            return
        }
        let coordinator = TranslationCoordinator(dictionary: dictionary, translator: selected)
        do {
            let result = try await coordinator.query(request, onlineWord: attempt > 0)
            guard !Task.isCancelled, engine == selected else { return }
            switch result {
            case let .word(entry):
                word = entry
                translation = entry.meanings
            case let .translation(value):
                cache[selected] = value
                translation = value
            }
        } catch {
            guard !Task.isCancelled, engine == selected else { return }
            switch error as? GoogleTranslator.Failure {
            case .missingKey: failure = String(localized: "tog.key_missing")
            case .access: failure = String(localized: "tog.google_access")
            case .quota: failure = String(localized: "tog.google_quota")
            case .keychain: failure = String(localized: "tog.keychain_error")
            default:
                if case .magpie = selected {
                    failure = String(localized: "tog.magpie_error")
                } else {
                    failure = String(localized: "tog.error")
                }
            }
        }
    }
}
