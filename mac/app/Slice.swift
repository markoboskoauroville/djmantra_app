// Slice.swift (v20, 12.12.2026): SLICE mode of the pads. Marko: "Next priority will be slice mode ... we need to have the same
// slice view in our dj mantra app", and "look at LED of DJ controller, how they are lighting up as the sections are moving,
// I want the same visuals in our app. This kind of glowing LEDs running around ... slice by slice."
// Eight pads are the eight slices of the window the playhead is in (a window = 8 slices on the beat grid). The pad of the
// slice that plays is lit and the light runs 1 to 8 with a fading tail, as the pads of a controller do; a press jumps to
// that slice. The slice length is chosen in beats (1/4 ... 8); REPEAT keeps the eight slices going round.
import SwiftUI

extension Deck {
    static let sliceLengths: [Double] = [0.25, 0.5, 1, 2, 4, 8]
    /// start of the 8-slice window the playhead is in, and one slice's length in seconds
    func sliceWindow(_ t: Double? = nil) -> (start: Double, len: Double)? {
        guard loaded, let bpm = bpm, bpm > 0 else { return nil }
        let off = beatOffset ?? 0, len = 60 / bpm * sliceBeats, now = t ?? time
        // + 1e-6: a seek lands exactly on a slice start and the division can come out a hair under it (v21 measured pad 6 pressed,
        // slice 5 lit; pad 1 pressed, the window before lit)
        let w = ((now - off) / (8 * len) + 1e-6).rounded(.down)
        return (off + w * 8 * len, len)
    }
    /// which of the eight slices plays now (0...7), and how far it is through it (0...1)
    func sliceNow() -> (index: Int, part: Double)? {
        guard let w = sliceWindow() else { return nil }
        let x = (time - w.start) / w.len + 1e-6
        let i = max(0, min(7, Int(x.rounded(.down))))
        return (i, max(0, min(1, x - Double(i))))
    }
    func slicePress(_ i: Int) {
        guard let w = sliceWindow(), i >= 0, i < 8 else { return }
        seek(to: max(0, min(duration, w.start + Double(i) * w.len)))
    }
    func toggleSliceRepeat() {
        if sliceRepeat { sliceRepeat = false; exitLoop(); return }
        guard let w = sliceWindow() else { return }
        sliceRepeat = true
        startLoop(max(0, w.start), w.start + 8 * w.len)
    }
    func setSliceBeats(_ b: Double) {
        sliceBeats = b
        if sliceRepeat, let w = sliceWindow() { startLoop(max(0, w.start), w.start + 8 * w.len) }
    }
}

/// the eight slice pads with the running light
struct MSlicePads: View {
    @ObservedObject var d: Deck
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
            let now = d.sliceNow()
            let colour = d.sectionIndex(d.time).map { M.part(d.sections[$0].name) } ?? M.select
            Grid(horizontalSpacing: 2, verticalSpacing: 2) {
                ForEach(0..<2) { row in
                    GridRow {
                        ForEach(0..<4) { col in
                            let i = row * 4 + col
                            MSlicePad(n: i + 1, light: light(i, now), part: now?.index == i ? now!.part : -1, colour: colour, on: d.loaded,
                                      down: { d.padPress(i) }, up: { d.padRelease() })
                        }
                    }
                }
            }
        }
    }
    /// 1 for the slice that plays, a tail behind it (the light that has just passed), 0 elsewhere; only while the deck plays the tail shows
    func light(_ i: Int, _ now: (index: Int, part: Double)?) -> Double {
        guard let n = now else { return 0 }
        if i == n.index { return 1 }
        guard d.playing else { return 0 }
        let behind = (n.index - i + 8) % 8
        if behind == 1 { return 0.42 * (1 - n.part * 0.6) }
        if behind == 2 { return 0.16 * (1 - n.part) }
        return 0
    }
}

struct MSlicePad: View {
    let n: Int, light: Double, part: Double, colour: Color, on: Bool, down: () -> Void, up: () -> Void
    var body: some View {
        // v25: press and hold (djay: "Holding a pad plays its slice; on release, playback jumps back to the correct position")
        PressPad(down: { if on { down() } }, up: { if on { up() } }) {
            ZStack {
                Rectangle().fill(M.tile)
                Rectangle().fill(colour.opacity(0.55 * light))
                if light > 0 {
                    RadialGradient(colors: [colour.opacity(0.55 * light), .clear], center: .center, startRadius: 2, endRadius: 90)
                }
                HStack(spacing: 7) {
                    Image(systemName: "play.fill").font(.system(size: 13))
                    Text("\(n)").font(.system(size: 17, weight: .semibold))
                }
                .foregroundStyle(light >= 1 ? Color.white : Color.white.opacity(on ? 0.62 : 0.25))
                if part >= 0 {
                    GeometryReader { g in
                        Rectangle().fill(Color.white.opacity(0.85)).frame(width: max(2, g.size.width * part), height: 2).offset(y: g.size.height - 2)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 74)
            .overlay(Rectangle().stroke(colour.opacity(light >= 1 ? 1 : 0.45 * light), lineWidth: 1.5))
            .shadow(color: colour.opacity(0.75 * light), radius: light >= 1 ? 9 : 4)
            .zIndex(light)
        }.padding(1)
    }
}
