// Analysis.swift: one pass over the file, read in pieces (never the whole song in memory). It measures the waveform the way
// DJ Mantra (Android) does, so its SECTIONS finder gets the numbers it was tuned on: 441 points a second, three bands split at
// 200 Hz and 2500 Hz (DJ Mantra's "djay bands", analyzerwaveform.cpp), each point the band's peak, 0...255. From the same pass:
// the tempo and the first beat. Then SECTIONS (Sections.swift) on the beat grid.
import AVFoundation
import Accelerate

struct Wave {
    static let perSecond = 441.0
    var low: [UInt8]
    var mid: [UInt8]
    var high: [UInt8]
    var count: Int { low.count }
    /// loudest band at a point, 0...1 (drawing)
    func peak(_ i: Int) -> Float { Float(max(low[i], mid[i], high[i])) / 255 }
}

struct AnalysisResult { let wave: Wave; let bpm: Double?; let offset: Double?; var sections: [Section]; var key: String? = nil }

/// a 2nd-order filter (RBJ cookbook); two in a row make the 4th order of DJ Mantra's Bessel bands
struct Biquad {
    var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0, z1 = 0.0, z2 = 0.0
    init(low f: Double, sr: Double) { set(f, sr, high: false) }
    init(high f: Double, sr: Double) { set(f, sr, high: true) }
    mutating func set(_ f: Double, _ sr: Double, high: Bool) {
        let w = 2 * Double.pi * f / sr, c = cos(w), al = sin(w) / (2 * 0.7071)
        let a0 = 1 + al
        if high { b0 = (1 + c) / 2 / a0; b1 = -(1 + c) / a0; b2 = (1 + c) / 2 / a0 }
        else { b0 = (1 - c) / 2 / a0; b1 = (1 - c) / a0; b2 = (1 - c) / 2 / a0 }
        a1 = -2 * c / a0; a2 = (1 - al) / a0
    }
    mutating func run(_ x: Double) -> Double {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }
}

