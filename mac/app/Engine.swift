// Engine.swift: DJ Mantra's audio in Swift (AVAudioEngine), written new, not a port of Mixxx.
// Per deck: player -> time/pitch (tempo, key lock) -> EQ (low shelf, mid peak, high shelf, low-pass, high-pass) -> channel mixer
// -> the main mixer. The player is fed straight from the file (scheduleSegment), so a seek is a stop and a new schedule.
import AVFoundation
import Combine

final class DJEngine: ObservableObject {
    static let shared = DJEngine()
    let engine = AVAudioEngine()
    let decks: [Deck]
    @Published var crossfader: Double = 0.5 { didSet { applyCrossfader() } }
    /// the crossfader's curve: 0 = MIX (both full in the middle, a smooth fade over the outer half), 1 = CUT (the far side
    /// stays full until the last few percent: scratching), 2 = DIP (constant power, both -3 dB in the middle)
    @Published var xCurve: Int = UserDefaults.standard.integer(forKey: "xCurve") { didSet { UserDefaults.standard.set(xCurve, forKey: "xCurve"); applyCrossfader() } }
    /// the master output level (dBFS), measured on the main mixer
    let masterMeter = Meter()
    @Published var master: Double = 0.85 { didSet { engine.mainMixerNode.outputVolume = Float(master) } }
    @Published var status = ""

    init() {
        decks = [Deck(id: 0), Deck(id: 1)]
        for d in decks { d.attach(to: engine) }
        engine.mainMixerNode.outputVolume = Float(master)
        applyCrossfader()
        masterMeter.install(on: engine.mainMixerNode, bands: false)
        do { try engine.start() } catch { status = "Audio could not start: \(error.localizedDescription)" }
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            // the output device changed (headphones, interface): start again where we were
            guard let self = self else { return }
            try? self.engine.start()
            for d in self.decks where d.playing { d.reschedule(play: true) }
        }
    }

    /// Crossfader: both full in the middle, the far side fades out over the outer half (a mixing curve, not a cut).
    func applyCrossfader() {
        let g = DJEngine.curve(crossfader, xCurve)
        decks[0].xfade = g.a; decks[1].xfade = g.b
    }
    static func curve(_ x: Double, _ kind: Int) -> (a: Double, b: Double) {
        switch kind {
        case 1:
            let a: Double = x <= 0.94 ? 1 : max(0, (1 - x) / 0.06)
            let b: Double = x >= 0.06 ? 1 : max(0, x / 0.06)
            return (a, b)
        case 2:
            return (cos(x * .pi / 2), sin(x * .pi / 2))
        default:
            let a: Double = x <= 0.5 ? 1 : cos((x - 0.5) * .pi)
            let b: Double = x >= 0.5 ? 1 : cos((0.5 - x) * .pi)
            return (a, b)
        }
    }
    static let curveNames = ["MIX", "CUT", "DIP"]

    func other(_ d: Deck) -> Deck { decks[d.id == 0 ? 1 : 0] }

    /// the deck that is heard: the one playing with the crossfader and volume open
    var active: Deck {
        let a = decks[0], b = decks[1]
        if a.playing != b.playing { return a.playing ? a : b }
        return a.xfade * a.volume >= b.xfade * b.volume ? a : b
    }

    private var slide: Timer?
    /// a transition of the crossfader to a place, over some seconds (djay: ← → ⌘↑ "Transition to left / right / middle")
    func transition(to x: Double, seconds: Double = 4) {
        slide?.invalidate()
        let from = crossfader, t0 = Date()
        slide = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { [weak self] t in
            guard let self = self else { t.invalidate(); return }
            let p = min(1, Date().timeIntervalSince(t0) / max(0.05, seconds))
            self.crossfader = from + (x - from) * p
            if p >= 1 { t.invalidate() }
        }
    }
    func jump(to x: Double) { slide?.invalidate(); crossfader = x }

    /// SYNC: tempo to the other deck's, then the beats in line when both play.
    func sync(_ d: Deck) {
        let o = other(d)
        guard let mine = d.bpm, let theirs = o.bpm, o.loaded else { status = "Sync needs a tempo on both decks"; return }
        var target = theirs * o.speed
        // half or double time when that is closer (a 70 track against a 140 track)
        for k in [0.5, 2.0] where abs(target * k - mine) < abs(target - mine) { target *= k }
        let want = target / mine - 1
        if abs(want) * 100 > d.range { d.range = abs(want) * 100 > 16 ? 50 : 16 }
        d.pitch = want * 100
        if d.playing && o.playing, let bo = o.beatOffset, let bm = d.beatOffset {
            let lo = 60 / theirs, lm = 60 / mine
            let po = ((o.time - bo) / lo).truncatingRemainder(dividingBy: 1)
            let pm = ((d.time - bm) / lm).truncatingRemainder(dividingBy: 1)
            var diff = po - pm
            if diff > 0.5 { diff -= 1 } else if diff < -0.5 { diff += 1 }
            d.seek(to: d.time + diff * lm)
        }
        d.synced = true
    }
}

