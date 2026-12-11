// Shortcuts.swift: djay Pro's Default keyboard shortcut set, from its manual (settings/keyboard-mouse, 11.12.2026), for every
// action DJ Mantra has. Marko: "everything what's in the manual should apply to also my software". Actions DJ Mantra does not
// have yet (FX, sampler, reverse, key matching, automix points, monitor) are left out of the table until they are built.
// Table line: <target> <modifiers> <key> <action>. Targets: 0 deck 1, 1 deck 2, m mixer, g general, l library.
// Modifiers: - none, s shift, c control, a option, m command (several in one word).
import AppKit

enum Shortcuts {
    static let table = """
    0 - 1 play
    0 - 2 sync
    0 - 3 jumpback
    0 - 4 jumpfwd
    0 - a autoloop
    0 - d loopout
    0 - s loopin
    0 - e cue:1
    0 - q startcue
    0 - r cue:2
    0 - t cue:3
    0 - w cue:0
    0 sm d double
    0 s 2 matchkey
    0 sa a reset
    0 sa q clearcues
    0 c 1 roll:0.0625
    0 c 2 roll:0.125
    0 c 3 roll:0.25
    0 c 4 roll:0.5
    0 c 5 roll:1
    0 c a gain-
    0 c q gain+
    0 c c killmid
    0 c d mid-
    0 c e mid+
    0 c f high-
    0 c r high+
    0 c s low-
    0 c w low+
    0 c v killhigh
    0 c x killlow
    0 ac 3 tempo-
    0 ac 4 tempo+
    0 ac 5 keylock
    0 a 2 downbeat
    0 a 3 bend-
    0 a 4 bend+
    0 a a reloop
    0 a d loopdouble
    0 a e setcue:1
    0 a q setstart
    0 a r setcue:2
    0 a s loophalf
    0 a t setcue:3
    0 a w setcue:0
    0 am 2 tap
    1 - 0 play
    1 - 9 sync
    1 - 7 jumpback
    1 - 8 jumpfwd
    1 - i cue:1
    1 - j loopin
    1 - k loopout
    1 - l autoloop
    1 - o cue:0
    1 - p startcue
    1 - u cue:2
    1 - y cue:3
    1 sm j double
    1 s 9 matchkey
    1 sa l reset
    1 sa p clearcues
    1 c 0 roll:0.0625
    1 c 6 roll:0.125
    1 c 7 roll:0.25
    1 c 8 roll:0.5
    1 c 9 roll:1
    1 c b killlow
    1 c h low-
    1 c i mid+
    1 c j mid-
    1 c k high-
    1 c l gain-
    1 c m killhigh
    1 c n killmid
    1 c o high+
    1 c p gain+
    1 c u low+
    1 ac 6 keylock
    1 ac 7 tempo-
    1 ac 8 tempo+
    1 a 7 bend-
    1 a 8 bend+
    1 a 9 downbeat
    1 a i setcue:1
    1 a j loophalf
    1 a k loopdouble
    1 a l reloop
    1 a o setcue:0
    1 a p setstart
    1 a u setcue:2
    1 a y setcue:3
    1 am 9 tap
    1 - y cue:3
    m - = volup
    m s = volup
    m - - voldown
    m - f cut
    m - left transleft
    m - right transright
    m m up transmid
    m cs left xleft
    m cs up xmid
    m cs right xright
    m ms left xleft
    m ms up xmid
    m ms right xright
    m ms return transother
    m c left stepleft
    m c right stepright
    m ac x kill1
    m ac m kill2
    m a z killactive
    g - space playactive
    l m left load:0
    l m right load:1
    """

    /// US key positions (the keys keep their place on other layouts, as djay's do)
    static let codes: [UInt16: String] = [
        0: "a", 1: "s", 2: "d", 3: "f", 4: "h", 5: "g", 6: "z", 7: "x", 8: "c", 9: "v", 11: "b", 12: "q", 13: "w", 14: "e", 15: "r",
        16: "y", 17: "t", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0",
        31: "o", 32: "u", 34: "i", 35: "p", 36: "return", 37: "l", 38: "j", 40: "k", 45: "n", 46: "m", 49: "space",
        123: "left", 124: "right", 125: "down", 126: "up"]

    struct Row { let target: String; let act: String }
    // the first line of a key wins (the table has no clashes: deck 1 and deck 2 use different keys)
    static let byDeck: [String: Row] = {
        var d: [String: Row] = [:]
        for line in table.split(separator: "\n") {
            let p = line.split(separator: " ").map(String.init)
            guard p.count == 4 else { continue }
            let k = mods(p[1]) + "|" + p[2]
            if d[k] == nil { d[k] = Row(target: p[0], act: p[3]) }
        }
        return d
    }()
    static func mods(_ m: String) -> String { m == "-" ? "" : String(m.sorted()) }

    static func key(_ e: NSEvent) -> String? {
        guard let ch = codes[e.keyCode] else { return nil }
        let f = e.modifierFlags
        var m = ""
        if f.contains(.shift) { m += "s" }
        if f.contains(.control) { m += "c" }
        if f.contains(.option) { m += "a" }
        if f.contains(.command) { m += "m" }
        return String(m.sorted()) + "|" + ch
    }