enum Analysis {
    static func run(_ u: URL, known: (bpm: Double, offset: Double)? = nil, hint: Double? = nil) -> AnalysisResult? {
        guard let f = try? AVAudioFile(forReading: u) else { return nil }
        let fmt = f.processingFormat
        let sr = fmt.sampleRate
        let ch = Int(fmt.channelCount)
        let hop = sr / Wave.perSecond
        let chunk: AVAudioFrameCount = 1 << 16
        guard let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: chunk) else { return nil }
        let n0 = Int(Double(f.length) / hop) + 2
        var low: [UInt8] = [], mid: [UInt8] = [], high: [UInt8] = [], energy: [Float] = []
        low.reserveCapacity(n0); mid.reserveCapacity(n0); high.reserveCapacity(n0); energy.reserveCapacity(n0)
        var lp1 = Biquad(low: 200, sr: sr), lp2 = Biquad(low: 200, sr: sr)
        var bh1 = Biquad(high: 200, sr: sr), bh2 = Biquad(high: 200, sr: sr), bl1 = Biquad(low: 2500, sr: sr), bl2 = Biquad(low: 2500, sr: sr)
        var hp1 = Biquad(high: 2500, sr: sr), hp2 = Biquad(high: 2500, sr: sr)
        var pl = 0.0, pm = 0.0, ph = 0.0, sum = 0.0
        var pos = 0.0, next = hop
        var timbre = Timbre(sr: sr)
        func q(_ v: Double) -> UInt8 { UInt8(min(255, v * 255 + 0.5)) }
        while f.framePosition < f.length {
            do { try f.read(into: buf, frameCount: chunk) } catch { break }
            let len = Int(buf.frameLength); if len == 0 { break }
            guard let data = buf.floatChannelData else { break }
            for i in 0..<len {
                var x = 0.0
                for c in 0..<ch { x += Double(data[c][i]) }
                x /= Double(ch)
                let l = lp2.run(lp1.run(x)), m = bl2.run(bl1.run(bh2.run(bh1.run(x)))), h = hp2.run(hp1.run(x))
                pl = max(pl, abs(l)); pm = max(pm, abs(m)); ph = max(ph, abs(h)); sum += x * x
                timbre.push(Float(x))
                pos += 1
                if pos >= next {
                    low.append(q(pl)); mid.append(q(pm)); high.append(q(ph))
                    energy.append(Float(sum / hop))
                    pl = 0; pm = 0; ph = 0; sum = 0; next += hop
                }
            }
        }
        let wave = Wave(low: low, mid: mid, high: high)
        var bpm: Double?, off: Double?
        if let k = known { bpm = k.bpm; off = k.offset } else { (bpm, off) = tempo(energy, hint: hint) }
        var secs: [Section] = []
        if let b = bpm, let o = off { secs = Sections.find(wave, bpm: b, offset: o, timbre: timbre.frames, timbreRate: timbre.rate) }
        return AnalysisResult(wave: wave, bpm: bpm, offset: off, sections: secs)
    }

    /// tempo from the rises of loudness (onsets), by autocorrelation between 70 and 180 BPM, folded to 85...175;
    /// the first beat is the phase whose beats land on the most onsets
    /// hint: a tempo already known (djay Pro's analysis of the same title): it is taken as it is, only the first beat is searched
    static func tempo(_ e0: [Float], hint: Double? = nil) -> (Double?, Double?) {
        // 441 points a second is more than the tempo needs: 147 (three points into one)
        let k = 3
        var e: [Float] = []
        e.reserveCapacity(e0.count / k + 1)
        var i0 = 0
        while i0 + k <= e0.count { e.append((e0[i0] + e0[i0 + 1] + e0[i0 + 2]) / 3); i0 += k }
        let fps = Wave.perSecond / Double(k)
        guard e.count > Int(fps * 20) else { return (nil, nil) }
        var on = [Float](repeating: 0, count: e.count)
        for i in 1..<e.count { on[i] = max(0, log(e[i] + 1e-7) - log(e[i - 1] + 1e-7)) }
        let w = 15
        var smooth = on
        var acc: Float = 0
        for i in 0..<on.count { acc += on[i]; if i >= w { acc -= on[i - w] }; smooth[i] = max(0, on[i] - acc / Float(min(i + 1, w))) }
        on = smooth
        // Tuned against djay Pro 6 on 228 songs (12.12.2026, DJ_MANTRA_SWIFT_PRIVATE tools/tune): the autocorrelation of the
        // whole track; every tempo from 60 to 200 is scored by its beat, two beats and four beats, minus the triplet lags
        // (a swung track otherwise comes out at 4:3), with a soft preference around 110; then the peak is sharpened on the
        // two- and four-beat lags.
        let maxLag = Int(fps * 60 / 55 * 4) + 4
        guard on.count > maxLag * 2 else { return (nil, nil) }
        var ac = [Double](repeating: 0, count: maxLag + 2)
        on.withUnsafeBufferPointer { p in
            for lag in 0...maxLag + 1 {
                var s: Float = 0
                vDSP_dotpr(p.baseAddress!, 1, p.baseAddress! + lag, 1, &s, vDSP_Length(on.count - lag))
                ac[lag] = Double(s)
            }
        }
        guard ac[0] > 0 else { return (nil, nil) }
        let a0 = ac[0]
        for i in 0..<ac.count { ac[i] /= a0 }
        func at(_ x: Double) -> Double {
            let j = Int(x)
            guard j >= 1, j + 1 < ac.count else { return 0 }
            return ac[j] * (1 - (x - Double(j))) + ac[j + 1] * (x - Double(j))
        }
        var bestB = 0.0, topScore = -Double.infinity
        var cand = 60.0
        while cand < 200 {
            let lag = fps * 60 / cand
            var sc = at(lag) + 0.5 * at(lag * 2) + 0.25 * at(lag * 4) - 0.3 * (at(lag / 3) + at(lag * 2 / 3))
            let z = log2(cand / 110) / 0.6
            sc *= exp(-0.5 * z * z)
            if sc > topScore { topScore = sc; bestB = cand }
            cand += 0.25
        }
        guard bestB > 0 else { return (nil, nil) }
        var lagB = fps * 60 / bestB
        for k in [2.0, 4.0] {
            let x = lagB * k, w = max(2, Int(x * 0.012)), j0 = Int(x.rounded())
            let lo = max(1, j0 - w), hi = min(ac.count - 2, j0 + w)
            if hi <= lo { break }
            var j = lo
            for i in lo...hi where ac[i] > ac[j] { j = i }
            if ac[j] <= 0 { break }
            let y0 = ac[j - 1], y1 = ac[j], y2 = ac[j + 1], d = y0 - 2 * y1 + y2
            lagB = (Double(j) + (abs(d) > 1e-12 ? 0.5 * (y0 - y2) / d : 0)) / k
        }
        var bpm = (60 * fps / lagB * 100).rounded() / 100
        if let h = hint, h > 40, h < 250 { bpm = h }
        let period = 60 / bpm * fps
        var bestP = 0.0, bestS: Float = -1
        for p in stride(from: 0.0, to: period, by: 1) {
            var s: Float = 0, j = 0.0
            while true {
                let idx = Int(p + j * period); if idx >= on.count { break }
                s += on[idx]; j += 1
            }
            if s > bestS { bestS = s; bestP = p }
        }
        return (bpm, bestP / fps)
    }
}
