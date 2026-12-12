// KeyDetect.swift: the musical key of a song and of every SECTION of it (Marko, 11.12.2026: "key detection should be on every section
// change ... overall key in the display, averaging, but each section can have its own key ... change and sync the key").
// Method: the track is decimated to about 11 kHz, an FFT of 4096 points every 2048 samples gives a chroma vector (12 pitch classes
// from 110 to 1760 Hz); the chroma of a section (or of the whole song) is correlated with the Krumhansl-Kessler major and minor
// profiles in all 12 rotations. First version, to be compared with djay Pro song by song and tuned (docs/analysis-compare.md).
import AVFoundation
import Accelerate

enum Keys {
    static let names = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
    static let major: [Double] = [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88]
    static let minor: [Double] = [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17]
    static let camelotMajor = [8, 3, 10, 5, 12, 7, 2, 9, 4, 11, 6, 1]
    static let camelotMinor = [5, 12, 7, 2, 9, 4, 11, 6, 1, 8, 3, 10]

    /// "Am", "C", "F#m": tonic and minor
    static func parse(_ k: String) -> (pc: Int, minor: Bool)? {
        let m = k.hasSuffix("m"), t = m ? String(k.dropLast()) : k
        guard let i = names.firstIndex(of: t) else { return nil }
        return (i, m)
    }
    static func name(_ pc: Int, _ minor: Bool) -> String { names[((pc % 12) + 12) % 12] + (minor ? "m" : "") }
    static func camelot(_ k: String) -> String {
        guard let p = parse(k) else { return "" }
        return p.minor ? "\(camelotMinor[p.pc])A" : "\(camelotMajor[p.pc])B"
    }
    /// the key moved by semitones
    static func shifted(_ k: String, _ semis: Int) -> String {
        guard semis != 0, let p = parse(k) else { return k }
        return name(p.pc + semis, p.minor)
    }
    /// semitones (-6...6) to move `mine` so that it matches `theirs`; major and minor are compared through their relative minor
    static func shiftToMatch(mine: String, theirs: String) -> Int? {
        guard let a = parse(mine), let b = parse(theirs) else { return nil }
        let am = a.minor ? a.pc : (a.pc + 9) % 12, bm = b.minor ? b.pc : (b.pc + 9) % 12
        var d = (bm - am) % 12; if d > 6 { d -= 12 }; if d < -5 { d += 12 }
        return d
    }

    /// profiles from electronic dance music (Faraldo's EDM-A): the closest to djay Pro on the 225 test songs (147 equal,
    /// Krumhansl-Kessler 143), 12.12.2026
    static let edmMajor: [Double] = [0.1652, 0.0475, 0.0829, 0.0669, 0.0999, 0.0927, 0.0529, 0.1316, 0.0522, 0.0744, 0.0694, 0.0641]
    static let edmMinor: [Double] = [0.1724, 0.0534, 0.0761, 0.1004, 0.0562, 0.0853, 0.0498, 0.1345, 0.0746, 0.0500, 0.0919, 0.0555]

    private static func best(_ c: [Double]) -> (key: String, score: Double)? {
        guard c.reduce(0, +) > 0 else { return nil }
        let mc = c.reduce(0, +) / 12
        let x = c.map { $0 - mc }, sx = sqrt(x.reduce(0) { $0 + $1 * $1 })
        guard sx > 0 else { return nil }
        var bestK = "", bestS = -2.0
        for (prof, isMinor) in [(Keys.edmMajor, false), (Keys.edmMinor, true)] {
            let pm = prof.reduce(0, +) / 12
            let p = prof.map { $0 - pm }, sp = sqrt(p.reduce(0) { $0 + $1 * $1 })
            for r in 0..<12 {
                var dot = 0.0
                for i in 0..<12 { dot += x[(i + r) % 12] * p[i] }
                let s = dot / (sx * sp)
                if s > bestS { bestS = s; bestK = name(r, isMinor) }
            }
        }
        return (bestK, bestS)
    }