final class Deck: ObservableObject, Identifiable {
    let id: Int
    let player = AVAudioPlayerNode()
    let tp = AVAudioUnitTimePitch()
    /// converts the file's own format (any rate, 1 or 2 channels) to the one fixed chain format, so the bands and the strip never see a mismatch
    let conv = AVAudioMixerNode()
    static let chainFmt = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)
    let eq = AVAudioUnitEQ(numberOfBands: 5)
    /// v23: the three bands as an isolator, as the Android deck EQ splits them (stemeq.h, crossovers 246 Hz and 2484 Hz): three
    /// paths in parallel, each a Linkwitz-Riley band (two Butterworth filters in a row, 24 dB an octave) with its own gain, summed
    /// in the channel strip. Killing LOW leaves the vocals alone (v21/v22 with shelves: a LOW kill took 783 Hz down 28 dB).
    /// v24: Neural Mix (NeuralMix.swift), between the time-pitch unit and the EQ
    var stemUnit: AVAudioUnitEffect?
    /// N: the three knobs turn VOCALS / HARM. / DRUMS instead of HIGH / MID / LOW (SHIFT turns the other set, as on Android)
    @Published var neural = UserDefaults.standard.bool(forKey: "neuralMix") { didSet { UserDefaults.standard.set(neural, forKey: "neuralMix") } }
    @Published var vocals: Double = 1 { didSet { applyStems() } }
    @Published var harmonies: Double = 1 { didSet { applyStems() } }
    @Published var drums: Double = 1 { didSet { applyStems() } }
    @Published var solo = ""
    let bandLow = AVAudioUnitEQ(numberOfBands: 2)
    let bandMid = AVAudioUnitEQ(numberOfBands: 4)
    let bandHigh = AVAudioUnitEQ(numberOfBands: 2)
    static let lowHz: Float = 246, highHz: Float = 2484
    let strip = AVAudioMixerNode()
    /// the deck's level after EQ and filter (pre-fader), with a low and a high band, measured on the EQ's output
    let meter = Meter()

    @Published var loaded = false
    @Published var title = "Load a track"
    @Published var artist = ""
    @Published var url: URL?
    @Published var duration: Double = 0
    @Published var playing = false
    @Published var cue: Double = 0
    @Published var bpm: Double?
    @Published var beatOffset: Double?
    @Published var analysing = false
    @Published var wave: Wave?
    @Published var sections: [Section] = []
    @Published var synced = false
    /// LOOP ‹ 4 ›: the loop's length in beats, and whether it plays
    @Published var loopBeats: Double = 4
    @Published var looping = false
    @Published var quantize = true
    /// the pads: 0 SECTIONS, 1 SLICE (v20); a slice's length in beats; REPEAT keeps the eight slices going round
    @Published var padMode = 0
    @Published var sliceBeats: Double = 4
    @Published var sliceRepeat = false
    /// cue points 1-4 (the keys W E R T / O I U Y of djay's Default set), kept per track
    @Published var cuePoints: [Double?] = Array(repeating: nil, count: 8)
    /// v25 pads: 0 SECTIONS, 1 SLICE, 2 HOT CUES (8, as djay's Cue Points), 3 LOOP ROLL; the roll pad held now (-1 none)
    @Published var rollPad = -1
    /// SLICE options (djay's Slice options popup): the repeat length while a slice pad is held, in beats (1/8 ... 1)
    @Published var sliceRepeatLen: Double = 1
    /// the slice pad held now (-1 none)
    @Published var slicePadHeld = -1
    @Published var key: String?                 // overall key of the song
    @Published var keyShift = 0 { didSet { applyRate() } }   // semitones, KEY ‹ ›
    @Published var gain: Double = 0.5 { didSet { applyGain() } }       // 0.5 = 0 dB, ±12 dB (the mixer's GAIN)
    var loopInPoint: Double?
    var lastLoop: (Double, Double)?
    var rollFrom: (time: Double, at: Date)?
    var stash: [String: Double] = [:]
    var taps: [Date] = []
    var jumpBeats: Double = 4
    /// while looping: the loop in frames and the player's frame count where the loop first starts (after the lead-in)
    private var loopFrames: (start: AVAudioFramePosition, end: AVAudioFramePosition, lead: AVAudioFramePosition)?
    @Published var keyLock = true { didSet { applyRate() } }
    @Published var range: Double = 8 { didSet { applyRate() } }
    /// pitch fader in percent (+ = faster)
    @Published var pitch: Double = 0 { didSet { applyRate() } }
    @Published var volume: Double = 0.85 { didSet { applyGain() } }
    @Published var low: Double = 0.5 { didSet { applyEQ() } }
    @Published var mid: Double = 0.5 { didSet { applyEQ() } }
    @Published var high: Double = 0.5 { didSet { applyEQ() } }
    @Published var filter: Double = 0.5 { didSet { applyFilter() } }
    var xfade: Double = 1 { didSet { applyGain() } }
    var bend: Double = 0 { didSet { applyRate() } }

    private var file: AVAudioFile?
    private var startFrame: AVAudioFramePosition = 0
    private var pausedFrame: AVAudioFramePosition = 0
    private var generation = 0
    private var sr: Double = 44100
    private var frames: AVAudioFramePosition = 0
    private var bendDecay: Timer?

    init(id: Int) { self.id = id }
    var name: String { id == 0 ? "A" : "B" }
    var speed: Double { 1 + pitch / 100 }

    func attach(to e: AVAudioEngine) {
        StemAU.register()
        stemUnit = AVAudioUnitEffect(audioComponentDescription: StemAU.desc)
        for n in [player, conv, tp, eq, bandLow, bandMid, bandHigh, strip] as [AVAudioNode] { e.attach(n) }
        if let s = stemUnit { e.attach(s) }
        let b = eq.bands
        // eq carries only the FILTER knob now (bands 3 and 4); bands 0-2 stay out
        for x in b.prefix(3) { x.bypass = true; x.gain = 0 }
        b[3].filterType = .lowPass; b[3].frequency = 20000; b[3].bypass = true
        b[4].filterType = .highPass; b[4].frequency = 20; b[4].bypass = true
        func set(_ u: AVAudioUnitEQ, _ i: Int, _ t: AVAudioUnitEQFilterType, _ f: Float) {
            u.bands[i].filterType = t; u.bands[i].frequency = f; u.bands[i].bypass = false
        }
        set(bandLow, 0, .lowPass, Deck.lowHz); set(bandLow, 1, .lowPass, Deck.lowHz)
        set(bandMid, 0, .highPass, Deck.lowHz); set(bandMid, 1, .highPass, Deck.lowHz)
        set(bandMid, 2, .lowPass, Deck.highHz); set(bandMid, 3, .lowPass, Deck.highHz)
        set(bandHigh, 0, .highPass, Deck.highHz); set(bandHigh, 1, .highPass, Deck.highHz)
        let fmt = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)
        e.connect(player, to: conv, format: fmt)
        e.connect(conv, to: tp, format: fmt)
        wireStem(e, fmt)
        wireBands(e, fmt)
        e.connect(strip, to: e.mainMixerNode, format: nil)
        meter.install(on: strip, bands: true)
        applyGain(); applyRate()
    }

    // MARK: time

    /// the play position in seconds of the track
    var time: Double {
        guard loaded else { return 0 }
        if playing, let nt = player.lastRenderTime, nt.isSampleTimeValid, let pt = player.playerTime(forNodeTime: nt) {
            let s = pt.sampleTime
            if let lp = loopFrames, s >= lp.lead {           // inside a loop: the lead-in, then the loop again and again
                let len = max(1, lp.end - lp.start)
                return Double(lp.start + (s - lp.lead) % len) / sr
            }
            return Double(startFrame + s) / sr
        }
        return Double(pausedFrame) / sr
    }

    // MARK: load

    func load(_ u: URL, title t: String? = nil, artist a: String? = nil) {
        stop(keep: false)
        do {
            let f = try AVAudioFile(forReading: u)
            file = f; sr = f.processingFormat.sampleRate; frames = f.length
            let eng = DJEngine.shared.engine
            // the chain carries the file's own format; the main mixer converts to the output device
            let ff = f.processingFormat
            let cf = Deck.chainFmt
            for n in [player, conv, tp, eq, bandLow, bandMid, bandHigh] as [AVAudioNode] { eng.disconnectNodeOutput(n) }
            if let s = stemUnit { eng.disconnectNodeOutput(s) }
            eng.connect(player, to: conv, format: ff)
            eng.connect(conv, to: tp, format: cf)
            wireStem(eng, cf)
            wireBands(eng, cf)
            url = u; duration = Double(frames) / sr; startFrame = 0; pausedFrame = 0; cue = 0
            title = t ?? u.deletingPathExtension().lastPathComponent; artist = a ?? ""
            if t == nil || t == u.deletingPathExtension().lastPathComponent {
                // a file loaded before its tags were read (the file picker, a drop from Finder, the start): read them now
                Task { [weak self] in
                    guard let md = try? await AVURLAsset(url: u).load(.commonMetadata) else { return }
                    var ti: String?, ar: String?
                    for item in md {
                        if item.commonKey == .commonKeyTitle { ti = try? await item.load(.stringValue) }
                        if item.commonKey == .commonKeyArtist { ar = try? await item.load(.stringValue) }
                    }
                    await MainActor.run {
                        guard let self = self, self.url == u else { return }
                        if let ti = ti, !ti.isEmpty { self.title = ti }
                        if let ar = ar, !ar.isEmpty { self.artist = ar }
                    }
                }
            }
            loaded = true; synced = false; pitch = 0; wave = nil; sections = []; looping = false; loopFrames = nil
            loopInPoint = nil; lastLoop = nil; cuePoints = CueStore.get(u)
            let known = Library.shared.analysis(u)
            bpm = known?.bpm; beatOffset = known?.offset; sections = known?.sections ?? []; key = known?.key; keyShift = 0
            analysing = true
            let dj = DjayLibrary.shared.find(u)          // djay Pro's tempo and key of this title, when it has analysed it
            if known == nil, let dj = dj { bpm = dj.bpm; key = dj.key }
            DispatchQueue.global(qos: .userInitiated).async {
                var r0 = Analysis.run(u, known: known.map { ($0.bpm, $0.offset) }, hint: dj?.bpm)
                if r0 != nil { let k = Keys.detect(u, r0!.sections); r0!.sections = k.sections; r0!.key = dj?.key ?? k.overall }
                let r = r0
                DispatchQueue.main.async {
                    guard self.url == u else { return }
                    self.analysing = false
                    guard let r = r else { return }
                    self.wave = r.wave
                    self.bpm = r.bpm; self.beatOffset = r.offset; self.sections = r.sections; self.key = r.key
                    Library.shared.remember(u, r)
                    if self.cue == 0, let o = self.beatOffset { self.cue = max(0, o.truncatingRemainder(dividingBy: 60 / (self.bpm ?? 120))) }
                }
            }
        } catch {
            DJEngine.shared.status = "Could not open \(u.lastPathComponent): \(error.localizedDescription)"
        }
    }

    // MARK: transport

    func reschedule(play: Bool) {
        guard let f = file else { return }
        generation += 1
        let g = generation
        player.stop()
        let from = max(0, min(pausedFrame, frames))
        startFrame = from
        if let lp = loopFrames, from >= lp.start, from < lp.end {
            // gapless loop: the rest of the loop once, then the whole loop queued twice; each one played queues another
            loopFrames = (lp.start, lp.end, lp.end - from)
            player.scheduleSegment(f, startingFrame: from, frameCount: AVAudioFrameCount(lp.end - from), at: nil)
            func again() {
                player.scheduleSegment(f, startingFrame: lp.start, frameCount: AVAudioFrameCount(lp.end - lp.start), at: nil,
                                       completionCallbackType: .dataConsumed) { [weak self] _ in
                    DispatchQueue.main.async { guard let self = self, self.generation == g, self.looping else { return }; again() }
                }
            }
            again(); again()
        } else {
            loopFrames = loopFrames.map { ($0.start, $0.end, AVAudioFramePosition.max) }
            let n = AVAudioFrameCount(max(0, frames - from))
            if n > 0 {
                player.scheduleSegment(f, startingFrame: from, frameCount: n, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                    DispatchQueue.main.async {
                        guard let self = self, self.generation == g, self.playing else { return }
                        self.playing = false; self.pausedFrame = self.frames; DJEngine.shared.objectWillChange.send()
                    }
                }
            }
        }
        if play {
            if !DJEngine.shared.engine.isRunning { try? DJEngine.shared.engine.start() }
            player.play()
        }
    }

    // MARK: loops

    static let loopSizes: [Double] = [0.0625, 0.125, 0.25, 0.5, 1, 2, 4, 8, 16, 32]

    /// LOOP: from the beat here (or the loop's own start when it is on), loopBeats long; again = off, playing on
    func toggleLoop() {
        guard loaded, let b = bpm else { return }
        if looping { exitLoop(); return }
        let l = 60 / b
        let t = time
        let start = quantize ? (beatOffset.map { o in o + ((t - o) / l).rounded(.down) * l } ?? t) : t
        let end = min(duration, start + loopBeats * l)
        guard end > start + 0.01 else { return }
        looping = true
        loopFrames = (AVAudioFramePosition(max(0, start) * sr), AVAudioFramePosition(end * sr), 0)
        pausedFrame = AVAudioFramePosition(t * sr)
        if pausedFrame < loopFrames!.start { pausedFrame = loopFrames!.start }
        if playing { reschedule(play: true) }
    }

    func exitLoop() {
        let t = time
        if let r = loopRange { lastLoop = r }
        looping = false
        loopFrames = nil
        pausedFrame = AVAudioFramePosition(t * sr)
        if playing { reschedule(play: true) }
    }

    /// ‹ › of LOOP: half or double; a running loop changes its length from its own start
    func loopSize(_ dir: Int) {
        guard let i = Deck.loopSizes.firstIndex(of: loopBeats) else { loopBeats = 4; return }
        loopBeats = Deck.loopSizes[max(0, min(Deck.loopSizes.count - 1, i + dir))]
        if looping, let lp = loopFrames, let b = bpm {
            let t = time
            let end = min(frames, lp.start + AVAudioFramePosition(loopBeats * 60 / b * sr))
            loopFrames = (lp.start, end, 0)
            pausedFrame = AVAudioFramePosition(t * sr)
            if pausedFrame >= end { pausedFrame = lp.start }
            if playing { reschedule(play: true) }
        }
    }

    /// a loop from start to end (seconds), whatever the size setting says
    func startLoop(_ start: Double, _ end: Double) {
        guard loaded, end > start + 0.01 else { return }
        let t = time
        looping = true
        loopFrames = (AVAudioFramePosition(max(0, start) * sr), AVAudioFramePosition(min(duration, end) * sr), 0)
        pausedFrame = AVAudioFramePosition(max(start, min(t, end - 0.001)) * sr)
        if playing { reschedule(play: true) }
    }
    var beatLen: Double { 60 / (bpm ?? 120) }
    func gridSnap(_ t: Double) -> Double {
        guard quantize, let o = beatOffset else { return t }
        return o + ((t - o) / beatLen).rounded() * beatLen
    }

    /// keys S / J: the loop's in point; while a loop runs they halve it
    func loopInPress() { if looping { loopSize(-1) } else { loopInPoint = gridSnap(time) } }
    /// keys D / K: the loop's out point (the loop starts); while a loop runs they halve it
    func loopOutPress() {
        if looping { loopSize(-1); return }
        let a = loopInPoint ?? gridSnap(time) - loopBeats * beatLen
        let b = gridSnap(time)
        if b > a + 0.01 { startLoop(a, b); loopInPoint = nil }
    }
    /// ⌥A / ⌥L: out of the loop; again = back into the last one
    func reloop() { if looping { exitLoop() } else if let l = lastLoop { startLoop(l.0, l.1) } }
    func loopDouble() { if looping { loopSize(1) } else { loopBeats = min(32, loopBeats * 2) } }
    func loopHalf() { if looping { loopSize(-1) } else { loopBeats = max(0.0625, loopBeats / 2) } }

    /// ⌃1-5 / ⌃0 6-9: a loop roll while the key is held, the track goes on underneath and comes back on release
    func rollStartLoop(_ beats: Double) {
        guard loaded, rollFrom == nil else { return }
        rollFrom = (time, Date())
        let a = gridSnap(time)
        startLoop(a, a + beats * beatLen)
    }
    func rollEnd() {
        guard let r = rollFrom else { return }
        rollFrom = nil
        looping = false; loopFrames = nil
        seek(to: r.time + Date().timeIntervalSince(r.at) * speed)
    }

    func beatJump(_ dir: Double) { seek(to: max(0, min(duration, time + dir * jumpBeats * beatLen))) }

    // cue points: pressing an empty one sets it here
    func cueJump(_ i: Int) {
        guard loaded, i < 8 else { return }
        if let c = cuePoints[i] { seek(to: c) } else { setCuePoint(i) }
    }
    func setCuePoint(_ i: Int) {
        guard loaded, i < 8, let u = url else { return }
        cuePoints[i] = gridSnap(time); CueStore.set(u, cuePoints)
    }
    func clearCues() { cuePoints = Array(repeating: nil, count: 8); if let u = url { CueStore.set(u, cuePoints) } }
    func clearCue(_ i: Int) { guard i >= 0, i < 8 else { return }; cuePoints[i] = nil; if let u = url { CueStore.set(u, cuePoints) } }

    func step(_ kp: ReferenceWritableKeyPath<Deck, Double>, _ d: Double) { self[keyPath: kp] = max(0, min(1, self[keyPath: kp] + d)) }
    /// kill (the key twice brings it back)
    func kill(_ name: String, _ kp: ReferenceWritableKeyPath<Deck, Double>) {
        if let old = stash[name] { self[keyPath: kp] = old; stash[name] = nil }
        else { stash[name] = self[keyPath: kp]; self[keyPath: kp] = 0 }
    }
    func tempoStep(_ d: Double) { pitch = max(-range, min(range, pitch + d)); synced = false }
    func resetSliders() { low = 0.5; mid = 0.5; high = 0.5; filter = 0.5; gain = 0.5; pitch = 0; synced = false; vocals = 1; harmonies = 1; drums = 1; solo = "" }

    /// ⌥⌘2: tap the beat, the tempo follows after three taps
    func tap() {
        let now = Date()
        taps = taps.filter { now.timeIntervalSince($0) < 2.5 } + [now]
        guard taps.count >= 3 else { return }
        let gaps = zip(taps.dropFirst(), taps).map { $0.timeIntervalSince($1) }
        bpm = 60 / (gaps.reduce(0, +) / Double(gaps.count))
    }
    func setDownbeat() { beatOffset = time.truncatingRemainder(dividingBy: beatLen) }

    var loopRange: (Double, Double)? { loopFrames.map { (Double($0.start) / sr, Double($0.end) / sr) } }

    /// beats from t to the next part (the Phrase Meter's "-16")
    func beatsToNext(_ t: Double) -> Int? {
        guard let i = sectionIndex(t), i + 1 < sections.count, let b = bpm else { return nil }
        return Int(((sections[i + 1].start - t) / (60 / b)).rounded(.up))
    }

    /// Set (MIX IN): the cue here (on the beat), ↷ jumps to it
    func setMixIn() { guard loaded else { return }; cue = quantize ? snap(time) : time; objectWillChange.send() }

    func play() {
        guard loaded, !playing else { return }
        if pausedFrame >= frames { pausedFrame = 0 }
        playing = true
        reschedule(play: true)
    }

    func pause() {
        guard playing else { return }
        pausedFrame = AVAudioFramePosition(time * sr)
        playing = false
        generation += 1
        player.stop()
    }

    func togglePlay() { playing ? pause() : play() }

    func stop(keep: Bool) {
        generation += 1
        player.stop(); playing = false
        if !keep { pausedFrame = 0 }
    }

    func seek(to t: Double) {
        guard loaded else { return }
        pausedFrame = AVAudioFramePosition(max(0, min(duration, t)) * sr)
        if looping, let r = loopRange, t < r.0 - 0.001 || t >= r.1 { looping = false; loopFrames = nil }
        if playing { reschedule(play: true) }
        objectWillChange.send()
    }

    /// CUE, the CDJ way: stopped = set the cue here (snapped to the beat when a grid exists); playing = back to the cue and stop.
    func cuePress() {
        guard loaded else { return }
        if playing { pause(); seek(to: cue) }
        else {
            let t = time
            if abs(t - cue) < 0.005 { return }
            cue = snap(t)
            seek(to: cue)
        }
    }

    func snap(_ t: Double) -> Double {
        guard let b = bpm, let o = beatOffset else { return t }
        let l = 60 / b
        let n = ((t - o) / l).rounded()
        let s = o + n * l
        return abs(s - t) < 0.06 ? max(0, s) : t
    }

    /// the jog ring: a short push or pull of the tempo that fades back by itself
    func nudge(_ ticks: Int) {
        bend = max(-0.12, min(0.12, bend + Double(ticks) * 0.004))
        bendDecay?.invalidate()
        bendDecay = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] t in
            guard let self = self else { t.invalidate(); return }
            self.bend *= 0.8
            if abs(self.bend) < 0.0005 { self.bend = 0; t.invalidate() }
        }
    }

    /// the top of the wheel while touched: move through the track (a step per tick)
    func scrub(_ ticks: Int, fast: Bool = false) {
        seek(to: time + Double(ticks) * (fast ? 0.25 : 0.012))
    }

    // MARK: SECTIONS

    /// the part playing now (index into sections)
    func sectionIndex(_ t: Double) -> Int? {
        guard !sections.isEmpty else { return nil }
        return sections.lastIndex { $0.start <= t + 0.01 } ?? 0
    }

    /// bars from t to the next part (nil when it is the last)
    func barsToNext(_ t: Double) -> Int? {
        guard let i = sectionIndex(t), i + 1 < sections.count, let b = bpm else { return nil }
        return Int(((sections[i + 1].start - t) / (240 / b)).rounded(.up))
    }

    /// the start of this part, or of the one before when we are in the first two beats of this one (DJ Mantra's section_jump_prev)
    func previousSection() {
        guard let i = sectionIndex(time) else { return }
        let l = bpm.map { 60 / $0 } ?? 0.5
        let j = time - sections[i].start < 2 * l ? max(0, i - 1) : i
        seek(to: sections[j].start)
    }
    func nextSection() {
        guard let i = sectionIndex(time), i + 1 < sections.count else { return }
        seek(to: sections[i + 1].start)
    }

    // MARK: sound

    func applyRate() {
        let r = max(0.25, min(4, speed + bend))
        tp.rate = Float(r)
        tp.pitch = (keyLock ? 0 : Float(1200 * log2(r))) + Float(keyShift * 100)
    }

    func applyGain() {
        let v = Float(volume * xfade * pow(10, (gain - 0.5) * 24 / 20))
        strip.outputVolume = v; meter.volume = Double(v)
    }

    /// knob 0...1, middle = flat; right boosts up to +6 dB; left cuts as the Android EQ knob measures (docs/EQ_FILTER_VS_DJM.md:
    /// 20 % = -12 dB, 10 % = -20 dB), the linear gain (2v)^1.5, and the far left is a full kill (-96 dB, the most the EQ unit takes)
    static func db(_ v: Double) -> Float {
        if v >= 0.5 { return Float((v - 0.5) * 12) }
        if v < 0.012 { return -96 }
        return Float(max(-96, 30 * log10(2 * v)))
    }

    func applyEQ() {
        bandLow.globalGain = Deck.db(low); bandMid.globalGain = Deck.db(mid); bandHigh.globalGain = Deck.db(high)
    }
    /// tp -> Neural Mix -> eq (straight tp -> eq when the unit could not be made)
    func wireStem(_ e: AVAudioEngine, _ f: AVAudioFormat?) {
        if let s = stemUnit { e.connect(tp, to: s, format: f); e.connect(s, to: eq, format: f) } else { e.connect(tp, to: eq, format: f) }
    }
    /// eq -> the three band paths -> the strip's inputs 0, 1, 2
    func wireBands(_ e: AVAudioEngine, _ f: AVAudioFormat?) {
        let points: [AVAudioConnectionPoint] = [AVAudioConnectionPoint(node: bandLow, bus: 0), AVAudioConnectionPoint(node: bandMid, bus: 0),
                                                AVAudioConnectionPoint(node: bandHigh, bus: 0)]
        e.connect(eq, to: points, fromBus: 0, format: f)
        e.connect(bandLow, to: strip, fromBus: 0, toBus: 0, format: f)
        e.connect(bandMid, to: strip, fromBus: 0, toBus: 1, format: f)
        e.connect(bandHigh, to: strip, fromBus: 0, toBus: 2, format: f)
    }

    /// one knob filter: left = low-pass closing, right = high-pass opening, the middle does nothing
    func applyFilter() {
        let lp = eq.bands[3], hp = eq.bands[4]
        if let f = Deck.filterCut(filter) {
            if f.lowPass { lp.bypass = false; lp.frequency = Float(f.hz); hp.bypass = true }
            else { hp.bypass = false; hp.frequency = Float(f.hz); lp.bypass = true }
        } else { lp.bypass = true; hp.bypass = true }
    }
    /// the filter knob's cut: left of the middle a low-pass closing from 20 kHz to 150 Hz, right a high-pass opening from 20 Hz to 6 kHz
    static func filterCut(_ v: Double) -> (lowPass: Bool, hz: Double)? {
        if v < 0.47 { return (true, 20000 * pow(150.0 / 20000.0, (0.47 - v) / 0.47)) }
        if v > 0.53 { return (false, 20 * pow(6000.0 / 20.0, (v - 0.53) / 0.47)) }
        return nil
    }
}


