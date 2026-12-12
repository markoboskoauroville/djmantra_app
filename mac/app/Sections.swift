// Sections.swift: DJ Mantra's SECTIONS (our answer to djay Pro 6's TrackSense), ported line for line from the Android app
// (djmantra_app src/engine/controls/sectiondetector.cpp, detector v3 "energy changes" at sensitivity 3, and
// src/analyzer/sectionnames.cpp, V96 vocabularies club / song, intro and outro). Same constants, same learned model, so a
// track gets the same parts on the Mac as on the phone. In: the waveform's three bands at 441 points a second and the beat grid.
import Foundation

struct Section: Codable, Hashable {
    var start: Double      // seconds
    var name: String
    var key: String? = nil // the key of this part ("Am", "F#"), see KeyDetect.swift
}

enum Sections {
    typealias Bands = (Double, Double, Double)
    static let floorK = 4.0, evenDb = 4.0
    static let introSearch = 9, outroSearch = 12, outroSkip = 4

    // the learned model (testing/sections/learn/learn.py, 12.10.2026)
    static let w: [Double] = [-0.209382, 0.453735, 0.252804, -0.19666, 0.210246, 0.123065, -0.125752, 0.169679, -0.0496278, 0.0465346,
                              -0.119272, -0.0208984, -0.0993343, 0.228287, 0.211971, -0.0247236, -0.0761221, -0.04336, -0.336709, 0.20421]
    static let bias = -0.17862991077174878
    static let mu: [Double] = [0.280492, 0.208267, 0.162295, 0.173146, 0.191839, 0.275827, 0.267643, 0.168424, 0.250137, 0.240638,
                               0.170458, 0.219792, 0.229267, 0.349417, 0.252799, 0.128049, 0.0658737, 0.0143942, 0.0143942, 4.58622]
    static let sd: [Double] = [0.258823, 0.205962, 0.18109, 0.195467, 0.280045, 0.298463, 0.354939, 0.281898, 0.292713, 0.332933,
                               0.27281, 0.264326, 0.316374, 0.358401, 0.434617, 0.334144, 0.248061, 0.119109, 0.119109, 0.716047]
    static let threshold = 0.5, gap = 3, majorChange = 0.5, majorBars = 8
    static let majorWeight = [1.5, 1.0, 1.0]

    static let colors: [String: (Double, Double, Double)] = [
        "INTRO": (0x5A, 0xA2, 0xF0), "VERSE": (0x6C, 0xCB, 0x72), "CHORUS": (0xFF, 0x8F, 0xB8), "BRIDGE": (0xB4, 0x8C, 0xFF),
        "BUILD-UP": (0xFF, 0xA9, 0x4D), "DROP": (0xFF, 0x6B, 0x5E), "BREAKDOWN": (0x46, 0xC9, 0xC0), "MAIN": (0x8F, 0x9B, 0xD6),
        "OUTRO": (0x4A, 0x6F, 0xC4), "AMBIENT": (0x7F, 0xD8, 0xFF), "PART A": (0xC9, 0xB2, 0x7A), "PART B": (0x9A, 0xB0, 0xC9),
        "PART C": (0xC9, 0x9A, 0xB8)]
    static func rgb(_ name: String) -> (Double, Double, Double) {
        let c = colors[name] ?? (0x6B, 0x76, 0xA8); return (c.0 / 255, c.1 / 255, c.2 / 255)
    }

    // MARK: helpers

    static func spanMean(_ p: [Bands], _ from: Double, _ to: Double) -> Bands {
        let n = p.count
        let a = max(0, min(n - 1, Int(from.rounded())))
        let b = max(a + 1, min(n, Int(to.rounded())))
        var s = (0.0, 0.0, 0.0)
        for i in a..<b { s.0 += p[i].0; s.1 += p[i].1; s.2 += p[i].2 }
        let d = Double(b - a)
        return (s.0 / d, s.1 / d, s.2 / d)
    }
    static func get(_ b: Bands, _ c: Int) -> Double { c == 0 ? b.0 : (c == 1 ? b.1 : b.2) }
    static func logB(_ b: Bands) -> Bands { (log1p(b.0), log1p(b.1), log1p(b.2)) }

