// Midi.swift: the Hercules DJControl Mix Ultra (USB or Bluetooth MIDI) through CoreMIDI.
// v25 (13.12.2026): a translation of DJ Mantra's Android mapping, res/controllers/Hercules DJControl Mix Ultra.midi.xml and
// Hercules-DJControl-Mix-Ultra-script.js, written from a capture of the real controller:
//   channels   0x90/0xB0 global, 0x93/0xB3 global + SHIFT, 0x91/0xB1 deck 1, 0x92/0xB2 deck 2, 0x94/0xB4 and 0x95/0xB5 their
//              SHIFT layers, 0x96 / 0x97 the pads of deck 1 / deck 2
//   deck notes 04 SHIFT, 05 SYNC, 06 CUE, 07 PLAY, 08 jog touch, 0C PFL, 0D LOAD; 0F-16 the pad mode buttons (HOT CUE, LOOP,
//              FX, NEURAL MIX; with SHIFT PITCH PLAY, BOUNCE LOOP, FX PADS, SAMPLER: the controller switches its mode itself)
//   knobs      14 bit (MSB n, LSB n + 0x20): 00 volume, 01 FILTER, 02 LOW, 03 MID, 04 HIGH, 08 tempo; 09 jog ring, 0A jog top
//   pads       note = mode base + pad (0-7), + 8 with SHIFT; bases 00 10 20 30 40 50 60 70
// What the Mac has differently (no FX units, no sampler, no headphone cue yet) is said where it is.
import CoreMIDI
import Foundation

final class Midi: ObservableObject {
    static let shared = Midi()
    @Published var connected: [String] = []
    private var client = MIDIClientRef()
    private var inPort = MIDIPortRef()
    private var outPort = MIDIPortRef()

    // MARK: the controller's state, per deck (index 0 / 1)

    static let modeBases: [String: Int] = ["hotcue": 0x00, "loop": 0x10, "fx": 0x20, "neural": 0x30,
                                           "pitchplay": 0x40, "bounce": 0x50, "fxpads": 0x60, "sampler": 0x70]
    static let modeButtons: [Int: String] = [0x0F: "hotcue", 0x10: "loop", 0x11: "fx", 0x12: "neural",
                                             0x13: "pitchplay", 0x14: "bounce", 0x15: "fxpads", 0x16: "sampler"]
    static let loopSizes: [Double] = [0.25, 0.5, 1, 2, 4, 8, 16, 32]
    static let rollSizes: [Double] = [0.0625, 0.125, 0.25, 0.5, 1, 2, 4, 8]
    static let pitchSteps = [-3, -2, -1, 0, 1, 2, 3, 4]

    /// after power-on the firmware is in HOT CUE mode
    @Published var mode = ["hotcue", "hotcue"]
    private var shift = [false, false]
    private var touched = [false, false]
    private var cuePreview = [false, false]
    private var padHeld = [-1, -1]          // a held roll / slice pad of the controller (LOOP+SHIFT, BOUNCE, the screen's modes)
    /// the beat lights (Android MixUltra.BEAT_LIGHTS; SHIFT + STEMS turns them off and on)
    var beatLights = true
    /// the lights as last sent: status << 8 | note -> value
    private var sent: [Int: UInt8] = [:]
    private var ledTimer: Timer?
    /// for the API and the tests: the last messages in and out, as hex
    private(set) var inLog: [String] = []
    private(set) var outLog: [String] = []
    private var quietUntil = Date.distantPast

