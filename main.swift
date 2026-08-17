import AppKit
import Foundation

// WhatSound — menu bar app listing which app made each alert sound.
//
// Tails `log stream` for usernoted notification presentations that include
// the "sound" presentation option, and keeps the most recent ones in a
// ring buffer. Reverse chronological, newest first.

let MAX_ENTRIES = 60
let BACKFILL_WINDOW = "2h"

struct SoundEvent {
    let time: String        // HH:MM:SS
    let date: Date
    let bundleID: String
    let uuid: String
}

func friendlyName(_ bundleID: String) -> String {
    let table: [String: String] = [
        "com.microsoft.teams2": "Microsoft Teams",
        "com.hnc.Discord": "Discord",
        "com.anthropic.claudefordesktop": "Claude",
        "org.whispersystems.signal-desktop": "Signal",
        "com.apple.MobileSMS": "Messages",
        "com.apple.iCal": "Calendar",
        "com.apple.mail": "Mail",
        "com.apple.reminders": "Reminders",
        "com.apple.facetime": "FaceTime",
        "com.apple.Passbook": "Wallet",
        "com.apple.news": "News",
        "com.apple.findmy": "Find My",
        "com.apple.corespotlight": "Spotlight",
        "inbox.getthread.com": "Thread",
        "us.zoom.xos": "Zoom",
        "com.spotify.client": "Spotify",
        "com.tinyspeck.slackmacgap": "Slack",
    ]
    if let n = table[bundleID] { return n }
    if bundleID.hasPrefix("com.microsoft.edgemac.app.") { return "Edge web app" }
    if bundleID.hasPrefix("com.apple.mdmclient") { return "Device Management" }
    // Fall back to the app's real display name if macOS knows the bundle.
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
        return FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: "")
    }
    return bundleID
}

func appIcon(_ bundleID: String) -> NSImage? {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
    else { return nil }
    let icon = NSWorkspace.shared.icon(forFile: url.path)
    icon.size = NSSize(width: 16, height: 16)
    return icon
}

/// Pull `app:"..."`, `uuid:"..."` and the HH:MM:SS stamp out of one compact log line.
func parse(_ line: String) -> SoundEvent? {
    guard line.contains("Presenting"), line.contains("\"sound\"") else { return nil }

    func field(_ key: String) -> String? {
        guard let r = line.range(of: "\(key):\"") else { return nil }
        let rest = line[r.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        return String(rest[..<end])
    }
    guard let bundle = field("app"), let uuid = field("uuid") else { return nil }

    // compact style: "2026-08-17 19:17:20.123 Df usernoted[...]"
    let parts = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
    guard parts.count >= 2 else { return nil }
    let stamp = String(parts[1])
    let hhmmss = String(stamp.prefix(8))

    return SoundEvent(time: hhmmss, date: Date(), bundleID: bundle, uuid: uuid)
}

final class Controller: NSObject, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var events: [SoundEvent] = []
    private var seen = Set<String>()
    private var task: Process?

    func start() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            // Echo the app icon's propagating-arcs mark; fall back down the
            // list if a symbol is missing on this OS version.
            let candidates = ["dot.radiowaves.right", "waveform", "bell.badge"]
            for name in candidates {
                if let img = NSImage(systemSymbolName: name,
                                     accessibilityDescription: "WhatSound") {
                    img.isTemplate = true
                    button.image = img
                    break
                }
            }
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        backfill()
        startStream()
    }

    /// Seed the list from recent history so the menu isn't empty on launch.
    private func backfill() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/log")
            p.arguments = ["show", "--last", BACKFILL_WINDOW,
                           "--predicate", "process == \"usernoted\"",
                           "--style", "compact"]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = FileHandle.nullDevice
            do { try p.run() } catch { return }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            guard let text = String(data: data, encoding: .utf8) else { return }
            let parsed = text.split(separator: "\n").compactMap { parse(String($0)) }
            DispatchQueue.main.async { parsed.forEach { self?.add($0) } }
        }
    }

    private func startStream() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        p.arguments = ["stream",
                       "--predicate", "process == \"usernoted\"",
                       "--style", "compact"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice

        var carry = Data()
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else { return }
            carry.append(chunk)
            while let nl = carry.firstIndex(of: 0x0A) {
                let lineData = carry[carry.startIndex..<nl]
                carry = carry[carry.index(after: nl)...]
                guard let line = String(data: lineData, encoding: .utf8),
                      let ev = parse(line) else { continue }
                DispatchQueue.main.async { self?.add(ev) }
            }
        }
        do { try p.run() } catch { return }
        task = p
    }

    private func add(_ ev: SoundEvent) {
        guard !seen.contains(ev.uuid) else { return }
        seen.insert(ev.uuid)
        events.append(ev)
        if events.count > MAX_ENTRIES {
            let overflow = events.count - MAX_ENTRIES
            let dropped = Array(events.prefix(overflow))
            events.removeFirst(overflow)
            dropped.forEach { seen.remove($0.uuid) }
        }
    }

    // MARK: menu

    func menuWillOpen(_ menu: NSMenu) {
        menu.removeAllItems()

        if events.isEmpty {
            let empty = NSMenuItem(title: "No sounds yet", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            for ev in events.reversed() {                    // newest first
                let item = NSMenuItem(
                    title: "\(ev.time)   \(friendlyName(ev.bundleID))",
                    action: #selector(reveal(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = ev.bundleID
                item.image = appIcon(ev.bundleID)
                let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
                item.attributedTitle = NSAttributedString(
                    string: item.title, attributes: [.font: font])
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())
        let clear = NSMenuItem(title: "Clear List", action: #selector(clear), keyEquivalent: "k")
        clear.target = self
        menu.addItem(clear)
        let quit = NSMenuItem(title: "Quit WhatSound", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    /// Clicking an entry brings that app forward, so you can go deal with it.
    @objc private func reveal(_ sender: NSMenuItem) {
        guard let bundle = sender.representedObject as? String,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)
        else { return }
        NSWorkspace.shared.openApplication(at: url,
                                           configuration: NSWorkspace.OpenConfiguration())
    }

    @objc private func clear() { events.removeAll(); seen.removeAll() }

    @objc private func quit() {
        task?.terminate()
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)          // menu bar only, no Dock icon
let controller = Controller()
controller.start()
app.run()
