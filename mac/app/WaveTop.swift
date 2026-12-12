// WaveTop.swift: the two moving waveforms across the whole width at the top of the Mac skin, as the reference screen of
// 12.12.2026 has them (Two Decks, horizontal waveforms): deck A above, deck B below, the playhead in the middle of both, the
// played half dimmed; a line at every bar with the bar's number counted from the start of its part, a tick at every beat, a flag
// with the part's name where a part begins, the sound drawn in the colour of its part; under both, the bars of the phrase as
// numbered cells with the one playing lit. Drag = move through the track; drop a file = load it.
import SwiftUI

struct MWaveTop: View {
    @ObservedObject var e = DJEngine.shared
    static let height: CGFloat = 196
    var body: some View {
        VStack(spacing: 0) {
            MWaveLane(d: e.decks[0]).frame(height: 88)
            Rectangle().fill(Color.white.opacity(0.10)).frame(height: 1)
            MWaveLane(d: e.decks[1]).frame(height: 88)
            MBarRuler(a: e.decks[0], b: e.decks[1]).frame(height: 19)
        }
        .frame(height: Self.height)
        .background(Color.black)
    }
}

/// how many seconds one lane shows: eight bars of the track, so the bars keep their width at every tempo (16 s with no tempo)
func laneSeconds(_ d: Deck) -> Double { d.bpm.map { 8 * 4 * 60 / $0 } ?? 16 }

struct MWaveLane: View {
    @ObservedObject var d: Deck
    @State private var lastDX: CGFloat = 0
    var body: some View {
        TimelineView(.animation) { tl in
            Canvas { ctx, size in
                let mid = size.width / 2, top: CGFloat = 16, h = size.height - top, cy = top + h / 2
                let t = d.time, span = laneSeconds(d), pps = Double(size.width) / span
                func x(_ at: Double) -> CGFloat { CGFloat(Double(mid) + (at - t) * pps) }
                guard d.loaded else {
                    ctx.draw(Text("Deck \(d.name): drop a track here").font(.system(size: 11)).foregroundColor(M.faint), at: CGPoint(x: mid, y: cy)); return
                }
                // the sound, in the colour of its part; what has been played is dimmed
                if let w = d.wave, w.count > 0 {
                    let step: CGFloat = 2
                    var px: CGFloat = 0, sec = 0
                    while px < size.width {
                        let at = t + (Double(px) - Double(mid)) / pps
                        if at >= 0, at < d.duration {
                            while sec + 1 < d.sections.count, d.sections[sec + 1].start <= at { sec += 1 }
                            let i0 = Int(at * Wave.perSecond), i1 = min(w.count, Int((at + Double(step) / pps) * Wave.perSecond) + 1)
                            if i0 < w.count {
                                var p: Float = 0, i = i0
                                while i < i1 { p = max(p, w.peak(i)); i += max(1, (i1 - i0) / 6) }
                                let hh = max(1, CGFloat(p) * (h / 2 - 2))
                                let c = d.sections.isEmpty ? bandColor(w, i0) : M.part(d.sections[sec].name)
                                ctx.fill(Path(CGRect(x: px, y: cy - hh, width: step - 0.5, height: hh * 2)), with: .color(c.opacity(px < mid ? 0.38 : 0.95)))
                            }
                        }
                        px += step
                    }
                } else if d.analysing {
                    ctx.draw(Text("Reading the track…").font(.system(size: 11)).foregroundColor(M.dim), at: CGPoint(x: mid, y: cy))
                }
                // bars and beats
                if let bpm = d.bpm, let off = d.beatOffset {
                    let l = 60 / bpm
                    var k = ((t - span / 2 - off) / l).rounded(.down)
                    while true {
                        let bt = off + k * l, bx = x(bt)
                        if bx > size.width { break }
                        if bx >= 0, bt < d.duration + l {
                            let ki = Int(k), bar = ((ki % 4) + 4) % 4 == 0
                            if bar {
                                ctx.fill(Path(CGRect(x: bx, y: top - 2, width: 1, height: h + 2)), with: .color(Color(hex: 0xE8C547).opacity(0.75)))
                                // the bar's number inside its part; before the first beat of the track the bars count down
                                var n = Int((Double(ki) / 4).rounded(.down)) + 1
                                if bt >= 0, let si = d.sectionIndex(bt + l / 4) { n = Int(((bt - d.sections[si].start) / (4 * l)).rounded()) + 1 }
                                else if ki < 0 { n = Int((Double(ki) / 4).rounded(.down)) }
                                if n != 1 || d.sections.isEmpty { ctx.draw(Text("\(n)").font(.system(size: 10)).foregroundColor(.white.opacity(0.8)), at: CGPoint(x: bx + 4, y: 8), anchor: .leading) }
                            } else {
                                ctx.fill(Path(CGRect(x: bx, y: top - 2, width: 1, height: 5)), with: .color(.white.opacity(0.35)))
                            }
                        }
                        k += 1
                    }
                }
                // the flag of every part that begins in sight
                for (i, s) in d.sections.enumerated() {
                    let sx = x(s.start)
                    if sx < -120 || sx > size.width { continue }
                    let c = M.part(s.name)
                    ctx.fill(Path(CGRect(x: sx, y: 0, width: 1.5, height: size.height)), with: .color(c))
                    var tri = Path(); tri.move(to: CGPoint(x: sx - 6, y: 1)); tri.addLine(to: CGPoint(x: sx + 6, y: 1)); tri.addLine(to: CGPoint(x: sx, y: 11)); tri.closeSubpath()
                    ctx.stroke(tri, with: .color(c), lineWidth: 1.5)
                    let label = ctx.resolve(Text(d.sectionLabel(i)).font(.system(size: 10, weight: .medium)).foregroundColor(c))
                    let ls = label.measure(in: CGSize(width: 200, height: 20))
                    let box = CGRect(x: sx + 10, y: 1, width: ls.width + 10, height: 13)
                    ctx.fill(Path(roundedRect: box, cornerRadius: 3), with: .color(c.opacity(0.22)))
                    ctx.draw(label, at: CGPoint(x: box.minX + 5, y: box.midY), anchor: .leading)
                }
                // the start cue
                let cx = x(d.cue)
                if cx >= 0, cx <= size.width {
                    var p = Path(); p.move(to: CGPoint(x: cx - 6, y: 1)); p.addLine(to: CGPoint(x: cx + 6, y: 1)); p.addLine(to: CGPoint(x: cx, y: 11)); p.closeSubpath()
                    ctx.stroke(p, with: .color(.white), lineWidth: 1.5)
                }
                ctx.fill(Path(CGRect(x: mid - 0.75, y: 0, width: 1.5, height: size.height)), with: .color(.white))
            }
            .id(tl.date)
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 1).onChanged { v in
            d.seek(to: d.time - Double(v.translation.width - lastDX) * laneSeconds(d) / 1400); lastDX = v.translation.width
        }.onEnded { _ in lastDX = 0 })
        .modifier(DeckDrop(deck: d.id))
        .help("Drag: move through the track. Drop a file: load it on deck \(d.name).")
    }
}