    static func checker(_ ssm: [[Double]], _ half: Int) -> [Double] {
        let n = ssm.count
        var g = [Double](repeating: 0, count: 2 * half)
        for i in 0..<(2 * half) { let x = -1.5 + 3.0 * Double(i) / Double(max(1, 2 * half - 1)); g[i] = exp(-0.5 * x * x) }
        var nov = [Double](repeating: 0, count: n); var peak = 0.0
        for i in 0..<n {
            var s = 0.0
            for r in 0..<(2 * half) {
                let row = max(0, min(n - 1, i - half + r))
                for k in 0..<(2 * half) {
                    let col = max(0, min(n - 1, i - half + k))
                    s += g[r] * g[k] * (((r < half) == (k < half)) ? 1 : -1) * ssm[row][col]
                }
            }
            nov[i] = max(0, s); peak = max(peak, nov[i])
        }
        return nov.map { $0 / (peak + 1e-9) }
    }

    static func energyChange(_ b3: [Bands], _ starts: [Int], _ i: Int) -> Double {
        let nb = b3.count
        let lo = i > 0 ? starts[i - 1] : 0, hi = i + 1 < starts.count ? starts[i + 1] : nb, k = starts[i]
        let from = max(lo, k - majorBars), to = min(hi, k + majorBars)
        var best = 0.0
        for c in 0..<3 {
            var before = 0.0, after = 0.0
            if k > from { for j in from..<k { before += get(b3[j], c) / Double(k - from) } }
            if to > k { for j in k..<to { after += get(b3[j], c) / Double(to - k) } }
            best = max(best, majorWeight[c] * abs(log((after + floorK) / (before + floorK))))
        }
        return best
    }

    static func majorOnly(_ b3: [Bands], _ s0: [Int], _ minChange: Double) -> [Int] {
        let nb = b3.count
        var starts = s0.filter { $0 > 0 && $0 < nb }
        while !starts.isEmpty {
            var weakest = 0, ws = energyChange(b3, starts, 0)
            for i in 1..<starts.count { let v = energyChange(b3, starts, i); if v < ws { ws = v; weakest = i } }
            if ws >= minChange { break }
            starts.remove(at: weakest)
        }
        return starts
    }

    static func percentile(_ v0: [Double], _ p: Double) -> Double {
        guard !v0.isEmpty else { return 0 }
        let v = v0.sorted()
        return v[min(v.count - 1, Int(p / 100 * Double(v.count - 1) + 0.5))]
    }

    // MARK: detector v3 (energy changes, level 3)

    // MARK: V4 (12.12.2026): parts as djay Pro cuts them, measured on 97 songs (DJ_MANTRA_SWIFT_PRIVATE docs/PARITY.md)
    // Müller, Fundamentals of Music Processing, 4.4.1: the three bands per BEAT -> self-similarity -> checkerboard novelty at
    // 8 and 16 beats -> the downbeat is the beat phase that collects most novelty -> dynamic programming over the part
    // lengths djay uses (8 bars 523 times, 16 bars 184, 4 bars 81 ...), each border paid by the novelty at its bar.
    static let v4Prior: [(Int, Double)] = [(3, 4), (4, 81), (5, 7), (6, 5), (7, 24), (8, 523), (9, 33), (10, 14), (11, 6), (12, 38),
                                           (13, 4), (14, 6), (15, 14), (16, 184), (17, 11), (18, 8), (20, 15), (24, 13), (32, 4)]
    static let v4Weight = 5.0, v4Cost = 0.2

    static func checker95(_ ssm: [[Double]], _ half: Int) -> [Double] {
        let n = ssm.count, m = 2 * half
        var g = [Double](repeating: 0, count: m)
        for i in 0..<m { let x = -1.5 + 3.0 * Double(i) / Double(max(1, m - 1)); g[i] = exp(-0.5 * x * x) }
        var norm = 0.0
        for r in 0..<m { for k in 0..<m { norm += g[r] * g[k] } }
        var nov = [Double](repeating: 0, count: n)
        for i in 0..<n {
            var s = 0.0
            for r in 0..<m {
                let row = max(0, min(n - 1, i - half + r))
                for k in 0..<m {
                    let col = max(0, min(n - 1, i - half + k))
                    s += g[r] * g[k] * (((r < half) == (k < half)) ? 1 : -1) * ssm[row][col]
                }
            }
            nov[i] = max(0, s / norm)
        }
        let p = percentile(nov, 95)
        return nov.map { $0 / (p + 1e-9) }
    }