/// the cue points of every track, kept between runs
enum CueStore {
    static func get(_ u: URL) -> [Double?] {
        let d = UserDefaults.standard.dictionary(forKey: "cuePoints") as? [String: [Double]] ?? [:]
        let v = d[u.path] ?? []
        return (0..<8).map { $0 < v.count && v[$0] >= 0 ? v[$0] : nil }
    }
    static func set(_ u: URL, _ c: [Double?]) {
        var d = UserDefaults.standard.dictionary(forKey: "cuePoints") as? [String: [Double]] ?? [:]
        d[u.path] = c.map { $0 ?? -1 }
        UserDefaults.standard.set(d, forKey: "cuePoints")
    }
}


/// a level meter on a node's output (an audio tap): peak and RMS in dBFS, and when asked a low band (one-pole low-pass at 246 Hz)
/// and a high band (one-pole high-pass at 2484 Hz), the Android EQ's crossovers, so a cut of LOW or HIGH can be read as a number.
/// The values fall back slowly (about 20 dB a second), as a meter does.
final class Meter {
    private let lock = NSLock()
    private var peakLin: Double = 0, rmsLin: Double = 0, lowLin: Double = 0, highLin: Double = 0
    private var lpState: Float = 0, hpPrev: Float = 0, hpState: Float = 0
    /// v24: the vocal band (150 Hz - 7 kHz) of the middle (L+R)/2 and of the sides (L-R)/2, to measure Neural Mix
    private var cHp: Float = 0, cHpX: Float = 0, cLp: Float = 0, sHp: Float = 0, sHpX: Float = 0, sLp: Float = 0
    private var centreLin: Double = 0, sideLin: Double = 0
    private var last = Date()
    /// the fader after the meter (strip volume x crossfader x gain): post-fader = measured x volume when the tap is before it
    var volume: Double = 1
    /// measured on v21: a tap on the strip mixer's output already carries its outputVolume (volume 0 -> silence)
    var tapIsPostFader = true