    func start() {
        MIDIClientCreateWithBlock("DJ Mantra" as CFString, &client) { [weak self] _ in
            DispatchQueue.main.async { self?.connectAll() }      // a device came or went
        }
        MIDIInputPortCreateWithBlock(client, "in" as CFString, &inPort) { [weak self] list, _ in
            self?.read(list)
        }
        MIDIOutputPortCreate(client, "out" as CFString, &outPort)
        connectAll()
        ledTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.refresh(force: false) }
    }

    func connectAll() {
        var names: [String] = []
        for i in 0..<MIDIGetNumberOfSources() {
            let s = MIDIGetSource(i)
            MIDIPortConnectSource(inPort, s, nil)
            names.append(Midi.name(s))
        }
        let was = herculesConnected
        connected = names
        if herculesConnected && !was { hello() }
    }

    static func name(_ o: MIDIObjectRef) -> String {
        var cf: Unmanaged<CFString>?
        MIDIObjectGetStringProperty(o, kMIDIPropertyDisplayName, &cf)
        return (cf?.takeRetainedValue() as String?) ?? "MIDI"
    }
    static func isHercules(_ n: String) -> Bool { n.localizedCaseInsensitiveContains("DJControl") || n.localizedCaseInsensitiveContains("Hercules") }

    var herculesConnected: Bool { connected.contains { Midi.isHercules($0) } }

    private func read(_ list: UnsafePointer<MIDIPacketList>) {
        var p = list.pointee.packet
        for _ in 0..<list.pointee.numPackets {
            let bytes = withUnsafeBytes(of: p.data) { Array($0.prefix(Int(p.length))) }
            var i = 0
            while i + 3 <= bytes.count {
                let st = Int(bytes[i]), d1 = Int(bytes[i + 1]), d2 = Int(bytes[i + 2])
                if st & 0x80 == 0 { i += 1; continue }
                DispatchQueue.main.async { self.handle(st, d1, d2) }
                i += 3
            }
            p = MIDIPacketNext(&p).pointee
        }
    }

    static func ticks(_ v: Int) -> Int { v < 0x40 ? v : v - 0x80 }
    static func hex(_ b: [Int]) -> String { b.map { String(format: "%02X", $0) }.joined(separator: " ") }

    // MARK: 14-bit knobs and the pickup

    private var msb: [String: Int] = [:]
    private func position(_ id: String, _ cc: Int, _ v: Int) -> Double {
        if cc < 0x20 { msb[id] = v; return Double(v) / 127 }
        return Double((msb[id] ?? 0) * 128 + v) / 16383
    }

    /// PICKUP, as on Android (Marko 14.10.2026: "no knob, no fader jumps ... I need to pick it up"): a knob that has just changed
    /// target (SHIFT, the mode, or the value was moved on the screen) leaves the value alone until it reaches it (within 2 %) or
    /// turns across it; from then on it follows.
    private var knobHw: [String: Double] = [:], knobTarget: [String: String] = [:], targetSet: [String: Double] = [:]
    @Published var ghosts: [String: Double] = [:]
    private func pickup(_ knob: String, _ target: String, current: Double, hw: Double) -> Bool {
        var picked = false
        if knobTarget[knob] == target, let was: Double = targetSet[target] { picked = abs(current - was) < 0.01 }
        if !picked {
            let near = abs(hw - current) < 0.02
            var crossed = false
            if let last: Double = knobHw[knob] { let a: Double = last - current; let c: Double = hw - current; crossed = a * c <= 0 }
            picked = near || crossed
        }
        knobHw[knob] = hw; knobTarget[knob] = target
        targetSet[target] = picked ? hw : nil
        ghosts[target] = picked ? nil : hw
        return picked
    }

    // MARK: input

    func handle(_ st: Int, _ d1: Int, _ d2: Int) {
        inLog.append(Midi.hex([st, d1, d2])); if inLog.count > 100 { inLog.removeFirst(inLog.count - 100) }
        let e = DJEngine.shared
        let type = st & 0xF0, ch = st & 0x0F
        if type == 0x90 || type == 0x80 {
            let down = type == 0x90 && d2 > 0
            switch ch {
            case 0: global(d1, down, shifted: false)
            case 3: global(d1, down, shifted: true)
            case 6, 7: pad(ch - 6, d1, down)
            case 1, 2, 4, 5: deckButton(ch == 1 || ch == 4 ? 0 : 1, d1, down, shifted: ch >= 4)
            default: break
            }
            return
        }
        guard type == 0xB0 else { return }
        switch ch {
        case 0:
            switch d1 {
            case 0x00, 0x20: e.crossfader = position("xf", d1, d2)
            case 0x03, 0x23: e.master = position("master", d1, d2)
            case 0x01: if Date() > quietUntil { Library.shared.move(Midi.ticks(d2)) }
            default: break
            }
        case 3:
            if d1 == 0x01 { Library.shared.move(Midi.ticks(d2) * 10) }      // SHIFT + BROWSE: ten songs at a time
        case 1, 2, 4, 5:
            knob(ch == 1 || ch == 4 ? 0 : 1, d1, d2, shifted: ch >= 4)
        default: break
        }
    }

    private func global(_ n: Int, _ down: Bool, shifted: Bool) {
        guard down, Date() > quietUntil else { return }
        let lib = Library.shared
        switch (n, shifted) {
        case (0x00, false): lib.loadSelected()                                         // BROWSE press: onto the free deck
        case (0x00, true): if lib.source == .folder { lib.browse(lib.browsePath.deletingLastPathComponent()) }   // up a folder
        // STEMS, the centre button: Android toggles its big library (Mixxx had no stems); the Mac has Neural Mix, so it switches
        // both decks' knobs between EQ and Neural Mix
        case (0x01, false): let on = !DJEngine.shared.decks[0].neural; for d in DJEngine.shared.decks { d.neural = on }
        case (0x01, true): beatLights.toggle(); refresh(force: true)                   // SHIFT + STEMS: beat lights on / off
        default: break
        }
    }

    private func deckButton(_ di: Int, _ n: Int, _ down: Bool, shifted: Bool) {
        let e = DJEngine.shared, d = e.decks[di]
        switch n {
        case 0x04: shift[di] = down
        case 0x05:                                                                      // SYNC; SHIFT: key lock
            if down { if shifted { d.keyLock.toggle() } else if d.synced { d.synced = false } else { e.sync(d) } }
        case 0x06:
            if shifted { if down { d.pause(); d.seek(to: 0) } }                        // SHIFT + CUE: to the start, stopped
            else if down {
                // CUE as Mixxx's cue_default: stopped on the cue = play while held; else the CDJ cue
                if !d.playing, abs(d.time - d.cue) < 0.02, d.loaded { cuePreview[di] = true; d.play() } else { d.cuePress() }
            } else if cuePreview[di] { cuePreview[di] = false; d.pause(); d.seek(to: d.cue) }
        case 0x07:
            if down { if shifted { d.seek(to: d.cue); d.play() } else { d.togglePlay() } }   // SHIFT + PLAY: stutter from the cue
        case 0x08: touched[di] = down
        case 0x0C: if down, shifted { d.quantize.toggle() }                            // PFL: no headphone cue on the Mac yet; SHIFT: quantize
        case 0x0D:
            if down { if shifted { d.eject() } else if let s = Library.shared.selected { Library.shared.load(s, deck: di) } }
        case 0x0F...0x16:
            if down, let m = Midi.modeButtons[n], m != mode[di] { clearPads(di); mode[di] = m; refresh(force: true) }
        default: break
        }
    }

    private func knob(_ di: Int, _ cc: Int, _ v: Int, shifted: Bool) {
        let d = DJEngine.shared.decks[di]
        switch cc {
        case 0x00, 0x20: d.volume = position("vol\(di)", cc, v)
        case 0x01, 0x21:
            // FILTER with pickup; SHIFT + FILTER is the effect's depth on Android (no FX units on the Mac yet: nothing)
            let hw = position("filter\(di)", cc, v)
            if !shifted, pickup("filter\(di)", "filter\(di)", current: d.filter, hw: hw) { d.filter = hw }
        case 0x02, 0x22, 0x03, 0x23, 0x04, 0x24:
            // LOW / MID / HIGH; with Neural Mix on (or SHIFT held, not both) DRUMS / VOCALS / HARM. (Android V63)
            let band = (cc & 0x1F) - 2                     // 0 low, 1 mid, 2 high
            let hw = position("eq\(di)\(band)", cc, v)
            let stems = d.neural != shifted
            let kp: ReferenceWritableKeyPath<Deck, Double>
            switch (band, stems) {
            case (0, false): kp = \.low
            case (1, false): kp = \.mid
            case (2, false): kp = \.high
            case (0, true): kp = \.drums
            case (1, true): kp = \.vocals
            default: kp = \.harmonies
            }
            let target = "\(di)." + (stems ? ["drums", "vocals", "harmonies"][band] : ["low", "mid", "high"][band])
            if pickup("eq\(di)\(band)", target, current: d[keyPath: kp], hw: hw) { d[keyPath: kp] = hw }
        case 0x08, 0x28: d.pitch = (position("rate\(di)", cc, v) - 0.5) * 2 * d.range; d.synced = false   // down = faster
        case 0x09: d.nudge(Midi.ticks(v))                                                   // the outer ring: pitch bend
        case 0x0A:                                                                          // the top
            if shifted { d.scrub(Midi.ticks(v), fast: true) }                              // SHIFT: fast seek
            else if touched[di] { d.scrub(Midi.ticks(v)) } else { d.nudge(Midi.ticks(v)) }
        default: break
        }
    }

    // MARK: pads

    private func pad(_ di: Int, _ note: Int, _ down: Bool) {
        let d = DJEngine.shared.decks[di]
        let base = note & 0x70, shifted = note & 0x08 != 0, p = note & 0x07
        // the pad notes say the mode too (the controller switches it by itself)
        if let m = Midi.modeBases.first(where: { $0.value == base })?.key, m != mode[di] { mode[di] = m }
        switch base {
        case 0x00:
            // HOT CUE: on the Mac the pads do what the screen's pads do (SECTIONS, SLICE, HOT CUES, LOOP ROLL); SHIFT in HOT CUES deletes
            if down { padHeld[di] = p; d.padPress(p, shift: shifted) } else if padHeld[di] == p { padHeld[di] = -1; d.padRelease() }
        case 0x10:
            // LOOP: beat loops 1/4 ... 32; SHIFT: loop rolls while held
            if shifted {
                if down { padHeld[di] = p; d.rollPad = p; d.rollStartLoop(Midi.loopSizes[p]) } else if padHeld[di] == p { padHeld[di] = -1; d.padRelease() }
            } else if down {
                let b = Midi.loopSizes[p]
                if d.looping && d.loopBeats == b { d.exitLoop() } else { if d.looping { d.exitLoop() }; d.loopBeats = b; d.toggleLoop() }
            }
        case 0x20: break                         // FX: Android's effect units 1 and 2; the Mac has no effect units yet
        case 0x30:
            // NEURAL MIX (Android: EQ kills; the Mac has the stems): pads 1-3 kill / back LOW|DRUMS, MID|VOCALS, HIGH|HARM.,
            // pad 4 FILTER to the middle, pads 5-8 jump to beat 5-8 of the phrase, SHIFT + pad 5 "1 is here"
            guard down else { return }
            if shifted && p == 4 { d.phraseOneHere() }
            else if p < 3 {
                if d.neural { d.kill(["drums", "vocals", "harmonies"][p], [\Deck.drums, \Deck.vocals, \Deck.harmonies][p]) }
                else { d.kill(["low", "mid", "high"][p], [\Deck.low, \Deck.mid, \Deck.high][p]) }
            } else if p == 3 { d.filter = 0.5 }
            else { d.jumpToBeat(p) }
        case 0x40: if down { d.keyShift = shifted ? 0 : Midi.pitchSteps[p] }          // PITCH PLAY: key -3 ... +4; SHIFT: back
        case 0x50:                                                                      // BOUNCE LOOP: a roll while held
            if down { padHeld[di] = p; d.rollPad = p; d.rollStartLoop(Midi.rollSizes[p]) } else if padHeld[di] == p { padHeld[di] = -1; d.padRelease() }
        default: break                           // FX PADS (the app's effects) and SAMPLER: not on the Mac yet
        }
    }

    // MARK: lights

    func send(_ b: [UInt8]) {
        outLog.append(Midi.hex(b.map(Int.init))); if outLog.count > 400 { outLog.removeFirst(outLog.count - 400) }
        var pl = MIDIPacketList()
        let p = MIDIPacketListInit(&pl)
        _ = MIDIPacketListAdd(&pl, 1024, p, 0, b.count, b)
        for i in 0..<MIDIGetNumberOfDestinations() {
            let d = MIDIGetDestination(i)
            if Midi.isHercules(Midi.name(d)) { MIDISend(outPort, d, &pl) }
        }
    }
    /// a light only when it changes (or always, after a connect or a mode change)
    private func light(_ status: Int, _ note: Int, _ on: Bool, force: Bool) {
        let v: UInt8 = on ? 0x7F : 0x00, k = status << 8 | note
        if !force, sent[k] == v { return }
        sent[k] = v
        send([UInt8(status), UInt8(note), v])
    }

    /// as the Android script's init: the controller sends every knob and fader position, the Neural Mix logo on, all lights
    func hello() {
        quietUntil = Date().addingTimeInterval(1.5)
        send([0xB0, 0x7F, 0x7F])
        send([0x90, 0x01, 0x7F])
        refresh(force: true)
    }

    private func clearPads(_ di: Int) {
        let base = Midi.modeBases[mode[di]] ?? 0
        for p in 0..<8 { light(0x96 + di, base + p, false, force: true) }
    }
    /// kept for the old callers: the deck buttons' lights
    func leds() { refresh(force: false) }

    /// what each pad shows now, in the controller's mode (Android: the beat light runs over the pads, one pad per beat of the
    /// 8-beat phrase; the Mac's HOT CUE pads follow the screen: the part playing, the slice playing, the cues set, the roll held)
    func padLights(_ di: Int) -> [Bool] {
        let d = DJEngine.shared.decks[di]
        var on = [Bool](repeating: false, count: 8)
        guard d.loaded else { return on }
        let beat = d.beatInPhrase.map { Int($0) }
        func beatLight() { if beatLights, let b = beat, b >= 0, b < 8 { on[b] = true } }
        switch mode[di] {
        case "hotcue":
            switch d.padMode {
            case 1: if let s = d.sliceNow() { on[s.index] = true }
            case 2: for i in 0..<8 where d.cuePoints[i] != nil { on[i] = true }
            case 3: if d.rollPad >= 0 { on[d.rollPad] = true } else { beatLight() }
            default: if let i = d.sectionIndex(d.time), i < 8 { on[i] = true }
            }
        case "loop":
            if d.looping, let i = Midi.loopSizes.firstIndex(of: d.loopBeats) { on[i] = true } else { beatLight() }
        case "neural":
            let kills = d.neural ? [d.drums, d.vocals, d.harmonies] : [d.low, d.mid, d.high]
            for i in 0..<3 where kills[i] < 0.01 { on[i] = true }
            if abs(d.filter - 0.5) > 0.03 { on[3] = true }
            if beatLights, let b = beat, b >= 4 { on[b] = true }
        case "pitchplay":
            if let i = Midi.pitchSteps.firstIndex(of: d.keyShift) { on[i] = true }
        case "bounce":
            if d.rollPad >= 0 { on[d.rollPad] = true } else { beatLight() }
        case "fxpads": break
        default: beatLight()
        }
        return on
    }

    func refresh(force: Bool) {
        guard herculesConnected || force else { return }
        for (di, d) in DJEngine.shared.decks.enumerated() {
            let s = 0x91 + di
            light(s, 0x07, d.playing, force: force)
            light(s, 0x06, d.loaded && !d.playing, force: force)
            light(s, 0x05, d.synced, force: force)
            light(s, 0x0C, false, force: force)
            let base = Midi.modeBases[mode[di]] ?? 0, lit = padLights(di)
            for p in 0..<8 { light(0x96 + di, base + p, lit[p], force: force) }
        }
    }
}