    /// rows of features -> each column to zero mean and unit spread, each row to unit length -> the cosine self-similarity
    static func selfSimilarity(_ f0: [[Double]]) -> [[Double]] {
        var f = f0
        let n = f.count, w = f.first?.count ?? 0
        for c in 0..<w {
            var mean = 0.0
            for i in 0..<n { mean += f[i][c] }
            mean /= Double(max(1, n))
            var v = 0.0
            for i in 0..<n { let d = f[i][c] - mean; v += d * d }
            let sd = (v / Double(max(1, n))).squareRoot() + 1e-6
            for i in 0..<n { f[i][c] = (f[i][c] - mean) / sd }
        }
        for i in 0..<n {
            var l = 0.0
            for c in 0..<w { l += f[i][c] * f[i][c] }
            l = l.squareRoot() + 1e-9
            for c in 0..<w { f[i][c] /= l }
        }
        var ssm = [[Double]](repeating: [Double](repeating: 0, count: n), count: n)
        for i in 0..<n { for k in i..<n { var v = 0.0; for c in 0..<w { v += f[i][c] * f[k][c] }; ssm[i][k] = v; ssm[k][i] = v } }
        return ssm
    }

    static func beatsV4(_ points: [Bands], _ beats: [Double], _ bpb: Int, _ mf: [[Double]] = []) -> (downbeat: Int, starts: [Int]) {
        let n = beats.count - 1
        guard !points.isEmpty, n >= 16 * bpb else { return (0, []) }
        // the three bands of every beat (log) and, when the analysis made it, the timbre of every beat: one novelty from each
        var f = [[Double]](repeating: [0, 0, 0], count: n)
        for i in 0..<n { let b = logB(spanMean(points, beats[i], beats[i + 1])); f[i] = [b.0, b.1, b.2] }
        let ssm = selfSimilarity(f)
        var a = checker95(ssm, 2 * bpb), b = checker95(ssm, 4 * bpb)
        if mf.count >= n {
            let ssm2 = selfSimilarity(Array(mf.prefix(n)))
            let a2 = checker95(ssm2, 2 * bpb), b2 = checker95(ssm2, 4 * bpb)
            for i in 0..<n { a[i] = (a[i] + a2[i]) / 2; b[i] = (b[i] + b2[i]) / 2 }
        }
        var loc = [Double](repeating: 0, count: n)
        for i in 0..<n { var m = 0.0; for k in max(0, i - 1)...min(n - 1, i + 1) { m = max(m, (a[k] + b[k]) / 2) }; loc[i] = m }
        // the downbeat: the phase whose 16 strongest bars carry most change
        var downbeat = 0, best = -1.0
        for p in 0..<bpb {
            var v: [Double] = []
            var i = p
            while i < n { v.append(loc[i]); i += bpb }
            let top = v.sorted(by: >).prefix(16).reduce(0, +)
            if top > best { best = top; downbeat = p }
        }
        var s: [Double] = []
        var i = downbeat
        while i < n { s.append(loc[i] - v4Cost); i += bpb }
        // best(k) = max over a likely length L of best(k - L) + log p(L) + weight * novelty(k); the first and the last part are free
        let nb = s.count, total = v4Prior.reduce(0.0) { $0 + $1.1 }
        var score = [Double](repeating: -1e9, count: nb + 1), back = [Int](repeating: 0, count: nb + 1)
        score[0] = 0
        if nb > 1 { for k in 1..<min(nb, 35) { score[k] = v4Weight * s[k] + log(1.0 / 34.0) } }
        for k in 1...nb {
            for (len, cnt) in v4Prior {
                let j = k - len
                if j < 1 { continue }
                let v = score[j] + log(cnt / total) + (k < nb ? v4Weight * s[k] : 0)
                if v > score[k] { score[k] = v; back[k] = j }
            }
        }
        var end = nb, bestEnd = -1e18
        for k in max(1, nb - 40)...nb { let v = score[k] + (k == nb ? 0 : log(1.0 / 40.0)); if v > bestEnd { bestEnd = v; end = k } }
        var cuts: [Int] = []
        var k = end
        while k > 0 { if k < nb { cuts.append(k) }; k = back[k] }
        return (downbeat, cuts.sorted().map { downbeat + $0 * bpb })
    }

