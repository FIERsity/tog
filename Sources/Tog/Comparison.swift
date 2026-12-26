import Combine
import Foundation
import NaturalLanguage
import SwiftUI

extension TranslationEngine {
    var identifier: String {
        switch self {
        case .youdao: "youdao"
        case .google: "google"
        case let .magpie(id): "magpie/" + id
        }
    }

    init?(identifier: String) {
        switch identifier {
        case "youdao": self = .youdao
        case "google": self = .google
        default:
            let prefix = "magpie/"
            guard identifier.hasPrefix(prefix), identifier.count > prefix.count else { return nil }
            self = .magpie(String(identifier.dropFirst(prefix.count)))
        }
    }

    var modelName: String {
        guard case let .magpie(id) = self else { return title }
        let name = id.split(separator: "/", maxSplits: 1).last.map(String.init) ?? id
        return name.split(separator: "-").map { component in
            switch component.lowercased() {
            case "deepseek": return "DeepSeek"
            case "gpt": return "GPT"
            case "glm": return "GLM"
            default: return component.prefix(1).uppercased() + component.dropFirst()
            }
        }.joined(separator: " ")
    }

    func displayName(in engines: [Self]) -> String {
        guard case let .magpie(id) = self else { return title }
        if engines.contains(where: { $0 != self && $0.modelName == modelName }) { return id }
        return modelName
    }
}

extension EnginePreferences {
    /// A saved list is independent of the default translator. Never silently add a
    /// destination to an enabled comparison when the user changes the default.
    var comparison: [TranslationEngine] {
        guard let saved = defaults.stringArray(forKey: "tog.comparison.engines") else {
            return [current] + choices.filter { $0 != current }.prefix(1)
        }
        var seen = Set<TranslationEngine>()
        return saved.compactMap(TranslationEngine.init(identifier:)).filter {
            ($0 != .google || googleConfigured) && seen.insert($0).inserted
        }
    }

    /// Let a single lookup use any configured model without changing the default.
    var lookupChoices: [TranslationEngine] {
        let configured = choices
        return configured + comparison.filter { !configured.contains($0) }
    }

    var compareByDefault: Bool {
        defaults.bool(forKey: "tog.comparison.enabled") && comparison.count >= 2
    }

    func setComparison(_ engines: [TranslationEngine]) {
        defaults.set(engines.map(\.identifier), forKey: "tog.comparison.engines")
        if comparison.count < 2 { defaults.set(false, forKey: "tog.comparison.enabled") }
    }

    /// Drop offsets refer to the list before removal. Ignore stale drags if a menu
    /// action changed the order while the settings window was still open.
    func moveComparison(_ snapshot: [TranslationEngine], from rows: IndexSet, to offset: Int) {
        guard snapshot == comparison, !rows.isEmpty, rows.allSatisfy(snapshot.indices.contains),
              (0 ... snapshot.count).contains(offset) else { return }
        var list = snapshot
        list.move(fromOffsets: rows, toOffset: offset)
        if list != snapshot { setComparison(list) }
    }

    func toggleComparison(_ engine: TranslationEngine) {
        var list = comparison
        if list.contains(engine) {
            list.removeAll { $0 == engine }
        } else {
            list.append(engine)
        }
        setComparison(list)
    }

    func setCompareByDefault(_ enabled: Bool) {
        let list = comparison
        setComparison(list)
        defaults.set(enabled && list.count >= 2, forKey: "tog.comparison.enabled")
    }
}

/// One session per popover. Requests are keyed by full model ID, never by provider
/// or by their completion order. Switching views preserves any overlapping work.
@MainActor
final class TranslationBatch: ObservableObject {
    enum State {
        case loading(String)
        case finished(String)
        case failed(Error)
    }

    let request: LookupRequest
    @Published private(set) var word: TogWord?
    @Published private(set) var results: [TranslationEngine: State] = [:]
    typealias Partial = @MainActor @Sendable (String) -> Void
    typealias ProviderFactory = (TranslationEngine, @escaping Partial) -> any TranslationProvider

