//
//  SelectionLookup.swift
//  Tog
//

import AppKit
import AVFoundation

/// Keep the source app focused while AppKit positions the popover.
@MainActor
final class SelectionLookup {
    // MARK: Internal

    struct Placement {
        let anchor: CGRect
        let highlight: Bool
        let edge: NSRectEdge
        let limit: CGSize
    }

    /// AX coordinates start at the top of the primary display, including for displays to its left.
    static func screenRect(_ bounds: CGRect, primaryTop: CGFloat) -> CGRect? {
        guard bounds.minX.isFinite, bounds.maxX.isFinite, bounds.minY.isFinite, bounds.maxY.isFinite,
              bounds.width >= 2, bounds.height >= 4 else { return nil }
        return CGRect(x: bounds.minX, y: primaryTop - bounds.maxY, width: bounds.width, height: bounds.height)
    }

    static func placement(selection: CGRect?, word: Bool, pointer: CGPoint, visible: CGRect) -> Placement {
        let clipped = selection?.intersection(visible) ?? .null
        let fallback = CGRect(x: pointer.x - 2, y: pointer.y - 10, width: 4, height: 20)
        let rect = clipped.isEmpty ? QueryWindowGeometry.fitting(fallback, in: visible) : clipped
        let highlight = word && !clipped.isEmpty && clipped == selection && rect.height <= 64
        let below = rect.minY - visible.minY
        let above = visible.maxY - rect.maxY
        let down = below >= 400 || below >= above
        // Only the edge of a multiline selection needs a host. If the selection fills the
        // display, allow the popover to overlap it instead of drifting to the pointer.
        let available = max(down ? below : above, min(300, visible.height / 2))
        let edgeY = down ? visible.minY + available : visible.maxY - available
        let edge = CGRect(x: rect.midX - 2, y: down ? edgeY : edgeY - 2, width: 4, height: 2)
        return Placement(
            anchor: highlight ? rect : QueryWindowGeometry.fitting(edge, in: visible),
            highlight: highlight,
            edge: down ? .minY : .maxY,
            limit: CGSize(width: min(word ? 328 : 348, visible.width - 48), height: min(388, available - 44))
        )
    }

    var isPresented: Bool { translation != nil }

    func showSelection(
        _ selection: String, at pointer: CGPoint, bounds: CGRect?, preferences: EnginePreferences
    ) async {
        dismiss()
        let source = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let request = await dictionary.prepare(selection)
        guard !Task.isCancelled, NSWorkspace.shared.frontmostApplication?.processIdentifier == source else { return }
        present(request, bounds: bounds, pointer: pointer, preferences: preferences)
    }

    func dismiss() {
        let previous = translation
        translation = nil
        previous?.close()
        speech?.stopSpeaking(at: .immediate)
        if let host, host.isVisible { host.orderOut(nil) }
    }

    // MARK: Private

    private let dictionary = OxfordDictionary()
    private var host: NSPanel?
    private var translation: TogTranslation?
    private var speech: AVSpeechSynthesizer?

    private func present(
        _ request: LookupRequest, bounds: CGRect?, pointer: CGPoint, preferences: EnginePreferences
    ) {
        let screens = NSScreen.screens
        let rect = bounds.flatMap { Self.screenRect($0, primaryTop: screens.first?.frame.maxY ?? 0) }
        let selectedScreen = rect.flatMap { frame in
            screens.filter { $0.visibleFrame.intersects(frame) }.max {
                let left = $0.visibleFrame.intersection(frame)
                let right = $1.visibleFrame.intersection(frame)
                return left.width * left.height < right.width * right.height
            }
        }
        guard let screen = selectedScreen ?? QueryWindowGeometry.screen(at: pointer) else { return }
        let placement = Self.placement(
            selection: rect, word: request.isWord, pointer: pointer, visible: screen.visibleFrame
        )
        let panel = host ?? makeHost()
        host = panel
        // Keep the window itself clear. A colored window background can bleed into the popover material.
        panel.contentView?.layer?.backgroundColor = placement.highlight
            ? NSColor.systemYellow.withAlphaComponent(0.23).cgColor : nil
        panel.setFrame(placement.anchor, display: false)
        panel.orderFrontRegardless()
        guard let view = panel.contentView else { return }
        let result = TogTranslation()
        translation = result
        result.show(
            request, dictionary: dictionary, preferences: preferences, from: view, placement: placement
        ) { [weak self, weak result] in
            guard let self, let result, translation === result else { return }
            dismiss()
        }
        if request.isWord { pronounceIfEnabled(request.text) }
    }

    private func pronounceIfEnabled(_ word: String) {
        if TogPreferences.autoPlayAudio, word.range(of: #"^[a-zA-Z'’‐‑-]+$"#, options: .regularExpression) != nil {
            let utterance = AVSpeechUtterance(string: word)
            utterance.voice = AVSpeechSynthesisVoice(language: TogPreferences.british ? "en-GB" : "en-US")
            let synthesizer = speech ?? AVSpeechSynthesizer()
            speech = synthesizer
            synthesizer.speak(utterance)
        }
    }

    private func makeHost() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentView?.wantsLayer = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.transient, .ignoresCycle, .moveToActiveSpace, .fullScreenAuxiliary]
        return panel
    }
}