    static func beatsV3(_ points: [Bands], _ beats: [Double], _ bpb: Int) -> (downbeat: Int, starts: [Int]) {
        guard !points.isEmpty, beats.count >= 16 * bpb else { return (0, []) }
        var downbeat = 0, bestChange = -1.0
        for p in 0..<bpb {
            var change = 0.0, prev = (0.0, 0.0, 0.0), first = true
            var i = p
            while i + bpb < beats.count {
                let now = logB(spanMean(points, beats[i], beats[i + bpb]))
                if !first { change += abs(now.0 - prev.0) + abs(now.1 - prev.1) + abs(now.2 - prev.2) }
                prev = now; first = false; i += bpb
            }
            if change > bestChange { bestChange = change; downbeat = p }
        }
        var barBeat: [Int] = []
        var i = downbeat
        while i + bpb < beats.count { barBeat.append(i); i += bpb }
        let nb = barBeat.count
        guard nb >= 16 else { return (downbeat, []) }
        var b3 = [Bands](repeating: (0, 0, 0), count: nb)
        var quarters = [[Double]](repeating: [Double](repeating: 0, count: 12), count: nb)
        var peak = (1e-9, 1e-9, 1e-9)
        for k in 0..<nb {
            let from = beats[barBeat[k]], to = beats[barBeat[k] + bpb]
            b3[k] = spanMean(points, from, to)
            for q in 0..<4 {
                let m = logB(spanMean(points, from + (to - from) * Double(q) / 4, from + (to - from) * Double(q + 1) / 4))
                quarters[k][q * 3] = m.0; quarters[k][q * 3 + 1] = m.1; quarters[k][q * 3 + 2] = m.2
            }
            peak = (max(peak.0, b3[k].0), max(peak.1, b3[k].1), max(peak.2, b3[k].2))
        }
        b3 = b3.map { (230 * $0.0 / peak.0, 230 * $0.1 / peak.1, 230 * $0.2 / peak.2) }
        let dims = 15
        var f = [[Double]](repeating: [Double](repeating: 0, count: dims), count: nb)
        for k in 0..<nb {
            f[k][0] = 3 * log1p(b3[k].0); f[k][1] = 3 * log1p(b3[k].1); f[k][2] = 3 * log1p(b3[k].2)
            for j in 0..<12 { f[k][3 + j] = quarters[k][j] }
        }
        for d in 0..<dims {
            var mean = 0.0; for k in 0..<nb { mean += f[k][d] / Double(nb) }
            var v = 0.0; for k in 0..<nb { v += (f[k][d] - mean) * (f[k][d] - mean) / Double(nb) }
            let s = sqrt(v) + 1e-6
            for k in 0..<nb { f[k][d] = (f[k][d] - mean) / s }
        }
        for k in 0..<nb {
            let norm = sqrt(f[k].reduce(0) { $0 + $1 * $1 }) + 1e-9
            for d in 0..<dims { f[k][d] /= norm }
        }
        var ssm = [[Double]](repeating: [Double](repeating: 0, count: nb), count: nb)
        for a in 0..<nb { for b in a..<nb {
            var dot = 0.0; for d in 0..<dims { dot += f[a][d] * f[b][d] }
            ssm[a][b] = dot; ssm[b][a] = dot
        } }
        let n1 = checker(ssm, 1), n2 = checker(ssm, 2), n4 = checker(ssm, 4), n8 = checker(ssm, 8)
        func change(_ w: Int, _ k: Int, _ c: Int) -> Double {
            if k < w || k > nb - w { return 0 }
            var before = 0.0, after = 0.0
            for j in 0..<w { before += get(b3[k - w + j], c) / Double(w); after += get(b3[k + j], c) / Double(w) }
            return abs(log((after + floorK) / (before + floorK)))
        }
        var prob = [Double](repeating: 0, count: nb)
        for k in 0..<nb {
            var x = [Double](repeating: 0, count: 20)
            x[0] = n1[k]; x[1] = n2[k]; x[2] = n4[k]; x[3] = n8[k]
            var c4 = 0.0
            for c in 0..<3 { x[4 + c] = change(1, k, c); x[7 + c] = change(2, k, c); x[10 + c] = change(4, k, c); c4 = max(c4, x[10 + c]) }
            x[13] = c4
            x[14] = k % 4 == 0 ? 1 : 0; x[15] = k % 8 == 0 ? 1 : 0; x[16] = k % 16 == 0 ? 1 : 0
            x[17] = k < 2 ? 1 : 0; x[18] = k > nb - 3 ? 1 : 0
            x[19] = (log1p(b3[k].0) + log1p(b3[k].1) + log1p(b3[k].2)) / 3
            var z = bias
            for j in 0..<20 { z += w[j] * (x[j] - mu[j]) / sd[j] }
            prob[k] = 1 / (1 + exp(-z))
        }
        let order = (0..<nb).sorted { prob[$0] > prob[$1] }   // stable enough: ties are rare
        var peaks: [Int] = []
        for k in order {
            if prob[k] < threshold { break }
            if peaks.allSatisfy({ abs(k - $0) >= gap }) { peaks.append(k) }
        }
        peaks.sort()
        peaks = majorOnly(b3, peaks, majorChange)
        return (downbeat, peaks.map { barBeat[$0] })
    }

