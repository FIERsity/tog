import AppKit
import SwiftUI

/// Size once from the selection. As translations arrive the arrow stays on the
/// same screen coordinate and only the free edge of the popover can grow.
enum LookupLayout {
    static func paneHeight(for input: LookupRequest, count: Int, available: CGFloat) -> CGFloat? {
        guard (2 ... 3).contains(count),
              input.text.utf8.count >= 108 || input.text.prefix(108).filter(\.isNewline).count >= 2 else { return nil }
        let height = floor((available - 10 * CGFloat(count - 1)) / CGFloat(count))
        return height >= 68 ? min(134, height) : nil
    }

    static func size(_ input: LookupRequest, limit: CGSize) -> CGSize {
        guard !input.tooLong, !input.text.contains(where: \.isNewline) else { return limit }
        let font = NSFont.systemFont(ofSize: input.isWord ? 21 : 14)
        let textWidth = (input.text as NSString).size(withAttributes: [.font: font]).width
        let width = input.isWord ? max(292, textWidth + 158) : max(284, textWidth + 66)
        return CGSize(width: min(limit.width, ceil(width)), height: limit.height)
    }
}

/// Do not hide pending requests or fold one engine into another while still
/// streaming. The first occurrence determines the row's identity and position.
struct TranslationRow: Identifiable {
    let id: TranslationEngine
    private(set) var engines: [TranslationEngine]

    static func group(
        _ order: [TranslationEngine], results: [TranslationEngine: TranslationBatch.State], merge: Bool
    ) -> [Self] {
        var rows: [Self] = []
        var matches: [Data: Int] = [:]
        for engine in order {
            if merge, case let .finished(value) = results[engine] {
                let key = Data(value.utf8)
                if let index = matches[key] {
                    rows[index].engines.append(engine)
                    continue
                }
                matches[key] = rows.count
            }
            rows.append(Self(id: engine, engines: [engine]))
        }
        return rows
    }
}

/// SF Symbols stay in the layout even when the pointer is elsewhere.
struct LookupIconStyle: ButtonStyle {
    var active = false

    func makeBody(configuration: Configuration) -> some View {
        Icon(configuration: configuration, active: active)
    }

    private struct Icon: View {
        let configuration: ButtonStyleConfiguration
        let active: Bool
        @State private var hovered = false
        @Environment(\.isFocused) private var focused
        @Environment(\.colorSchemeContrast) private var contrast
        @Environment(\.accessibilityReduceMotion) private var reducedMotion

        var body: some View {
            let highlighted = hovered || focused || configuration.isPressed
            configuration.label
                .font(.system(size: 12, weight: .regular))
                .frame(width: 23, height: 23)
                .foregroundStyle(active ? Color.accentColor : Color.primary)
                .opacity(active || highlighted || contrast == .increased ? 1 : 0.48)
                .background {
                    if highlighted {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(configuration.isPressed ? 0.16 : 0.08))
                    }
                }
                .contentShape(Rectangle())
                .onHover { hovered = $0 }
                .animation(reducedMotion ? nil : .easeOut(duration: 0.12), value: highlighted)
        }
    }
}
