// DJ Mantra (Mac, Swift): Marko's DJ app written new in Swift for the M processors (Marko, 11.12.2026: "my DJ app, convert it
// to Swift ... apply the skin which looks like 6 ... the same features but from my own code"). It grows version by version
// towards DJ Mantra's features (SECTIONS, AutoMix, Phrasing, Room EQ, TIDAL ...); v1 = two decks, waveforms, CUE / PLAY /
// SYNC / key lock / pitch, 3-band EQ and filter, faders, crossfader, the music folder, the Hercules DJControl Mix Ultra.
// v2: SECTIONS (ported from the Android app), the djay 6 style library (sources, previews, load modes, drag and drop),
// the turntable's file picker, two skins (Mac / Android laid out like the Mix Ultra). From v2 it lives in djmantra_app/mac:
// DJ Mantra is ONE app (Marko, 11.12.2026: "From now on it is one app, not separate app").
import AppKit
import SwiftUI

let VERSION = 17
let APP_NAME = "DJ Mantra"

@main
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    static func main() { let app = NSApplication.shared; let d = AppDelegate(); app.delegate = d; app.setActivationPolicy(.regular); app.run() }

    func applicationDidFinishLaunching(_ n: Notification) {
        _ = DJEngine.shared
        Midi.shared.start()
        Api.shared.start()
        DjayLibrary.shared.load()
        titleBarDoubleClick()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1360, height: 900),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = APP_NAME
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 1100, height: 760)
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(red: 0.035, green: 0.04, blue: 0.055, alpha: 1)
        window.contentView = NSHostingView(rootView: MainView().padding(.top, 18))
        window.delegate = self; window.setFrameAutosaveName("DJMantraMain")
        // Marko, 12.12.2026: the DJ app lives on the BenQ, never on the MacBook display. It always opens filling the largest display.
        if let big = NSScreen.screens.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) {
            window.setFrame(big.visibleFrame, display: true)
        } else { window.center() }
        window.makeKeyAndOrderFront(nil)
        let menu = NSMenu(); let item = NSMenuItem(); menu.addItem(item)
        let sub = NSMenu()
        sub.addItem(withTitle: "Choose Music Folder…", action: #selector(chooseFolder), keyEquivalent: "o")
        sub.addItem(withTitle: "Check for Updates…", action: #selector(checkUpdates), keyEquivalent: "")
        sub.addItem(.separator())
        sub.addItem(withTitle: "Quit \(APP_NAME)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.submenu = sub
        let edit = NSMenuItem(); menu.addItem(edit); let em = NSMenu(title: "Edit")
        for (t, s, k) in [("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] { em.addItem(withTitle: t, action: Selector(s), keyEquivalent: k) }
        edit.submenu = em; NSApp.mainMenu = menu
        NSApp.activate(ignoringOtherApps: true)
        enforceOneTitle()
        keys()
        // test start (side-by-side with the djay 6 reference): DJ Mantra --loadA <file> --loadB <file>
        let args = CommandLine.arguments
        for (flag, deck) in [("--loadA", 0), ("--loadB", 1)] {
            if let k = args.firstIndex(of: flag), k + 1 < args.count { Library.shared.load(URL(fileURLWithPath: args[k + 1]), deck: deck) }
        }
        Updater.checkAtStart()
    }

    @objc func chooseFolder() { Library.shared.choose() }
    @objc func checkUpdates() { Updater.checkAtStart(delay: 0, manual: true) }

    /// keyboard, when no text field has the focus: Q / W = cue / play A, O / P = cue / play B, Space = play the deck under way
    /// double click on the top bar: what macOS is set to do (Maximize or Minimize). The content covers the title bar
    /// (fullSizeContentView), so the system never sees that double click (found 12.12.2026).
    func titleBarDoubleClick() {
        NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] ev in
            guard ev.clickCount == 2, let w = ev.window, w === self?.window, !w.styleMask.contains(.fullScreen),
                  ev.locationInWindow.y > w.frame.height - 22, ev.locationInWindow.x > 76 else { return ev }
            let act = UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "Maximize"
            if act == "Minimize" { w.performMiniaturize(nil) } else if act != "None" { w.performZoom(nil) }
            return nil
        }
    }

    func keys() {
        // djay Pro's Default keyboard set (Shortcuts.swift)
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { ev in
            Shortcuts.handle(ev, down: ev.type == .keyDown) ? nil : ev
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
    /// One title only (MANTRA_MANIFEST one-title-only.md)
    func enforceOneTitle() { window?.titleVisibility = .hidden }
    func windowDidBecomeKey(_ n: Notification) { enforceOneTitle() }
    func windowDidResize(_ n: Notification) { enforceOneTitle() }
    func windowDidEnterFullScreen(_ n: Notification) { enforceOneTitle() }
    func windowDidExitFullScreen(_ n: Notification) { enforceOneTitle() }
}
