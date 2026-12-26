//
//  TogApp.swift
//  Tog
//

import AppKit
import Darwin
import Magnet
import SelectedTextKit

// MARK: - TogPreferences

// Keep the preferences of the original personal build.
enum TogPreferences {
    static var autoPlayAudio: Bool {
        get { UserDefaults.standard.bool(forKey: "EZConfiguration_kAutoPlayAudioKey") }
        set { UserDefaults.standard.set(newValue, forKey: "EZConfiguration_kAutoPlayAudioKey") }
    }

    static var british: Bool { UserDefaults.standard.integer(forKey: "EZConfiguration_kPronunciationKey") == 1 }
}

// MARK: - TogApp

/// The personal build starts only a menu extra and a single explicit selection shortcut.
@main
@MainActor
final class TogApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    // MARK: Internal

    static func main() {
        // LSUIElement applications can also be launched directly or from a second copy.
        // Keep this lock for the process lifetime, including across a crash or force quit.
        guard let directory = try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        ).appendingPathComponent("Tog", isDirectory: true) else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            NSLog("Tog could not create its application support directory.")
            return
        }
        let lockPath = directory.appendingPathComponent("instance.lock").path
        let lock = Darwin.open(lockPath, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard lock >= 0 else { return }
        defer { Darwin.close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { return }
        let app = NSApplication.shared
        let delegate = TogApp()
        delegate.statusURL = directory.appendingPathComponent("status.json")
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let image = Bundle.main.url(forResource: "Dog", withExtension: "png").flatMap(NSImage.init(contentsOf:))
        image?.size = NSSize(width: 24, height: 24)
        image?.isTemplate = true
        item.button?.imagePosition = .imageLeading
        item.button?.image = image
        if image == nil { item.button?.title = "Tog" }
        item.button?.toolTip = "Tog"
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        registerShortcut()
        if lastStatus?.accessibility == false { watchForApproval() }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        if !checkAccess() {
            menu.addItem(withTitle: String(localized: "tog.permission_hint"), action: nil, keyEquivalent: "")
            add("tog.permission", to: menu, action: #selector(requestAccess))
        }
        let query = add("tog.query", to: menu, action: #selector(querySelection))
        if hotKey != nil {
            query.keyEquivalent = alternate ? "d" : "a"
            query.keyEquivalentModifierMask = alternate ? .option : .control
        } else {
            add("tog.unavailable", to: menu, action: #selector(registerShortcut))
        }
        translationMenu.append(to: menu)
        let shortcut = menu.addItem(withTitle: String(localized: "tog.shortcut"), action: nil, keyEquivalent: "")
        let keys = NSMenu()
        shortcut.submenu = keys
        for (index, label) in ["⌃A", "⌥D"].enumerated() {
            let row = keys.addItem(withTitle: label, action: #selector(chooseShortcut(_:)), keyEquivalent: "")
            row.target = self
            row.tag = index
            row.state = alternate == (index == 1) ? .on : .off
        }
        add("tog.speech", to: menu, action: #selector(toggleSpeech)).state =
            TogPreferences.autoPlayAudio ? .on : .off
        menu.addItem(.separator())
        add("tog.settings_menu", to: menu, action: #selector(showSettings)).keyEquivalent = ","
        let about = menu.addItem(withTitle: String(localized: "tog.about"), action: nil, keyEquivalent: "")
        let info = NSMenu()
        about.submenu = info
        info.addItem(withTitle: "Tog " + version + " (" + build + ")", action: nil, keyEquivalent: "")
        add("tog.reveal", to: info, action: #selector(revealApplication))
        menu.addItem(
            withTitle: String(localized: "tog.quit"),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
    }

    // MARK: Private

    private struct Status: Codable, Equatable {
        let pid: Int32
        let accessibility: Bool
        let shortcut: Bool
    }

    private var statusURL: URL?
    private var lastStatus: Status?
    private var approval: Task<(), Never>?
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let translationMenu = TranslationMenu()
    private let lookup = SelectionLookup()
    private lazy var settings = TogSettingsWindow(engines: translationMenu) { [weak self] value in
        self?.setShortcut(alternate: value)
    } requestAccess: { [weak self] in
        self?.requestAccess()
    }

    @objc private func showSettings() {
        pending?.cancel()
        pending = nil
        lookup.dismiss()
        settings.show()
    }

    private var alternate = UserDefaults.standard.bool(forKey: "tog.alternate")
    private var hotKey: HotKey?
    private var pending: Task<(), Never>?

    @discardableResult
    private func add(_ key: String.LocalizationValue, to menu: NSMenu, action: Selector) -> NSMenuItem {
        let row = menu.addItem(withTitle: String(localized: key), action: action, keyEquivalent: "")
        row.target = self
        return row
    }

    @objc
    private func registerShortcut() {
        hotKey?.unregister()
        hotKey = nil
        let combo = alternate ? KeyCombo(key: .d, cocoaModifiers: .option) : KeyCombo(key: .a, cocoaModifiers: .control)
        guard let combo else { return }
        let key = HotKey(identifier: "tog.select", keyCombo: combo) { [weak self] _ in
            Task { @MainActor in self?.toggleLookup() }
        }
        if key.register() { hotKey = key }
        _ = checkAccess()
    }

    @objc
    private func chooseShortcut(_ sender: NSMenuItem) {
        setShortcut(alternate: sender.tag == 1)
    }

    private func setShortcut(alternate value: Bool) {
        alternate = value
        UserDefaults.standard.set(alternate, forKey: "tog.alternate")
        registerShortcut()
    }

    @objc
    private func toggleSpeech() {
        TogPreferences.autoPlayAudio.toggle()
    }

    @objc
    private func requestAccess() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        else { return }
        NSWorkspace.shared.open(url)
        watchForApproval()
    }

    @objc
    private func revealApplication() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    // Stop polling after setup. Later menu opens and shortcuts still check synchronously.
    private func watchForApproval() {
        approval?.cancel()
        approval = Task { [weak self] in
            for _ in 0 ..< 120 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, self?.checkAccess() == false else { return }
            }
        }
    }

    // A stale grant may still look enabled in Settings after an ad hoc rebuild.
    // Keep the source app focused and check again on every shortcut and menu open.
    private func checkAccess() -> Bool {
        let trusted = AXIsProcessTrusted()
        let status = Status(pid: getpid(), accessibility: trusted, shortcut: hotKey != nil)
        guard lastStatus != status else { return trusted }
        // The installer checks the PID to distinguish a fresh launch from a stale snapshot.
        if let statusURL, let data = try? JSONEncoder().encode(status) {
            do {
                try data.write(to: statusURL, options: .atomic)
                lastStatus = status
            } catch {
                NSLog("Tog could not write its startup status.")
            }
        }
        if let button = item.button {
            button.title = trusted ? (button.image == nil ? "Tog" : "") : String(localized: "tog.needs_access")
            button.toolTip = trusted ? "Tog" : String(localized: "tog.permission_hint")
        }
        return trusted
    }

    // A second press must never read the selection again, even during the AX round trip.
    private func toggleLookup() {
        guard pending == nil, !lookup.isPresented else {
            pending?.cancel()
            pending = nil
            lookup.dismiss()
            return
        }
        querySelection()
    }

    @objc
    private func querySelection() {
        pending?.cancel()
        pending = nil
        lookup.dismiss()
        guard checkAccess() else { return }
        guard let source = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              source != ProcessInfo.processInfo.processIdentifier else { return }
        let pointer = NSEvent.mouseLocation
        pending = Task { [weak self] in
            // A cancelled task can finish after a third press has started a new read.
            defer { if !Task.isCancelled { self?.pending = nil } }
            guard !Task.isCancelled else { return }
            let manager = SelectedTextManager.shared
            var result = try? await manager.getSelectedText(strategy: .accessibility)
            guard !Task.isCancelled,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == source else { return }
            // Use the source application's Copy menu when AX cannot supply the selection.
            let useBounds = result?.isEmpty == false
            if !useBounds { result = try? await manager.getSelectedText(strategy: .menuAction) }
            guard let self, !Task.isCancelled,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == source else { return }
            guard let text = result?.replacingOccurrences(of: "\u{fffc}", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
                NSSound.beep()
                return
            }
            var bounds: CGRect?
            if useBounds {
                bounds = await Task.detached(priority: .userInitiated) {
                    try? AXManager.shared.getSelectedTextFrame().rectValue
                }.value
            }
            guard !Task.isCancelled,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == source else { return }
            await lookup.showSelection(text, at: pointer, bounds: bounds, preferences: translationMenu.preferences)
        }
    }
}