    /// chroma frames: (time in seconds, 12 values)
    static func chroma(_ u: URL) -> [(Double, [Double])]? {
        guard let f = try? AVAudioFile(forReading: u) else { return nil }
        let fmt = f.processingFormat, sr = fmt.sampleRate, ch = Int(fmt.channelCount)
        let dec = max(1, Int((sr / 11025).rounded())), sr2 = sr / Double(dec)
        let n = 4096, hop = 2048, log2n = vDSP_Length(12)
        guard let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)),
              let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: 1 << 16) else { return nil }
        defer { vDSP_destroy_fftsetup(setup) }
        var window = [Float](repeating: 0, count: n)
        vDSP_hann_window(&window, vDSP_Length(n), Int32(vDSP_HANN_NORM))
        // bin -> pitch class
        var pcOf = [Int](repeating: -1, count: n / 2)
        for k in 1..<n / 2 {
            let hz = Double(k) * sr2 / Double(n)
            if hz >= 110, hz <= 1760 { pcOf[k] = ((Int((12 * log2(hz / 440) + 69).rounded()) % 12) + 12) % 12 }
        }
        var mono = [Float]()
        var out = [(Double, [Double])]()
        var real = [Float](repeating: 0, count: n / 2), imag = [Float](repeating: 0, count: n / 2)
        var frame = [Float](repeating: 0, count: n), consumed = 0
        func flush() {
            while mono.count >= n {
                for i in 0..<n { frame[i] = mono[i] * window[i] }
                var mags = [Float](repeating: 0, count: n / 2)
                frame.withUnsafeBufferPointer { fp in
                    fp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: n / 2) { cp in
                        real.withUnsafeMutableBufferPointer { rp in
                            imag.withUnsafeMutableBufferPointer { ip in
                                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                                vDSP_ctoz(cp, 2, &split, 1, vDSP_Length(n / 2))
                                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                                vDSP_zvmags(&split, 1, &mags, 1, vDSP_Length(n / 2))
                            }
                        }
                    }
                }
                var c = [Double](repeating: 0, count: 12)
                for k in 1..<n / 2 where pcOf[k] >= 0 { c[pcOf[k]] += Double(mags[k]) }      // power, each frame then to sum 1
                let s = c.reduce(0, +)
                if s > 0 { out.append((Double(consumed) * Double(dec) / sr, c.map { $0 / s })) }
                mono.removeFirst(hop); consumed += hop
            }
        }
        while f.framePosition < f.length {
            do { try f.read(into: buf, frameCount: 1 << 16) } catch { break }
            let cnt = Int(buf.frameLength); if cnt == 0 { break }
            guard let d = buf.floatChannelData else { break }
            var i = 0
            while i + dec <= cnt {
                var s: Float = 0
                for c in 0..<ch { for j in 0..<dec { s += d[c][i + j] } }
                mono.append(s / Float(ch * dec)); i += dec
            }
            flush()
        }
        return out.isEmpty ? nil : out
    }

    /// the overall key and the sections with their own keys (a section too short or too unclear takes the overall key)
    static func detect(_ u: URL, _ sections: [Section]) -> (overall: String?, sections: [Section]) {
        guard let fr = chroma(u) else { return (nil, sections) }
        func sum(_ a: Double, _ b: Double) -> [Double] {
            var c = [Double](repeating: 0, count: 12)
            for (t, v) in fr where t >= a && t < b { for i in 0..<12 { c[i] += v[i] } }
            return c
        }
        let overall = best(sum(0, .infinity))
        var secs = sections
        for i in secs.indices {
            let a = secs[i].start, b = i + 1 < secs.count ? secs[i + 1].start : (fr.last?.0 ?? a) + 1
            if b - a >= 6, let k = best(sum(a, b)), k.score >= 0.45 { secs[i].key = k.key } else { secs[i].key = overall?.key }
        }
        return (overall?.key, secs)
    }
}

extension Deck {
    /// the key now: the one of the section under the playhead, else the overall, moved by the key shift
    var keyNow: String? {
        let base = sectionIndex(time).flatMap { sections[$0].key } ?? key
        return base.map { Keys.shifted($0, keyShift) }
    }
    func sectionKeyText(_ i: Int) -> String {
        guard i < sections.count, let k = sections[i].key else { return "" }
        return Keys.shifted(k, keyShift) + " " + Keys.camelot(Keys.shifted(k, keyShift))
    }
    func shiftKey(_ d: Int) { keyShift = max(-12, min(12, keyShift + d)) }
    /// move this deck's key (of the part now) to the other deck's key now
    func matchKey() {
        let o = DJEngine.shared.other(self)
        let base = sectionIndex(time).flatMap { sections[$0].key } ?? key
        guard let mine = base, let theirs = o.keyNow, let s = Keys.shiftToMatch(mine: mine, theirs: theirs) else { return }
        keyShift = s
    }
}