    private let makeProvider: ProviderFactory
    private let dictionary: any DictionaryProvider
    private var tasks: [TranslationEngine: Task<Void, Never>] = [:]
    private var closed = false
    private var attempts: [TranslationEngine: UUID] = [:]
    private var deadlines: [TranslationEngine: Task<Void, Never>] = [:]
    private let timeout: Duration
    private let cache: TranslationCache?
    private let generation: Int

    init(
        request: LookupRequest,
        dictionary: any DictionaryProvider,
        cache: TranslationCache? = nil,
        timeout: Duration = .seconds(35),
        makeProvider: @escaping ProviderFactory = { engine, partial in
            if case let .magpie(id) = engine { return MagpieTranslator(model: id, onPartial: partial) }
            return engine
        }
    ) {
        self.cache = cache
        self.generation = cache?.generation ?? 0
        self.timeout = timeout
        self.makeProvider = makeProvider
        self.request = request
        self.dictionary = dictionary
    }

    /// Always consult the local dictionary before reusing or requesting an online result.
    func lookupWord(fallback: TranslationEngine?) async {
        guard request.isWord, !closed, !Task.isCancelled, word == nil else { return }
        let entry = await request.localEntry(in: dictionary)
        guard !closed, !Task.isCancelled, word == nil else { return }
        word = entry
        if let fallback, request.target == .simplifiedChinese,
           entry.meanings.range(of: #"\p{Han}"#, options: .regularExpression) == nil {
            show([fallback], onlineWord: true)
        }
    }

    func show(_ engines: [TranslationEngine], onlineWord: Bool = false) {
        guard !closed, !request.tooLong, !request.isWord || (onlineWord && engines.count == 1) else { return }
        for engine in Array(tasks.keys) where !engines.contains(engine) {
            deadlines.removeValue(forKey: engine)?.cancel()
            tasks.removeValue(forKey: engine)?.cancel()
            results[engine] = nil
        }
        for engine in engines where results[engine] == nil {
            if let text = cache?.value(for: TranslationCache.Key(request, engine: engine)) {
                results[engine] = .finished(text)
            } else {
                start(engine)
            }
        }
    }

    func retry(_ engine: TranslationEngine) {
        guard !closed, case .failed = results[engine] else { return }
        start(engine)
    }

    func close() {
        closed = true
        tasks.values.forEach { $0.cancel() }
        tasks.removeAll()
        deadlines.values.forEach { $0.cancel() }
        deadlines.removeAll()
    }

    private func start(_ engine: TranslationEngine) {
        let request = request
        let dictionary = dictionary
        results[engine] = .loading("")
        // A queued stream callback can outlive cancellation, even after a retry.
        let attempt = UUID()
        attempts[engine] = attempt
        let provider = makeProvider(engine) { [weak self] text in
            guard !Task.isCancelled, let self, !closed, attempts[engine] == attempt,
                  case .loading = results[engine] else { return }
            results[engine] = .loading(text)
        }
        deadlines[engine] = Task { [weak self, timeout] in
            do { try await Task.sleep(for: timeout) } catch { return }
            guard !Task.isCancelled, let self, !closed, let task = tasks.removeValue(forKey: engine) else { return }
            task.cancel()
            deadlines[engine] = nil
            results[engine] = .failed(URLError(.timedOut))
        }
        tasks[engine] = Task { [weak self] in
            let coordinator = TranslationCoordinator(dictionary: dictionary, translator: provider)
            do {
                let response = try await coordinator.query(request, onlineWord: request.isWord)
                guard !Task.isCancelled, case let .translation(value) = response else { return }
                guard let self, !closed else { return }
                cache?.insert(value, for: TranslationCache.Key(request, engine: engine), generation: generation)
                results[engine] = .finished(value)
            } catch {
                guard !Task.isCancelled else { return }
                self?.results[engine] = .failed(error)
            }
            self?.deadlines.removeValue(forKey: engine)?.cancel()
            self?.tasks[engine] = nil
        }
    }
}