    // MARK: names (sectionnames.cpp)

    struct Bar { var energy = 0.0, kick = 0.0, high = 0.0, steady = 0.0, low = 0.0, mid = 0.0 }

    static func isClub(_ bars: [Bar]) -> Bool {
        guard !bars.isEmpty else { return false }
        let usual = percentile(bars.map { $0.kick }, 80)
        var withBeat = 0, steady = 0
        for b in bars where b.kick >= usual - 9 { withBeat += 1; steady += b.steady >= 0.5 ? 1 : 0 }
        return withBeat >= 8 && Double(steady) >= 0.5 * Double(withBeat)
    }

    static func name(_ bars: [Bar], _ s0: [Int], club: Bool) -> [(Int, String)] {
        let n = bars.count
        guard n > 0 else { return [] }
        var startBars = Array(Set(s0.filter { $0 < n } + [0])).sorted()
        _ = startBars.count
        let usualKick = percentile(bars.map { $0.kick }, 80)
        let beatless = bars.map { $0.kick < usualKick - 9 }
        if beatless.filter({ !$0 }).count < 8 { return [(0, "AMBIENT")] }
        let mainLevel = percentile(bars.map { $0.energy }, 75)
        struct Part { var from: Int, to: Int, beatless = 0.0, energy = 0.0, low = 0.0, mid = 0.0, high = 0.0, kick = 0.0 }
        var parts: [Part] = []
        for i in 0..<startBars.count {
            let from = startBars[i], to = i + 1 < startBars.count ? startBars[i + 1] : n
            var p = Part(from: from, to: to)
            for b in from..<to {
                p.beatless += beatless[b] ? 1 : 0; p.energy += bars[b].energy; p.low += bars[b].low
                p.mid += bars[b].mid; p.high += bars[b].high; p.kick += bars[b].kick
            }
            let l = Double(to - from)
            p.beatless /= l; p.energy /= l; p.low /= l; p.mid /= l; p.high /= l; p.kick /= l
            parts.append(p)
        }
        startBars = parts.map { $0.from }
        var first = -1, last = -1
        for (i, p) in parts.enumerated() where p.energy >= mainLevel - 11 && p.beatless < 0.5 { last = i; if first < 0 { first = i } }
        var out: [(Int, String)] = []
        if !club {
            var mids: [Int] = []
            for (i, p) in parts.enumerated() {
                let length = p.to - p.from
                if first < 0 || i < first { out.append((p.from, "INTRO")) }
                else if i > last { out.append((p.from, "OUTRO")) }
                else if p.beatless >= 0.5 && length >= 4 { out.append((p.from, "BRIDGE")) }
                else { out.append((p.from, "")); mids.append(i) }
            }
            let levels = mids.map { parts[$0].energy }.sorted()
            var gapDb = 0.0, split = 0.0
            if levels.count > 1 { for i in 1..<levels.count where levels[i] - levels[i - 1] > gapDb { gapDb = levels[i] - levels[i - 1]; split = (levels[i] + levels[i - 1]) / 2 } }
            var clear = levels.count >= 2 && gapDb >= 1.5 && (levels.last! - levels.first!) >= 2.5
            if clear {
                var loud = 0.0, all = 0.0
                for i in mids { let l = Double(parts[i].to - parts[i].from); all += l; loud += parts[i].energy >= split ? l : 0 }
                clear = loud <= 0.6 * all
            }
            if clear {
                for i in mids { out[i].1 = parts[i].energy >= split ? "CHORUS" : "VERSE" }
                var choruses = 0
                for i in mids {
                    if out[i].1 == "CHORUS" && (i == 0 || out[i - 1].1 != "CHORUS") { choruses += 1 }
                    else if out[i].1 == "VERSE" && choruses >= 2 && i + 1 < out.count && out[i + 1].1 == "CHORUS" { out[i].1 = "BRIDGE" }
                }
            } else {
                var letters: [Int] = []
                for i in mids {
                    var letter = -1
                    for (l, li) in letters.enumerated() where letter < 0 {
                        let a = parts[li], b = parts[i]
                        if max(abs(a.low - b.low), abs(a.mid - b.mid), abs(a.high - b.high), abs(a.kick - b.kick)) < 2 { letter = l }
                    }
                    if letter < 0 { letter = min(letters.count, 2); if letters.count < 3 { letters.append(i) } }
                    out[i].1 = "PART " + String(UnicodeScalar(UInt8(65 + letter)))
                }
                // djay 6 names every song part Verse / Chorus (Marko, 11.12.2026: "the same section recognition as DJ Pro 6"):
                // the groups of similar parts are named by loudness: the loudest group CHORUS, the others VERSE, and a group
                // heard only once after the second chorus BRIDGE. (Mac v3; to be ported to sectionnames.cpp for Android.)
                var groups: [String: [Int]] = [:]
                for i in mids { groups[out[i].1, default: []].append(i) }
                if groups.count >= 2 {
                    func mean(_ g: [Int]) -> Double {
                        var e = 0.0, l = 0.0
                        for i in g { let n = Double(parts[i].to - parts[i].from); e += parts[i].energy * n; l += n }
                        return l > 0 ? e / l : 0
                    }
                    let loudest = groups.max { mean($0.value) < mean($1.value) }!.key
                    var choruses = 0
                    for i in mids {
                        let g = out[i].1
                        if g == loudest { if i == 0 || out[i - 1].1 != "CHORUS" { choruses += 1 }; out[i].1 = "CHORUS" }
                        else if groups[g]!.count == 1 && choruses >= 2 { out[i].1 = "BRIDGE" }
                        else { out[i].1 = "VERSE" }
                    }
                } else {
                    for i in mids { out[i].1 = "VERSE" }
                }
            }
            return merge(out, club: club)
        }
        var previous = ""
        for (i, p) in parts.enumerated() {
            let length = p.to - p.from
            var label: String
            if first < 0 || i < first { label = "INTRO" }
            else if i > last { label = "OUTRO" }
            else if p.beatless >= 0.5 && length >= 4 {
                let tail = min(8, length)
                let rising = tail >= 2 && bars[p.to - 1].high - bars[p.to - tail].high >= 4.3
                if rising && length <= 8 { label = "BUILD-UP" }
                else if rising { out.append((p.from, "BREAKDOWN")); out.append((p.to - 8, "BUILD-UP")); previous = "BUILD-UP"; continue }
                else { label = "BREAKDOWN" }
            } else { label = previous == "BREAKDOWN" || previous == "BUILD-UP" ? "DROP" : "MAIN" }
            out.append((p.from, label)); previous = label
        }
        return merge(out, club: club)
    }

