// AutoMix.swift: the AUTOMIX button (Marko, 11.12.2026): "mix songs as they are sorted in the browser of files or in the playlist",
// section by section: each song comes in during the 8 bars before its chorus, plays its chorus, and the 8 bars after the chorus
// (the break / instrumental part) carry the blend into the next song. About 30 s a song, tempo synced, the bass swapped halfway.
// The same recipe as ~/Downloads/Python3/automix.py, which renders a whole folder into one WAV without the app.
import Foundation

final class AutoMix: ObservableObject {
    static let shared = AutoMix()
    @Published var on = false
    @Published var queue: [URL] = []
    @Published var index = 0
    /// the Automix panel beside the library (djay shows it at the right of the list)
    @Published var panel = UserDefaults.standard.object(forKey: "automixPanel") as? Bool ?? true { didSet { UserDefaults.standard.set(panel, forKey: "automixPanel") } }
    static let bars = 8.0

    private var timer: Timer?
    private var live = 0                    // the deck that plays the song now
    private var blending: Double?           // the moment the blend started (time of the outgoing deck)
    private var readyNext = false
    /// djay's Automix "Next track": mix into the next song from the next bar, without waiting for the chorus end
    private var forceNext = false

    var e: DJEngine { DJEngine.shared }

    func toggle() { on ? stop() : start() }

    /// from the list as it is shown and sorted; from the selected row when there is one
    func start() {
        let lib = Library.shared
        queue = lib.shown.map(\.url)
        guard queue.count >= 2 else { e.status = "AutoMix needs at least two tracks in the list"; return }
        index = lib.selected.flatMap { s in queue.firstIndex(of: s) } ?? 0
        on = true; blending = nil; readyNext = false
        live = 0
        for d in e.decks { d.stop(keep: false) }
        load(queue[index], on: e.decks[live], play: true)
        e.crossfader = 0
        timer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] _ in self?.tick() }
    }

    func stop() {
        timer?.invalidate(); timer = nil
        on = false; blending = nil
        for d in e.decks { d.low = 0.5 }
    }

    // MARK: the song's parts

    static func barLen(_ d: Deck) -> Double { 240 / (d.bpm ?? 120) }

    /// the chorus start: the first CHORUS (or DROP) with 8 bars before it; else the part nearest a third into the track
    static func chorus(_ d: Deck) -> Double {
        let lead = bars * barLen(d)
        if let s = d.sections.first(where: { ["CHORUS", "DROP"].contains($0.name) && $0.start >= lead }) { return s.start }
        let third = d.duration / 3
        if let s = d.sections.filter({ $0.start >= lead }).min(by: { abs($0.start - third) < abs($1.start - third) }) { return s.start }
        let off = d.beatOffset ?? 0
        return off + ((max(lead, third) - off) / barLen(d)).rounded() * barLen(d)
    }
    static func leadIn(_ d: Deck) -> Double { max(0, chorus(d) - bars * barLen(d)) }
    static func chorusEnd(_ d: Deck) -> Double { chorus(d) + bars * barLen(d) }

    // MARK: the loop

    private func load(_ u: URL, on d: Deck, play: Bool) {
        d.load(u)
        Library.shared.played(u)
        waitAnalysed(d) { [weak self] in
            guard let self = self, self.on else { return }
            d.seek(to: AutoMix.leadIn(d))
            if play { d.play() } else { self.readyNext = true }
        }
    }

    /// the cache gives tempo and parts at once; a new track is analysed first (a few seconds)
    private func waitAnalysed(_ d: Deck, _ then: @escaping () -> Void) {
        if d.bpm != nil && !d.analysing { then(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard self?.on == true else { return }
            self?.waitAnalysed(d, then)
        }
    }

    private func tick() {
        guard on else { return }
        let out = e.decks[live], inc = e.decks[1 - live]
        guard out.loaded, out.playing || blending != nil else {
            if out.loaded, !out.playing, blending == nil, out.bpm != nil, out.time >= out.duration - 0.1 { advance(); }
            return
        }
        // prepare the next song on the other deck
        if !inc.loaded || (inc.url != queue[safe: index + 1] && !inc.playing) {
            guard let next = queue[safe: index + 1] else {
                if out.time >= AutoMix.chorusEnd(out) + AutoMix.bars * AutoMix.barLen(out) { out.pause(); stop() }
                return
            }
            readyNext = false
            load(next, on: inc, play: false)
            return
        }
        let t = out.time, blend = AutoMix.bars * AutoMix.barLen(out)
        var endC = AutoMix.chorusEnd(out)
        if blending == nil {
            if forceNext {
                // the next bar line of the playing song
                let bl = AutoMix.barLen(out), off = out.beatOffset ?? 0
                let bars: Double = ((t - off) / bl).rounded(.up)
                let nextBar: Double = off + bars * bl
                endC = min(endC, nextBar)
            }
            guard readyNext, t >= endC - 0.02 else { return }
            forceNext = false
            // the blend starts on the bar after the chorus: the incoming song from its lead-in, tempo and beats in line
            e.sync(inc)
            inc.low = 0
            inc.play()
            e.sync(inc)
            blending = endC
            return
        }
        let p = max(0, min(1, (t - (blending ?? endC)) / blend))
        e.crossfader = live == 0 ? p : 1 - p
        if p >= 0.5 { inc.low = 0.5; out.low = 0 }                   // bass swap halfway
        if p >= 1 {
            out.pause(); out.low = 0.5
            blending = nil; readyNext = false
            live = 1 - live
            index += 1
            inc.synced = false
        }
    }

    private func advance() { index += 1; if index >= queue.count { stop() } }

    /// "Next track": mix into the next song now (from the next bar)
    func mixNow() { if on { forceNext = true } else { start() } }
    /// what comes next: while AutoMix plays, the song after the one playing; before, the list as it will be played
    var upNext: [URL] {
        if on { return Array(queue.dropFirst(index + 1)) }
        let lib = Library.shared, list = lib.shown.map(\.url)
        let from = lib.selected.flatMap { s in list.firstIndex(of: s) } ?? 0
        return Array(list.dropFirst(from))
    }
    /// a row of Up Next clicked: that song comes next
    func playNext(_ u: URL) {
        guard on, let i = queue.firstIndex(of: u), i > index + 1 else { return }
        queue.remove(at: i); queue.insert(u, at: index + 1)
    }
}

extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }
