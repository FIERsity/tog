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

/// AppKit supplies the arrow, material and edge placement. Dismissal also supports pinning.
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
        let cache: TranslationCache? = preferences.defaults.bool(forKey: "tog.cacheDisabled") ? nil : .shared
        let session = TranslationBatch(request: request, dictionary: dictionary, cache: cache)
        batch = session
        let content = TranslationContent(
            request: request, batch: session, choices: preferences.lookupChoices,
            autoTranslateWord: preferences.defaults.bool(forKey: "tog.autoTranslateWord"),
            comparison: preferences.comparison, limit: LookupLayout.size(request, limit: placement.limit),
            merge: preferences.defaults.bool(forKey: "tog.mergeDuplicates"),
            updatePin: { [weak self, weak anchor] pinned in
                self?.pinned = pinned
                // Once the original app scrolls, the old selection rect is no longer reliable.
                if pinned { anchor?.layer?.backgroundColor = nil }
            },
            engine: preferences.current,
            comparing: !request.isWord && !request.tooLong && preferences.compareByDefault
        ) { [weak self] regions in
            self?.regions = regions
        }
        let controller = NSHostingController(rootView: content)
        controller.sizingOptions = [.preferredContentSize]
        popover.contentViewController = controller
        popover.behavior = .applicationDefined
        popover.delegate = self
        popover.animates = false
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: placement.edge)
        guard popover.isShown else {
            onDismiss()
            return
        }
        controller.view.window?.level = .floating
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

    private var pinned = false
    private var batch: TranslationBatch?
    private let popover = NSPopover()
    private var regions: [CGRect] = []
    private var monitors: [Any] = []
    private var onDismiss: (() -> ())?

    // A nonactivating anchor never resigns key when the user clicks the original app.
    // Observe the outside mouse-down without consuming the source app's click.
    private func monitorDismissal() {
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]
        let global = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            guard let self else { return }
            if event.type == .keyDown ? event.keyCode == kVK_Escape : !pinned { close() }
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown {
                if event.keyCode == kVK_Escape {
                    close()
                    return nil
                }
            } else if pinned {
                return event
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
        guard !pinned else { return }
        if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
           app == NSRunningApplication.current { return }
        close()
    }

    private func stopMonitoring() {
        batch?.close()
        batch = nil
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
    @ObservedObject var batch: TranslationBatch
    let choices: [TranslationEngine]
    let autoTranslateWord: Bool
    let comparison: [TranslationEngine]
    let limit: CGSize
    let merge: Bool
    let updatePin: (Bool) -> Void
    @State var engine: TranslationEngine
    @State var comparing: Bool
    let updateRegions: ([CGRect]) -> ()

    var body: some View {
        VStack(alignment: .leading, spacing: request.isWord ? 10 : 9) {
            if request.isWord {
                wordContent
            } else if comparing {
                comparisonContent
            } else {
                section(request.target, text: translation, isTranslation: true)
                section(request.source, text: text, isTranslation: false)
            }
        }
        .padding(.horizontal, 17)
        .padding(.vertical, 12)
        .frame(width: limit.width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .coordinateSpace(name: ReadingArea.space)
        .onPreferenceChange(ReadingArea.self, perform: updateRegions)
        .task {
            if request.isWord {
                await batch.lookupWord(fallback: autoTranslateWord ? engine : nil)
            } else {
                batch.show(comparing ? comparison : [engine])
            }
        }
        .onDisappear { speech.stopSpeaking(at: .immediate) }
    }

    // MARK: Private

    private var word: TogWord? { batch.word }
    private var onlineWord: Bool { request.isWord && batch.results[engine] != nil }
    @State private var expanded = false
    @State private var pinned = false
    @State private var separated = false
    private var translation: String {
        if let word, !onlineWord { return word.meanings }
        return value(for: engine)
    }

    @Environment(\.colorScheme) private var colorScheme
    @State private var copied: TranslationEngine?
    @State private var speech = AVSpeechSynthesizer()

    private var text: String { request.text }

    private var pinButton: some View {
        Button {
            pinned.toggle()
            updatePin(pinned)
        } label: {
            Image(systemName: pinned ? "pin.fill" : "pin")
        }
        .buttonStyle(LookupIconStyle(active: pinned))
        .help(Text(pinned ? "tog.unpin" : "tog.pin"))
        .accessibilityLabel(Text(pinned ? "tog.unpin" : "tog.pin"))
        .readingArea()
    }

    @ViewBuilder private var wordContent: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 8) {
                Text(verbatim: text)
                    .font(.system(size: 21, weight: .semibold, design: .serif))
                    .textSelection(.enabled)
                    .lineLimit(2)
                    .readingArea()
                Spacer(minLength: 0)
                HStack(spacing: 2) {
                    actions(for: text, language: request.source, copyText: onlineWord && !isComplete ? "" : translation)
                    pinButton
                }
            }
            if let word, !word.phonetic.isEmpty {
                ViewThatFits(in: .horizontal) {
                    Text(verbatim: word.phonetic).fixedSize(horizontal: true, vertical: false)
                    Text(verbatim: word.phonetic.replacingOccurrences(of: "   US /", with: "\nUS /"))
                        .lineSpacing(2)
                }
                .font(.system(size: 13)).foregroundStyle(.secondary)
                .textSelection(.enabled).readingArea()
            }
        }
        if let word {
            let details = VStack(alignment: .leading, spacing: 10) {
                if onlineWord {
                    resultBody(engine)
                    googleAttribution(for: engine)
                } else if !word.meanings.isEmpty {
                    passage(word.meanings, emphasized: true)
                } else {
                    Button(String(format: String(localized: "tog.online_engine"), engine.modelName)) {
                        batch.show([engine], onlineWord: true)
                    }.buttonStyle(.link).readingArea()
                }
                if !word.example.isEmpty {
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
                HStack(spacing: 6) {
                    if onlineWord {
                        enginePicker
                        Spacer(minLength: 0)
                    }
                    if let encoded = text.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
                       let url = URL(string: "dict://" + encoded) {
                        Link(onlineWord ? "tog.open_dictionary" : "tog.dictionary", destination: url)
                            .font(.callout).readingArea()
                    }
                }
            }
            fitted(details, height: max(88, limit.height - 108))
        } else {
            ProgressView().controlSize(.small)
        }
    }

    private func value(for item: TranslationEngine) -> String {
        switch batch.results[item] {
        case let .loading(value), let .finished(value): value
        default: ""
        }
    }

    private func failure(_ error: Error, for item: TranslationEngine) -> String {
        if (error as? URLError)?.code == .timedOut { return String(localized: "tog.timeout") }
        switch error as? GoogleTranslator.Failure {
        case .missingKey: return String(localized: "tog.key_missing")
        case .access: return String(localized: "tog.google_access")
        case .quota: return String(localized: "tog.google_quota")
        case .keychain: return String(localized: "tog.keychain_error")
        default:
            if case .magpie = item { return String(localized: "tog.magpie_error") }
            return String(localized: "tog.error")
        }
    }

    @ViewBuilder private func resultBody(_ item: TranslationEngine) -> some View {
        if request.tooLong {
            Text("tog.long").foregroundStyle(.secondary)
        } else if case let .failed(error) = batch.results[item] {
            HStack {
                Text(verbatim: failure(error, for: item)).foregroundStyle(.secondary)
                Button("tog.retry") { batch.retry(item) }.buttonStyle(.link).readingArea()
            }
        } else if !value(for: item).isEmpty {
            passage(value(for: item), emphasized: true)
        } else {
            HStack(spacing: 7) {
                ProgressView().controlSize(.small)
                Text("tog.loading").font(.callout).foregroundStyle(.secondary)
            }.frame(minHeight: 20)
        }
    }

    private func changeMode() {
        speech.stopSpeaking(at: .immediate)
        copied = nil
        expanded = false
        comparing.toggle()
        batch.show(comparing ? comparison : [engine])
    }

    private var comparisonContent: some View {
        let groups = TranslationRow.group(comparison, results: batch.results, merge: merge && !separated)
        let sourceHeight = expanded ? min(86, limit.height * 0.26) : 0
        let available = max(84, limit.height - 72 - sourceHeight)
        let pane = LookupLayout.paneHeight(for: request, count: groups.count, available: available)
        let rows = VStack(alignment: .leading, spacing: 10) {
            ForEach(groups) { group in
                comparisonRow(group, pane: pane)
            }
        }
        return VStack(alignment: .leading, spacing: 8) {
            fitted(rows, height: available)
            Divider().opacity(0.65)
            HStack(spacing: 6) {
                Button {
                    expanded.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .semibold)).frame(width: 11)
                        Text("tog.original")
                    }.frame(height: 23).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(.secondary).readingArea()
                if expanded { actions(for: text, language: request.source, copyText: "") }
                Spacer(minLength: 4)
                if separated {
                    Button { separated = false } label: { Image(systemName: "square.stack") }
                        .buttonStyle(LookupIconStyle()).accessibilityLabel(Text("tog.merge"))
                        .help(Text("tog.merge")).readingArea()
                }
                Button("tog.single", action: changeMode).buttonStyle(.link).readingArea()
                pinButton
            }.font(.callout)
            if expanded {
                fitted(passage(text, emphasized: false), height: sourceHeight)
            }
        }
    }

    private func comparisonRow(_ group: TranslationRow, pane: CGFloat?) -> some View {
        let item = group.id
        let names = group.engines.map { $0.displayName(in: comparison) }
        let labels = names.joined(separator: " · ")
        let combined = names.count > 1
        return VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                if combined {
                    Button { separated = true } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            ViewThatFits(in: .horizontal) {
                                Text(verbatim: labels).fixedSize()
                                VStack(alignment: .leading, spacing: 2) {
                                    ForEach(group.engines, id: \.self) { engine in
                                        Text(verbatim: engine.displayName(in: comparison))
                                            .lineLimit(1).truncationMode(.middle)
                                    }
                                }
                            }
                            Image(systemName: "chevron.down").font(.caption2)
                        }
                    }
                    .buttonStyle(.plain).help(Text("tog.separate"))
                    .accessibilityHint(Text("tog.separate")).readingArea()
                } else if item == .google, case .finished = batch.results[item] {
                    googleAttribution(for: item)
                } else {
                    Text(verbatim: labels).lineLimit(1).truncationMode(.middle).help(item.identifier)
                }
                Spacer(minLength: 3)
                if case let .finished(value) = batch.results[item] {
                    actions(for: value, language: request.target, copyText: value, owner: item)
                } else {
                    Color.clear.frame(width: 48, height: 23)
                }
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(minHeight: 23)
            if let pane, !combined {
                // One slow stream cannot displace the other translations while reading.
                fitted(resultBody(item), height: pane - 24)
                    .frame(height: pane - 24, alignment: .topLeading)
            } else {
                resultBody(item).frame(minHeight: 20, alignment: .topLeading)
            }
            if combined, group.engines.contains(.google) { googleAttribution(for: .google) }
        }
    }

    private func section(_ language: NLLanguage, text value: String, isTranslation: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                ViewThatFits(in: .horizontal) {
                    Text(verbatim: Locale.current.localizedString(forIdentifier: language.rawValue) ?? language.rawValue)
                        .fixedSize()
                    Text(verbatim: Locale.current.localizedString(forLanguageCode: String(language.rawValue.prefix(2))) ?? language.rawValue)
                        .lineLimit(1)
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                Spacer(minLength: 2)
                if isTranslation, !request.tooLong { enginePicker.layoutPriority(1) }
                if !isTranslation, comparison.count >= 2, !request.tooLong {
                    Button("tog.compare", action: changeMode).font(.callout)
                        .buttonStyle(.link)
                        .help(comparison.map { $0.displayName(in: comparison) }.joined(separator: " · "))
                        .readingArea()
                }
                if !value.isEmpty, !isTranslation || isComplete {
                    actions(for: value, language: language, copyText: isTranslation ? value : "")
                } else if isTranslation, !request.tooLong {
                    Color.clear.frame(width: 48, height: 23)
                }
                if !isTranslation { pinButton }
            }.frame(height: 23)
            if !value.isEmpty {
                let badge: CGFloat = engine == .google ? 23 : 0
                let available = max(100, limit.height - 94 - badge)
                fitted(passage(value, emphasized: isTranslation), height: available * (isTranslation ? 0.58 : 0.42))
                if isTranslation { googleAttribution(for: engine).padding(.leading, 2) }
            } else {
                resultBody(engine)
            }
        }
    }

    private var isComplete: Bool {
        if case .finished = batch.results[engine] { return true }
        return false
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
                        copied = nil
                        batch.show([choice], onlineWord: request.isWord)
                    } label: {
                        if choice == engine {
                            Label(choice.displayName(in: choices), systemImage: "checkmark")
                        } else {
                            Text(verbatim: choice.displayName(in: choices))
                        }
                    }
                }
            } label: {
                Text(verbatim: engine.displayName(in: choices)).font(.callout).lineLimit(1).truncationMode(.middle)
            }
            .menuStyle(.borderlessButton)
            .frame(maxWidth: 120, alignment: .trailing)
            .help(String(localized: "tog.once"))
            .readingArea()
        }
    }

    @ViewBuilder private func googleAttribution(for item: TranslationEngine) -> some View {
        if item == .google, case .finished = batch.results[item] {
            let image = colorScheme == .dark ? "google-white@2x" : "google-color@2x"
            if let url = Bundle.main.url(forResource: image, withExtension: "png"),
               let badge = NSImage(contentsOf: url) {
                Image(nsImage: badge).resizable().aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 176, maxHeight: 16, alignment: .leading)
                    .accessibilityLabel("Powered by Google Translate")
            } else {
                Text("Powered by Google Translate").font(.caption)
            }
        }
    }

    private func actions(
        for value: String, language: NLLanguage, copyText: String, owner: TranslationEngine? = nil
    ) -> some View {
        let key = owner ?? engine
        let checked = copied == key
        return HStack(spacing: 2) {
            Button { play(value, language: language) } label: {
                Image(systemName: "speaker.wave.2")
            }
            .help(String(localized: "tog.listen"))
            .accessibilityLabel(Text("tog.listen"))
            if !copyText.isEmpty {
                Button {
                    copy(copyText)
                    copied = key
                } label: {
                    Image(systemName: checked ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(LookupIconStyle(active: checked))
                .help(String(localized: checked ? "tog.copied" : "tog.copy"))
                .accessibilityLabel(Text(checked ? "tog.copied" : "tog.copy"))
                .task(id: checked) {
                    guard checked else { return }
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    if !Task.isCancelled, copied == key { copied = nil }
                }
            }
        }
        .buttonStyle(LookupIconStyle())
        .readingArea()
    }

    private func passage(_ value: String, emphasized: Bool) -> some View {
        Text(verbatim: value)
            .font(.system(size: emphasized ? 16 : 14, weight: .regular, design: request.isWord ? .serif : .default))
            .foregroundStyle(emphasized ? .primary : .secondary)
            .lineSpacing(3)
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
}
