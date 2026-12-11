// Midi.swift: the Hercules DJControl Mix Ultra (Bluetooth MIDI, paired in Audio MIDI Setup) through CoreMIDI.
// The numbers are DJ Mantra's own mapping (djmantra_app res/controllers/Hercules DJControl Mix Ultra.midi.xml and its
// script): deck 1 notes 0x91 / knobs 0xB1, deck 2 0x92 / 0xB2, SHIFT adds 3 (0x94, 0xB4 ...), master 0x90 / 0xB0;
// faders are 14 bit (MSB on CC n, LSB on CC n+0x20); wheels and BROWSE send +1 = 0x01, -1 = 0x7F.
import CoreMIDI
import Foundation

final class Midi: ObservableObject {
    static let shared = Midi()
    @Published var connected: [String] = []
    private var client = MIDIClientRef()
    private var inPort = MIDIPortRef()
    private var outPort = MIDIPortRef()
    private var msb: [Int: Int] = [:]
    private var touched = [false, false]
    private var shift = [false, false]

    func start() {
        MIDIClientCreateWithBlock("DJ Mantra" as CFString, &client) { [weak self] _ in
            DispatchQueue.main.async { self?.connectAll() }      // a device came or went
        }
        MIDIInputPortCreateWithBlock(client, "in" as CFString, &inPort) { [weak self] list, _ in
            self?.read(list)
        }
        MIDIOutputPortCreate(client, "out" as CFString, &outPort)
        connectAll()
    }

    func connectAll() {
        var names: [String] = []
        for i in 0..<MIDIGetNumberOfSources() {
            let s = MIDIGetSource(i)
            MIDIPortConnectSource(inPort, s, nil)
            names.append(Midi.name(s))
        }
        connected = names
        hello()
    }

    static func name(_ o: MIDIObjectRef) -> String {
        var cf: Unmanaged<CFString>?
        MIDIObjectGetStringProperty(o, kMIDIPropertyDisplayName, &cf)
        return (cf?.takeRetainedValue() as String?) ?? "MIDI"
    }

    var herculesConnected: Bool { connected.contains { $0.localizedCaseInsensitiveContains("DJControl") || $0.localizedCaseInsensitiveContains("Hercules") } }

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

    private static func ticks(_ v: Int) -> Int { v < 0x40 ? v : v - 0x80 }

    private func value14(_ key: Int, _ cc: Int, _ v: Int) -> Double? {
        if cc < 0x20 { msb[key] = v; return Double(v) / 127 }
        guard let m = msb[key - 0x20] else { return nil }
        return Double(m * 128 + v) / 16383
    }

    func handle(_ st: Int, _ d1: Int, _ d2: Int) {
        let e = DJEngine.shared
        let type = st & 0xF0, ch = st & 0x0F
        // deck channels: 1, 2 plain; 4, 5 with SHIFT
        let deckIndex: Int? = [1: 0, 2: 1, 4: 0, 5: 1][ch]
        let shifted = ch >= 4
        if type == 0x90 || type == 0x80 {
            let down = type == 0x90 && d2 > 0
            if ch == 0 {
                if d1 == 0x00, down { Library.shared.loadSelected() }       // BROWSE press
                return
            }
            if ch == 3 { if d1 == 0x00, down { Library.shared.loadSelected() }; return }
            // the pads (hot cue mode, notes 0x00-0x07 on channel 7 / 8): the song's parts, as the 8 pads on the screen
            if ch == 6 || ch == 7 {
                let d = e.decks[ch - 6], i = d1 & 0x0F
                if down, d1 < 0x08, i < d.sections.count { d.seek(to: d.sections[i].start) }
                return
            }
            guard let di = deckIndex else { return }
            let d = e.decks[di]
            switch d1 {
            case 0x04: shift[di] = down
            case 0x05:
                if down { if shifted { d.keyLock.toggle() } else if d.synced { d.synced = false } else { e.sync(d) } }
            case 0x06: if down { shifted ? d.seek(to: 0) : d.cuePress() }
            case 0x07: if down { d.togglePlay() }
            case 0x08: touched[di] = down
            case 0x0D: if down, let s = Library.shared.selected { Library.shared.load(s, deck: di) }
            default: break
            }
            leds()
            return
        }
        guard type == 0xB0 else { return }
        if ch == 0 {
            switch d1 {
            case 0x00, 0x20: if let v = value14(0x1000 + d1, d1, d2) { e.crossfader = v }
            case 0x03, 0x23: if let v = value14(0x1100 + d1, d1, d2) { e.master = v }
            case 0x01: Library.shared.move(Midi.ticks(d2))
            default: break
            }
            return
        }
        if ch == 3, d1 == 0x01 { Library.shared.move(Midi.ticks(d2) * 10); return }
        guard let di = deckIndex else { return }
        let d = e.decks[di]
        let key = (di + 1) << 8 | d1
        switch d1 {
        case 0x00, 0x20: if let v = value14(key, d1, d2) { d.volume = v }
        case 0x01, 0x21: if let v = value14(key, d1, d2) { d.filter = v }
        case 0x02, 0x22: if let v = value14(key, d1, d2) { d.low = v }
        case 0x03, 0x23: if let v = value14(key, d1, d2) { d.mid = v }
        case 0x04, 0x24: if let v = value14(key, d1, d2) { d.high = v }
        case 0x08, 0x28: if let v = value14(key, d1, d2) { d.pitch = (v - 0.5) * 2 * d.range }   // down = faster
        case 0x09: d.nudge(Midi.ticks(d2))                                                    // the outer ring
        case 0x0A:                                                                            // the top
            if shifted { d.scrub(Midi.ticks(d2), fast: true) }
            else if touched[di] { d.scrub(Midi.ticks(d2)) } else { d.nudge(Midi.ticks(d2)) }
        default: break
        }
    }

    // MARK: lights

    private func send(_ b: [UInt8]) {
        var pl = MIDIPacketList()
        let p = MIDIPacketListInit(&pl)
        _ = MIDIPacketListAdd(&pl, 1024, p, 0, b.count, b)
        for i in 0..<MIDIGetNumberOfDestinations() {
            let d = MIDIGetDestination(i)
            let n = Midi.name(d)
            if n.localizedCaseInsensitiveContains("DJControl") || n.localizedCaseInsensitiveContains("Hercules") { MIDISend(outPort, d, &pl) }
        }
    }

    /// what DJ Mantra's script says first: the controller is talking to a DJ app
    private func hello() { send([0xB0, 0x7F, 0x7F]); leds() }

    func leds() {
        for (i, d) in DJEngine.shared.decks.enumerated() {
            let s = UInt8(0x91 + i)
            send([s, 0x07, d.playing ? 0x7F : 0x00])
            send([s, 0x06, d.loaded && !d.playing ? 0x7F : 0x00])
            send([s, 0x05, d.synced ? 0x7F : 0x00])
        }
    }
}
