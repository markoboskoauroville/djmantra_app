// Timbre.swift (v20, 12.12.2026): the colour of the sound for the SECTIONS finder, made in the same pass as the waveform.
// One frame every 2048 samples: Hann window, FFT, 40 mel bands up to 8 kHz, logarithm, the first 13 cosine coefficients (MFCC).
// Measured against djay Pro's parts on 97 songs (DJ_MANTRA_SWIFT_PRIVATE docs/PARITY.md, tools/tune/sec/appmfcc.py): the
// three bands alone find 73 % of its borders, bands and this timbre together 85 %.
import Foundation
import Accelerate

struct Timbre {
    static let size = 2048, half = 1024, mels = 40, coefs = 13
    let sr: Double
    var frames: [[Float]] = []
    /// frames a second
    var rate: Double { sr / Double(Timbre.size) }
    private var buf = [Float](repeating: 0, count: Timbre.size)
    private var fill = 0
    private let window: [Float]
    private let setup: FFTSetup
    private let filters: [(Int, [Float])]
    private let cosines: [[Float]]

    init(sr: Double) {
        self.sr = sr
        var w = [Float](repeating: 0, count: Timbre.size)
        vDSP_hann_window(&w, vDSP_Length(Timbre.size), Int32(vDSP_HANN_NORM))
        window = w
        setup = vDSP_create_fftsetup(11, FFTRadix(kFFTRadix2))!
        func mel(_ f: Double) -> Double { 2595 * log10(1 + f / 700) }
        func hz(_ m: Double) -> Double { 700 * (pow(10, m / 2595) - 1) }
        let top = mel(min(8000, sr / 2)), n = Timbre.mels
        var edges: [Double] = []
        for e in 0...(n + 1) { let f: Double = hz(top * Double(e) / Double(n + 1)); edges.append(f * Double(Timbre.size) / sr) }
        var fs: [(Int, [Float])] = []
        for m in 0..<n {
            let a = edges[m], c = edges[m + 1], b = edges[m + 2]
            let from = max(0, Int(a.rounded(.up))), to = min(Timbre.half - 1, Int(b.rounded(.down)))
            var ws: [Float] = []
            if to >= from {
                for k in from...to {
                    let x = Double(k)
                    let up: Double = (x - a) / max(1e-9, c - a)
                    let down: Double = (b - x) / max(1e-9, b - c)
                    let v: Double = x <= c ? up : down
                    ws.append(Float(max(0.0, v)))
                }
            }
            if ws.isEmpty { ws = [1] }
            fs.append((min(from, Timbre.half - 1), ws))
        }
        filters = fs
        var cs: [[Float]] = []
        for c in 0..<Timbre.coefs {
            var row: [Float] = []
            for m in 0..<n { let ang: Double = Double.pi * Double(c) * (Double(m) + 0.5) / Double(n); row.append(Float(cos(ang))) }
            cs.append(row)
        }
        cosines = cs
    }

    mutating func push(_ x: Float) {
        buf[fill] = x
        fill += 1
        if fill == Timbre.size { frames.append(frame()); fill = 0 }
    }

    private func frame() -> [Float] {
        var x = [Float](repeating: 0, count: Timbre.size)
        vDSP_vmul(buf, 1, window, 1, &x, 1, vDSP_Length(Timbre.size))
        var re = [Float](repeating: 0, count: Timbre.half), im = [Float](repeating: 0, count: Timbre.half)
        var mag = [Float](repeating: 0, count: Timbre.half)
        re.withUnsafeMutableBufferPointer { r in
            im.withUnsafeMutableBufferPointer { i in
                var split = DSPSplitComplex(realp: r.baseAddress!, imagp: i.baseAddress!)
                x.withUnsafeBufferPointer { p in
                    p.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: Timbre.half) { c in
                        vDSP_ctoz(c, 2, &split, 1, vDSP_Length(Timbre.half))
                    }
                }
                vDSP_fft_zrip(setup, &split, 1, 11, FFTDirection(FFT_FORWARD))
                mag.withUnsafeMutableBufferPointer { m in vDSP_zvmags(&split, 1, m.baseAddress!, 1, vDSP_Length(Timbre.half)) }
            }
        }
        var lm = [Float](repeating: 0, count: Timbre.mels)
        for (m, f) in filters.enumerated() {
            var s: Float = 0
            for (k, w) in f.1.enumerated() where f.0 + k < Timbre.half { s += w * mag[f.0 + k] }
            lm[m] = log(s + 1e-10)
        }
        var out = [Float](repeating: 0, count: Timbre.coefs)
        for c in 0..<Timbre.coefs {
            var s: Float = 0
            for m in 0..<Timbre.mels { s += lm[m] * cosines[c][m] }
            out[c] = s
        }
        return out
    }
}
