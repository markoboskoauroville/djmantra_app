// DeckTools.swift (v25, 13.12.2026): the deck tools djay shows by name in its window (accessibility labels read from the running
// djay Pro, nothing opened): BPM Half, BPM Double, Shift Downbeat Left / Right, Reset Sections, Phrase Sync, Match Key, the Cue
// Points pads (8 hot cues), the Loop Roll pads, the Slice options (slicing length, repeat length while a pad is held, quantize)
// and a slice pad held = its slice repeats, released = back where the track would be (djay manual: "Holding a pad plays its
// slice; on release, playback jumps back to the correct position").
import Foundation

extension Deck {
    // MARK: pad modes

    static let padModeNames = ["SECTIONS", "SLICE", "HOT CUES", "LOOP ROLL"]
    /// the roll lengths of the Loop Roll pads, as the Android BOUNCE LOOP pads (MixUltra.ROLL_SIZES)
    static let rollSizes: [Double] = [0.0625, 0.125, 0.25, 0.5, 1, 2, 4, 8]
    /// djay's slice repeat lengths (1/8 ... 1 beat)
    static let sliceRepeatLens: [Double] = [0.125, 0.25, 0.5, 1]

    func setPadMode(_ m: Int) {
        if sliceRepeat { toggleSliceRepeat() }
        padRelease()
        padMode = max(0, min(3, m))
    }

    /// a pad pressed (the screen or the controller), in the deck's pad mode
    func padPress(_ i: Int, shift: Bool = false) {
        guard loaded, i >= 0, i < 8 else { return }
        switch padMode {
        case 1:
            if playing { sliceHold(i) } else { slicePress(i) }
        case 2:
            if shift { clearCue(i) } else { cueJump(i) }
        case 3:
            rollPad = i
            rollStartLoop(Deck.rollSizes[i])
        default:
            if i < sections.count { seek(to: sections[i].start) }
        }
    }
    /// the pad let go: the roll or the held slice ends, the track goes on where it would be
    func padRelease() {
        if rollPad >= 0 { rollPad = -1; rollEnd() }
        if slicePadHeld >= 0 { slicePadHeld = -1; rollEnd() }
    }

    /// SLICE held while playing: the slice from its start, repeating sliceRepeatLen beats, the track running on underneath
    func sliceHold(_ i: Int) {
        guard let w = sliceWindow(), rollFrom == nil else { return }
        let a = max(0, w.start + Double(i) * w.len)
        slicePadHeld = i
        rollFrom = (time, Date())
        startLoop(a, a + min(w.len, sliceRepeatLen * beatLen))
    }

    // MARK: beat grid (djay: BPM Half, BPM Double, Shift Downbeat Left / Right)

    func bpmHalf() { guard let b = bpm else { return }; bpm = b / 2; remember() }
    func bpmDouble() { guard let b = bpm else { return }; bpm = b * 2; remember() }
    /// the bar lines one beat earlier (-1) or later (+1); the beats stay where they are
    func shiftDownbeat(_ dir: Int) {
        guard let o = beatOffset else { return }
        var n = o + Double(dir) * beatLen
        let bar = 4 * beatLen
        while n < 0 { n += bar }
        while n >= bar { n -= bar }
        beatOffset = n
        remember()
    }
    /// the edited grid is kept with the analysis
    private func remember() {
        guard let u = url, let b = bpm else { return }
        Library.shared.setGrid(u, bpm: b, offset: beatOffset ?? 0)
    }

    // MARK: sections

    /// djay "Reset Sections": the parts as the analysis finds them, edits by hand dropped
    func resetSections() {
        guard let u = url else { return }
        let grid = bpm.flatMap { b in beatOffset.map { (b, $0) } }
        analysing = true
        DispatchQueue.global(qos: .userInitiated).async {
            var r0 = Analysis.run(u, known: grid)
            if r0 != nil { let k = Keys.detect(u, r0!.sections); r0!.sections = k.sections; r0!.key = r0!.key ?? k.overall }
            let r = r0
            DispatchQueue.main.async {
                self.analysing = false
                guard self.url == u, let r = r else { return }
                self.sections = r.sections
                Library.shared.setSections(u, r.sections)
            }
        }
    }

    /// djay "Phrase Sync": tempo to the other deck, then this deck placed so that its next part starts with the other deck's next part
    func phraseSync() {
        let e = DJEngine.shared, o = e.other(self)
        guard loaded, o.loaded, bpm != nil, o.bpm != nil, let oi = o.sectionIndex(o.time), oi + 1 < o.sections.count else {
            e.status = "Phrase Sync needs parts on both decks"; return
        }
        e.sync(self)
        let wait = (o.sections[oi + 1].start - o.time) / o.speed          // seconds until the other deck's next part
        let t = time
        // the next part start of this deck that can be reached with the playhead at or after 0
        let lead: Double = wait * speed
        let starts: [Double] = sections.map { (s: Section) -> Double in s.start }
        let reachable: [Double] = starts.filter { (x: Double) -> Bool in x - lead >= 0 }
        let ahead: Double? = reachable.first { (x: Double) -> Bool in x > t - 0.01 }
        guard let target: Double = ahead ?? reachable.first else { return }
        seek(to: target - lead)
    }

    /// djay "Match Key": the key of this deck to the other's; pressed again (already moved) = back to its own key
    func matchKeyToggle() { if keyShift != 0 { keyShift = 0 } else { matchKey() } }

    /// the beat inside the 8-beat phrase (0 ... 7.99), as the controller's beat lights show it
    var beatInPhrase: Double? {
        guard loaded, let b = bpm, b > 0 else { return nil }
        let x = (time - (beatOffset ?? 0)) / (60 / b) + 1e-6
        let r = x.truncatingRemainder(dividingBy: 8)
        return r < 0 ? r + 8 : r
    }
    /// Android NEURAL MIX pads 5-8: jump to that beat of the phrase, keeping the place inside the beat
    func jumpToBeat(_ k: Int) {
        guard let p = beatInPhrase else { return }
        let beats = Double(k) - p.rounded(.down)
        if beats != 0 { seek(to: max(0, time + beats * beatLen)) }
    }
    /// Android SHIFT + NEURAL MIX pad 5: "1 is here": the beat under the playhead becomes the first of a phrase
    func phraseOneHere() {
        guard bpm != nil else { return }
        let here = gridSnap(time), phrase = 8 * beatLen
        var o = here.truncatingRemainder(dividingBy: phrase)
        if o < 0 { o += phrase }
        beatOffset = o
        remember()
    }

    /// More > Eject: the deck empty again
    func eject() {
        stop(keep: false)
        loaded = false; url = nil; title = "Load a track"; artist = ""; duration = 0; bpm = nil; beatOffset = nil
        wave = nil; sections = []; key = nil; looping = false; cuePoints = Array(repeating: nil, count: 8); synced = false
    }
}