    /// only INTRO, OUTRO and AMBIENT neighbours become one (V96)
    static var keepAll = true      // V4: every border stays, also between two parts of the same name (djay Pro keeps them)
    static func merge(_ parts: [(Int, String)], club: Bool) -> [(Int, String)] {
        var m: [(Int, String)] = []
        for p in parts {
            let same = !m.isEmpty && m.last!.1 == p.1
            let mergeable = p.1 == "INTRO" || p.1 == "OUTRO" || p.1 == "AMBIENT"
            if !same || !mergeable || keepAll { m.append(p) }
        }
        return m
    }

    // MARK: the whole finder (analyseSections)

    static func find(_ wave: Wave, bpm: Double, offset: Double, bpb: Int = 4, timbre: [[Float]] = [], timbreRate: Double = 0) -> [Section] {
        let fps = Wave.perSecond
        let n = wave.count
        guard n > 0, bpm > 0 else { return [] }
        let points: [Bands] = (0..<n).map { (Double(wave.low[$0]), Double(wave.mid[$0]), Double(wave.high[$0])) }
        let l = 60 / bpm
        var beats: [Double] = []
        var t = offset.truncatingRemainder(dividingBy: l)
        let dur = Double(n) / fps
        while t < dur { beats.append(t * fps); t += l }
        // v20: the timbre of every beat (the mean of the MFCC frames whose middle falls inside it)
        var mf: [[Double]] = []
        if !timbre.isEmpty, timbreRate > 0, beats.count > 1 {
            let last = timbre.count - 1
            for i in 0..<(beats.count - 1) {
                let t0 = beats[i] / fps, t1 = beats[i + 1] / fps
                let a = max(0, min(last, Int((t0 * timbreRate - 0.5).rounded(.up)))), b = max(0, min(last, Int((t1 * timbreRate - 0.5).rounded(.up)) - 1))
                var m = [Double](repeating: 0, count: timbre[0].count)
                if b >= a { for k in a...b { for c in 0..<m.count { m[c] += Double(timbre[k][c]) } }; for c in 0..<m.count { m[c] /= Double(b - a + 1) } }
                else { let k = max(0, min(last, Int(((t0 + t1) / 2 * timbreRate).rounded(.down)))); for c in 0..<m.count { m[c] = Double(timbre[k][c]) } }
                mf.append(m)
            }
        }
        let (down, found) = beatsV4(points, beats, bpb, mf)
        guard !found.isEmpty else { return [] }
        let phase = down % bpb
        func db(_ v: Double) -> Double { 20 * log10(v + 1) }
        func lowMax(_ a: Int, _ b: Int) -> Double { var best = 0.0; var k = max(0, a); while k <= min(n - 1, b) { best = max(best, points[k].0); k += 1 }; return best }
        var bars: [Bar] = [], barBeat: [Int] = []
        var b = phase
        while b + bpb < beats.count {
            let from = max(0, Int(beats[b])), to = min(n, Int(beats[b + bpb]))
            var sum = 0.0, lo = 0.0, mi = 0.0, hi = 0.0, kick = 0.0
            if to > from { for k in from..<to { sum += (points[k].0 + points[k].1 + points[k].2) / 3; lo += points[k].0; mi += points[k].1; hi += points[k].2 } }
            let cnt = Double(max(1, to - from))
            var strongest = -1e9, weakestBeat = 1e9
            for k in 0..<bpb {
                let at = Int(beats[b + k].rounded())
                kick += lowMax(at - 2, at + 2)
                let pk = db(lowMax(at - 2, at + 8))
                strongest = max(strongest, pk); weakestBeat = min(weakestBeat, pk)
            }
            var bar = Bar()
            bar.energy = db(sum / cnt); bar.kick = db(kick / Double(bpb)); bar.high = db(hi / cnt); bar.low = db(lo / cnt); bar.mid = db(mi / cnt)
            bar.steady = (weakestBeat - strongest) > -evenDb ? 1 : 0
            bars.append(bar); barBeat.append(b)
            b += bpb
        }
        var startBars = found.filter { $0 >= phase }.map { ($0 - phase) / bpb }
        let club = isClub(bars)
        // intro and outro (V96)
        var introEnd = 0, outroStart = 0
        if bars.count >= 16 {
            func bandsAt(_ i: Int) -> Double { bars[i].low + bars[i].mid }
            var best = 0.0
            for i in 1..<min(introSearch, bars.count - 1) { let s = bandsAt(i) - bandsAt(i - 1); if s > best { best = s; introEnd = i } }
            best = 0
            let nn = bars.count
            var i = nn > outroSearch ? nn - outroSearch : 1
            while i + outroSkip <= nn { let s = bandsAt(i - 1) - bandsAt(i); if s > best { best = s; outroStart = i }; i += 1 }
        }
        var named = name(bars, startBars, club: club)
        if introEnd > 0 || outroStart > 0 {
            for i in named.indices {
                if introEnd > 0 && named[i].0 + 1 < introEnd { named[i].1 = "INTRO" }
                if outroStart > 0 && named[i].0 + 1 >= outroStart { named[i].1 = "OUTRO" }
            }
            named = merge(named, club: club)
        }
        return named.compactMap { (bar, nm) in
            guard bar < barBeat.count else { return nil }
            return Section(start: bar == 0 ? 0 : beats[barBeat[bar]] / fps, name: nm)
        }
    }
}