    static var held: [UInt16: () -> Void] = [:]          // actions to undo on key up (loop roll)

    /// returns true when the key was ours
    static func handle(_ e: NSEvent, down: Bool) -> Bool {
        if !down {
            if let undo = held.removeValue(forKey: e.keyCode) { undo(); return true }
            return false
        }
        let r = NSApp.keyWindow?.firstResponder
        if r is NSText { return false }
        guard let k = key(e), let row = byDeck[k] else { return false }
        let plainArrow = (k == "|left" || k == "|right")
        if plainArrow && r is NSTableView { return false }                  // arrows move through the list first
        let repeatable = ["bend-", "bend+", "volup", "voldown", "stepleft", "stepright", "tempo-", "tempo+", "gain-", "gain+", "low-", "low+", "mid-", "mid+", "high-", "high+"]
        if e.isARepeat && !repeatable.contains(row.act) { return true }
        return run(row.act, target: row.target, code: e.keyCode)
    }

    /// one action of the table (also the API's /do): target "0" deck 1, "1" deck 2, anything else mixer, general or library.
    /// `code` is the key whose release ends a loop roll; nil = the API, the roll ends after `rollHold` seconds.
    @discardableResult
    static func run(_ act: String, target: String, code: UInt16? = nil, rollHold: Double = 1) -> Bool {
        let en = DJEngine.shared
        func deck() -> Deck? { target == "0" ? en.decks[0] : (target == "1" ? en.decks[1] : nil) }
        if let d = deck() {
            switch act {
            case "play": d.togglePlay()
            case "sync": if d.synced { d.synced = false } else { en.sync(d) }
            case "jumpback": d.beatJump(-1)
            case "jumpfwd": d.beatJump(1)
            case "autoloop": d.toggleLoop()
            case "loopin": d.loopInPress()
            case "loopout": d.loopOutPress()
            case "startcue": d.cuePress()
            case "setstart": d.setMixIn()
            case "double": let o = en.other(d); if let u = o.url { Library.shared.load(u, deck: d.id); d.seek(to: o.time); if o.playing { d.play() } }
            case "reset": d.resetSliders()
            case "clearcues": d.clearCues()
            case "gain-": d.step(\.gain, -0.04)
            case "gain+": d.step(\.gain, 0.04)
            case "low-": d.step(\.low, -0.05)
            case "low+": d.step(\.low, 0.05)
            case "mid-": d.step(\.mid, -0.05)
            case "mid+": d.step(\.mid, 0.05)
            case "high-": d.step(\.high, -0.05)
            case "high+": d.step(\.high, 0.05)
            case "killlow": d.kill("low", \.low)
            case "killmid": d.kill("mid", \.mid)
            case "killhigh": d.kill("high", \.high)
            case "tempo-": d.tempoStep(-0.1)
            case "tempo+": d.tempoStep(0.1)
            case "keylock": d.keyLock.toggle()
            case "downbeat": d.setDownbeat()
            case "bend-": d.nudge(-3)
            case "bend+": d.nudge(3)
            case "reloop": d.reloop()
            case "loopdouble": d.loopDouble()
            case "loophalf": d.loopHalf()
            case "tap": d.tap()
            case "matchkey": d.matchKey()
            case "keyup": d.shiftKey(1)
            case "keydown": d.shiftKey(-1)
            default:
                if act.hasPrefix("cue:"), let i = Int(act.dropFirst(4)) { d.cueJump(i) }
                else if act.hasPrefix("setcue:"), let i = Int(act.dropFirst(7)) { d.setCuePoint(i) }
                else if act.hasPrefix("roll:"), let b = Double(act.dropFirst(5)) {
                    d.rollStartLoop(b)
                    if let c = code { held[c] = { d.rollEnd() } }
                    else { DispatchQueue.main.asyncAfter(deadline: .now() + rollHold) { d.rollEnd() } }
                } else { return false }
            }
        } else {
            switch act {
            case "volup": en.master = min(1, en.master + 0.04)
            case "voldown": en.master = max(0, en.master - 0.04)
            case "cut": en.jump(to: en.crossfader < 0.5 ? 1 : 0)
            case "transleft": en.transition(to: 0)
            case "transright": en.transition(to: 1)
            case "transmid": en.transition(to: 0.5)
            case "transother": en.transition(to: en.active.id == 0 ? 1 : 0)
            case "xleft": en.jump(to: 0)
            case "xmid": en.jump(to: 0.5)
            case "xright": en.jump(to: 1)
            case "stepleft": en.jump(to: max(0, en.crossfader - 0.1))
            case "stepright": en.jump(to: min(1, en.crossfader + 0.1))
            case "kill1": en.decks[0].kill("vol", \.volume)
            case "kill2": en.decks[1].kill("vol", \.volume)
            case "killactive": en.active.kill("vol", \.volume)
            case "playactive": en.active.togglePlay()
            default:
                if act.hasPrefix("load:"), let i = Int(act.dropFirst(5)), let s = Library.shared.selected { Library.shared.load(s, deck: i) }
                else { return false }
            }
        }
        Midi.shared.leds()
        return true
    }
}