    func install(on node: AVAudioNode, bands: Bool) {
        node.removeTap(onBus: 0)
        node.installTap(onBus: 0, bufferSize: 2048, format: nil) { [weak self] buf, _ in self?.feed(buf, bands: bands) }
    }

    private func feed(_ buf: AVAudioPCMBuffer, bands: Bool) {
        guard let ch = buf.floatChannelData else { return }
        let n = Int(buf.frameLength), chans = Int(buf.format.channelCount)
        guard n > 0, chans > 0 else { return }
        let sr = Float(buf.format.sampleRate)
        let aL: Float = 1 - exp(-2 * Float.pi * 246 / sr), aH: Float = exp(-2 * Float.pi * 2484 / sr)
        var pk: Float = 0, sq: Double = 0, lq: Double = 0, hq: Double = 0, cq: Double = 0, sq2: Double = 0
        let a150: Float = exp(-2 * Float.pi * 150 / sr), a7k: Float = 1 - exp(-2 * Float.pi * 7000 / sr)
        var lp = lpState, hp = hpState, hpx = hpPrev
        let p0 = ch[0], p1 = ch[chans > 1 ? 1 : 0]
        for i in 0..<n {
            let x: Float = (p0[i] + p1[i]) * 0.5
            let ax: Float = max(abs(p0[i]), abs(p1[i]))
            if ax > pk { pk = ax }
            sq += Double(x * x)
            if bands {
                lp += aL * (x - lp); lq += Double(lp * lp)
                hp = aH * (hp + x - hpx); hpx = x; hq += Double(hp * hp)
                let side: Float = (p0[i] - p1[i]) * 0.5
                cHp = a150 * (cHp + x - cHpX); cHpX = x; cLp += a7k * (cHp - cLp); cq += Double(cLp * cLp)
                sHp = a150 * (sHp + side - sHpX); sHpX = side; sLp += a7k * (sHp - sLp); sq2 += Double(sLp * sLp)
            }
        }
        lpState = lp; hpState = hp; hpPrev = hpx
        let rms = sqrt(sq / Double(n)), lr = sqrt(lq / Double(n)), hr = sqrt(hq / Double(n))
        lock.lock()
        let now = Date(), dt = now.timeIntervalSince(last); last = now
        let fall = pow(10, -20 * min(1, dt) / 20)     // 20 dB a second
        peakLin = max(Double(pk), peakLin * fall); rmsLin = max(rms, rmsLin * fall)
        lowLin = max(lr, lowLin * fall); highLin = max(hr, highLin * fall)
        centreLin = max(sqrt(cq / Double(n)), centreLin * fall); sideLin = max(sqrt(sq2 / Double(n)), sideLin * fall)
        lock.unlock()
    }

    static func db(_ x: Double) -> Double { x > 1e-6 ? 20 * log10(x) : -120 }

    /// the values now (the fall since the last buffer included, so a stopped deck reads silence)
    func read() -> (peak: Double, rms: Double, low: Double, high: Double) {
        lock.lock(); defer { lock.unlock() }
        let dt = Date().timeIntervalSince(last)
        let fall = dt > 0.15 ? pow(10, -20 * min(6, dt) / 20) : 1
        return (Meter.db(peakLin * fall), Meter.db(rmsLin * fall), Meter.db(lowLin * fall), Meter.db(highLin * fall))
    }
    /// the vocal band of the middle and of the sides (dBFS)
    func vocalBand() -> (centre: Double, side: Double) {
        lock.lock(); defer { lock.unlock() }
        let dt = Date().timeIntervalSince(last)
        let fall = dt > 0.15 ? pow(10, -20 * min(6, dt) / 20) : 1
        return (Meter.db(centreLin * fall), Meter.db(sideLin * fall))
    }
    /// for the meter beside the fader: what reaches the master from this deck
    var post: (rms: Double, peak: Double) {
        let r = read(), k = tapIsPostFader ? 0 : Meter.db(volume)
        return (r.rms + k, r.peak + k)
    }
}