/// the bars of the phrase under the two waveforms: eight numbered cells that move with the deck that plays, the bar now lit
struct MBarRuler: View {
    @ObservedObject var a: Deck
    @ObservedObject var b: Deck
    var body: some View {
        TimelineView(.animation) { tl in
            Canvas { ctx, size in
                let d = (b.playing && !a.playing) ? b : a
                guard d.loaded, let bpm = d.bpm, let off = d.beatOffset else { return }
                let l = 60 / bpm, bar = 4 * l, t = d.time, span = laneSeconds(d), pps = Double(size.width) / span, mid = Double(size.width) / 2
                var k = ((t - span / 2 - off) / bar).rounded(.down)
                while true {
                    let bt = off + k * bar, x0 = mid + (bt - t) * pps, x1 = x0 + bar * pps
                    if x0 > Double(size.width) { break }
                    if x1 > 0, bt < d.duration {
                        var n = Int(k)
                        if let si = d.sectionIndex(bt + l / 4) { n = Int(((bt - d.sections[si].start) / bar).rounded()) }
                        let now = t >= bt && t < bt + bar
                        let r = CGRect(x: x0 + 0.5, y: 1, width: x1 - x0 - 1, height: Double(size.height) - 2)
                        ctx.fill(Path(r), with: .color(now ? Color.white.opacity(0.30) : Color.white.opacity(0.05)))
                        ctx.draw(Text("\(((n % 8) + 8) % 8 + 1)").font(.system(size: 10, weight: .medium)).foregroundColor(.white.opacity(now ? 1 : 0.6)), at: CGPoint(x: r.midX, y: r.midY))
                    }
                    k += 1
                }
            }
            .id(tl.date)
        }
        .background(Color(hex: 0x0C0D0E))
    }
}
