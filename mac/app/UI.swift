// UI.swift: DJ Mantra's two skins, switched at the top (Marko, 11.12.2026):
// - MAC: the layout idea of djay Pro 6 (waveforms stacked on top, deck A | mixer | deck B, library below), deck A blue, deck B red
//   ("see what are original DJ colors and actually make my A and B").
// - ANDROID: DJ Mantra's own look from the phone (Style.qml: navy, one yellow accent for both decks, fire for CUE), laid out like
//   the Hercules DJControl Mix Ultra on the desk: pitch fader at the outer edge, the big jog wheel with the 8 pads under it, the
//   mixer with BROWSE in the middle ("layout must remind me on my controller").
// Both: SECTIONS on the waveforms (click a part to jump), the turntable opens a file picker, drop a track on a deck to load it.
import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum SkinKind: String, CaseIterable { case mac = "Mac", android = "Android" }

/// v21: every button of the app reacts on its WHOLE frame, not only on the drawn pixels of its icon or text (with .plain a click
/// on the empty part of PLAY went nowhere). One style for all buttons, so it cannot come back: `.buttonStyle(.hit)`.
struct HitButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}
extension ButtonStyle where Self == HitButtonStyle {
    static var hit: HitButtonStyle { HitButtonStyle() }
}

final class Look: ObservableObject {
    static let shared = Look()
    @Published var kind = SkinKind(rawValue: UserDefaults.standard.string(forKey: "skin") ?? "") ?? .mac {
        didSet { UserDefaults.standard.set(kind.rawValue, forKey: "skin") }
    }
    var t: Theme { kind == .mac ? .mac : .android }
}

struct Theme {
    let bg: Color, panel: Color, tile: Color, line: Color, text: Color, dim: Color, a: Color, b: Color, cue: Color, play: Color
    let aRGB: (Double, Double, Double), bRGB: (Double, Double, Double), radius: CGFloat
    static let mac = Theme(bg: Color(red: 0.03, green: 0.035, blue: 0.045), panel: Color.white.opacity(0.045), tile: Color(white: 0.12),
                           line: Color.white.opacity(0.08), text: .white, dim: Color.white.opacity(0.45),
                           a: Color(red: 0.20, green: 0.62, blue: 1.0), b: Color(red: 1.0, green: 0.30, blue: 0.27),
                           cue: Color(red: 1.0, green: 0.62, blue: 0.15), play: Color(red: 0.25, green: 0.85, blue: 0.45),
                           aRGB: (0.20, 0.62, 1.0), bRGB: (1.0, 0.30, 0.27), radius: 14)
    static let android = Theme(bg: Color(hex: 0x0B1026), panel: Color(hex: 0x151C3D), tile: Color(hex: 0x1F2850), line: Color(hex: 0x6B76A8).opacity(0.45),
                               text: Color(hex: 0xEEF0FF), dim: Color(hex: 0x9AA3C7), a: Color(hex: 0xFFD54A), b: Color(hex: 0xFFD54A),
                               cue: Color(hex: 0xFF6B5E), play: Color(hex: 0x6CCB72),
                               aRGB: (1.0, 0.835, 0.29), bRGB: (1.0, 0.835, 0.29), radius: 10)
    func tint(_ d: Deck) -> Color { d.id == 0 ? a : b }
    func rgb(_ d: Deck) -> (Double, Double, Double) { d.id == 0 ? aRGB : bRGB }
}

extension Color {
    init(hex: Int) { self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255) }
    static func section(_ n: String) -> Color { let c = Sections.rgb(n); return Color(red: c.0, green: c.1, blue: c.2) }
}

func clock(_ t: Double) -> String {
    let s = max(0, t)
    return String(format: "%d:%02d.%d", Int(s) / 60, Int(s) % 60, Int((s * 10).truncatingRemainder(dividingBy: 10)))
}

struct Panel: ViewModifier {
    @ObservedObject var look = Look.shared
    func body(content: Content) -> some View {
        content.background(RoundedRectangle(cornerRadius: look.t.radius).fill(look.t.panel))
            .overlay(RoundedRectangle(cornerRadius: look.t.radius).stroke(look.t.line, lineWidth: 1))
    }
}
extension View { func glass() -> some View { modifier(Panel()) } }

/// a deck takes a dropped track (from the library or from Finder)
struct DeckDrop: ViewModifier {
    let deck: Int
    @State private var over = false
    func body(content: Content) -> some View {
        content
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(over ? 0.8 : 0), lineWidth: 2))
            .dropDestination(for: URL.self) { urls, _ in
                guard let u = urls.first(where: { Library.exts.contains($0.pathExtension.lowercased()) }) else { return false }
                Library.shared.load(u, deck: deck); return true
            } isTargeted: { over = $0 }
    }
}

func pickFile(for deck: Int) {
    let p = NSOpenPanel()
    p.allowedContentTypes = [.audio]; p.allowsMultipleSelection = false; p.canChooseDirectories = false
    p.message = "Load a track onto deck \(deck == 0 ? "A" : "B")"; p.prompt = "Load"
    p.directoryURL = Library.shared.browsePath
    if p.runModal() == .OK, let u = p.url { Library.shared.load(u, deck: deck) }
}

// MARK: the main screen

struct MainView: View {
    @ObservedObject var e = DJEngine.shared
    @ObservedObject var look = Look.shared
    var body: some View {
        let t = look.t
        if look.kind == .mac { MacSkinView() } else {
        VStack(spacing: 10) {
            TopBar()
            VStack(spacing: 2) {
                ScrollWave(d: e.decks[0])
                ScrollWave(d: e.decks[1])
            }
            .frame(height: look.kind == .mac ? 180 : 140).glass()
            if look.kind == .mac {
                HStack(alignment: .top, spacing: 10) {
                    MacDeck(d: e.decks[0]).modifier(DeckDrop(deck: 0))
                    MixerView()
                    MacDeck(d: e.decks[1]).modifier(DeckDrop(deck: 1))
                }
            } else {
                HStack(alignment: .top, spacing: 10) {
                    PitchFader(d: e.decks[0]).padding(.vertical, 8).frame(width: 44).glass()
                    ControllerDeck(d: e.decks[0]).modifier(DeckDrop(deck: 0))
                    MixerView(browse: true)
                    ControllerDeck(d: e.decks[1]).modifier(DeckDrop(deck: 1))
                    PitchFader(d: e.decks[1]).padding(.vertical, 8).frame(width: 44).glass()
                }
            }
            LibraryView()
        }
        .padding(12)
        .background(t.bg)
        .foregroundStyle(t.text)
        .preferredColorScheme(.dark)
        }
    }
}

struct TopBar: View {
    @ObservedObject var e = DJEngine.shared
    @ObservedObject var midi = Midi.shared
    @ObservedObject var look = Look.shared
    var body: some View {
        let t = look.t
        HStack(spacing: 14) {
            HStack(spacing: 0) {
                Text("DJ ").font(.system(size: 17, weight: .black, design: .rounded)).foregroundStyle(t.a)
                Text("MANTRA").font(.system(size: 17, weight: .black, design: .rounded)).foregroundStyle(look.kind == .mac ? t.b : t.text)
            }
            Text("Mac v\(VERSION)").font(.caption2).foregroundStyle(t.dim)
            if !e.status.isEmpty { Text(e.status).font(.caption).foregroundStyle(.orange).lineLimit(1) }
            Spacer()
            AutoMixButton()
            Picker("", selection: $look.kind) { ForEach(SkinKind.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented).frame(width: 150).help("Skin: Mac (djay 6 layout) or Android (DJ Mantra's look, laid out like the Mix Ultra)")
            HStack(spacing: 6) {
                Circle().fill(midi.herculesConnected ? Color.green : Color.gray.opacity(0.5)).frame(width: 8, height: 8)
                Text(midi.herculesConnected ? "Hercules connected" : "No controller").font(.caption).foregroundStyle(t.dim)
            }
            .help(midi.connected.isEmpty ? "Pair the DJControl Mix Ultra in Audio MIDI Setup → Window → Show MIDI Studio → Bluetooth" : midi.connected.joined(separator: ", "))
            TimelineView(.periodic(from: .now, by: 1)) { c in
                Text(c.date, style: .time).font(.system(.callout, design: .monospaced)).foregroundStyle(t.dim)
            }
        }
        .padding(.horizontal, 6)
    }
}

// MARK: waveforms

/// the colour of a waveform point: bass red, mids green, highs blue (the usual three-band waveform), brightness by loudness
func bandColor(_ w: Wave, _ i: Int) -> Color {
    let l = Double(w.low[i]), m = Double(w.mid[i]), h = Double(w.high[i])
    let top = max(1, max(l, m, h))
    return Color(red: 0.25 + 0.75 * l / top, green: 0.25 + 0.7 * m / top, blue: 0.3 + 0.7 * h / top)
}

/// the moving waveform: the play line in the middle, 4 seconds to each side, beat lines, the SECTIONS strip under it
struct ScrollWave: View {
    @ObservedObject var d: Deck
    @ObservedObject var look = Look.shared
    @State private var lastDX: CGFloat = 0
    var body: some View {
        let th = look.t
        TimelineView(.animation) { tl in
            Canvas { ctx, size in
                let strip: CGFloat = 14
                let mid = size.width / 2, h = size.height - strip, cy = h / 2
                let secs = 4.0, t = d.time
                let pps = Double(size.width) / (secs * 2)
                if let w = d.wave, w.count > 0 {
                    var x: CGFloat = 0
                    while x < size.width {
                        let at = t + (Double(x) - Double(mid)) / pps
                        let i = Int(at * Wave.perSecond)
                        if i >= 0, i < w.count {
                            let hh = max(1, CGFloat(w.peak(i)) * (h / 2 - 3))
                            ctx.fill(Path(CGRect(x: x, y: cy - hh, width: 1.5, height: hh * 2)), with: .color(bandColor(w, i).opacity(x < mid ? 0.5 : 1)))
                        }
                        x += 2
                    }
                } else {
                    ctx.draw(Text(d.loaded ? (d.analysing ? "Reading the track…" : "") : "Deck \(d.name)").font(.caption).foregroundColor(th.dim), at: CGPoint(x: mid, y: cy))
                }
                if let bpm = d.bpm, let off = d.beatOffset {
                    let l = 60 / bpm
                    var k = ((t - secs - off) / l).rounded(.down)
                    while true {
                        let x = CGFloat(Double(mid) + (off + k * l - t) * pps)
                        if x > size.width { break }
                        if x >= 0 {
                            let bar = Int(k) % 4 == 0
                            ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: bar ? h : 7)), with: .color(.white.opacity(bar ? 0.25 : 0.35)))
                        }
                        k += 1
                    }
                }
                // SECTIONS
                for (i, s) in d.sections.enumerated() {
                    let end = i + 1 < d.sections.count ? d.sections[i + 1].start : d.duration
                    let x0 = CGFloat(Double(mid) + (s.start - t) * pps), x1 = CGFloat(Double(mid) + (end - t) * pps)
                    if x1 < 0 || x0 > size.width { continue }
                    let r = CGRect(x: max(0, x0), y: h + 2, width: max(1, min(size.width, x1) - max(0, x0) - 1), height: strip - 3)
                    ctx.fill(Path(roundedRect: r, cornerRadius: 2), with: .color(Color.section(s.name).opacity(0.85)))
                    ctx.fill(Path(CGRect(x: x0, y: 0, width: 1.5, height: h)), with: .color(Color.section(s.name).opacity(0.7)))
                    if r.width > 40 { ctx.draw(Text(s.name).font(.system(size: 8, weight: .heavy)).foregroundColor(.black), at: CGPoint(x: r.minX + 4, y: r.midY), anchor: .leading) }
                }
                if d.loaded {
                    let cx = CGFloat(Double(mid) + (d.cue - t) * pps)
                    if cx >= 0, cx <= size.width {
                        var p = Path(); p.move(to: CGPoint(x: cx, y: 0)); p.addLine(to: CGPoint(x: cx + 7, y: 0)); p.addLine(to: CGPoint(x: cx, y: 8)); p.closeSubpath()
                        ctx.fill(p, with: .color(th.cue))
                    }
                }
                ctx.fill(Path(CGRect(x: mid - 1, y: 0, width: 2, height: h)), with: .color(th.tint(d)))
                ctx.draw(Text(d.name).font(.system(size: 11, weight: .heavy, design: .rounded)).foregroundColor(th.tint(d)), at: CGPoint(x: 12, y: 10))
            }
            .id(tl.date)
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 1).onChanged { v in
            d.seek(to: d.time - Double(v.translation.width - lastDX) / 120); lastDX = v.translation.width
        }.onEnded { _ in lastDX = 0 })
        .modifier(DeckDrop(deck: d.id))
    }
}

/// the whole track in one line with its SECTIONS; click a part's band to jump to it, anywhere else to jump there
struct Overview: View {
    @ObservedObject var d: Deck
    @ObservedObject var look = Look.shared
    @State private var width: CGFloat = 1
    var body: some View {
        let th = look.t
        TimelineView(.periodic(from: .now, by: 0.1)) { tl in
            Canvas { ctx, size in
                let strip: CGFloat = 8, h = size.height - strip
                guard let w = d.wave, w.count > 0, d.duration > 0 else {
                    ctx.fill(Path(CGRect(x: 0, y: h / 2, width: size.width, height: 1)), with: .color(th.line)); return
                }
                let n = Int(size.width / 2)
                let per = max(1, w.count / max(1, n))
                let playX = CGFloat(d.time / d.duration) * size.width
                for k in 0..<n {
                    let s = k * per, e = min(w.count, s + per)
                    guard s < e else { break }
                    var best = s, p: Float = 0
                    for i in stride(from: s, to: e, by: max(1, (e - s) / 16)) { let v = w.peak(i); if v > p { p = v; best = i } }
                    let x = CGFloat(k) * 2
                    let hh = max(1, CGFloat(p) * (h / 2 - 1))
                    ctx.fill(Path(CGRect(x: x, y: h / 2 - hh, width: 1.5, height: hh * 2)), with: .color(bandColor(w, best).opacity(x < playX ? 0.35 : 0.9)))
                }
                for (i, s) in d.sections.enumerated() {
                    let end = i + 1 < d.sections.count ? d.sections[i + 1].start : d.duration
                    let x0 = CGFloat(s.start / d.duration) * size.width, x1 = CGFloat(end / d.duration) * size.width
                    ctx.fill(Path(CGRect(x: x0, y: h + 1, width: max(1, x1 - x0 - 1), height: strip - 1)), with: .color(Color.section(s.name)))
                }
                ctx.fill(Path(CGRect(x: CGFloat(d.cue / d.duration) * size.width, y: 0, width: 1, height: h)), with: .color(th.cue))
                ctx.fill(Path(CGRect(x: playX - 1, y: 0, width: 2, height: size.height)), with: .color(.white))
            }
            .id(tl.date)
        }
        .frame(height: 44)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onEnded { v in
            guard d.duration > 0 else { return }
            let at = Double(v.location.x / max(1, width)) * d.duration
            if v.location.y > 34, let i = d.sectionIndex(at) { d.seek(to: d.sections[i].start) } else { d.seek(to: at) }
        })
        .background(GeometryReader { g in Color.clear.onAppear { width = g.size.width }.onChange(of: g.size.width) { _, n in width = n } })
        .help("Click a coloured part to jump to its start")
    }
}

// MARK: deck parts

struct DeckHeader: View {
    @ObservedObject var d: Deck
    @ObservedObject var look = Look.shared
    var body: some View {
        let t = look.t
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(d.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                Text(d.artist.isEmpty ? " " : d.artist).font(.caption).foregroundStyle(t.dim).lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(d.bpm.map { String(format: "%.1f", $0 * d.speed) } ?? (d.analysing ? "…" : "--"))
                    .font(.system(size: 20, weight: .bold, design: .rounded)).foregroundStyle(t.tint(d))
                Text(String(format: "%+.1f%%", d.pitch)).font(.caption2.monospacedDigit()).foregroundStyle(t.dim)
            }
        }
    }
}

struct TimeRow: View {
    @ObservedObject var d: Deck
    @ObservedObject var look = Look.shared
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            HStack {
                Text(clock(d.time)).font(.system(.title3, design: .monospaced))
                Spacer()
                SectionChip(d: d)
                Spacer()
                Text("-" + clock(d.duration - d.time)).font(.system(.callout, design: .monospaced)).foregroundStyle(look.t.dim)
            }
        }
    }
}

/// the part playing and the bars to the next; arrows jump to the previous and the next part
struct SectionChip: View {
    @ObservedObject var d: Deck
    var body: some View {
        let t = d.time
        if let i = d.sectionIndex(t) {
            HStack(spacing: 4) {
                Button { d.previousSection() } label: { Image(systemName: "chevron.left") }.buttonStyle(.hit)
                Text(d.sections[i].name).font(.system(size: 10, weight: .heavy)).foregroundStyle(.black)
                    .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(Color.section(d.sections[i].name)))
                if let b = d.barsToNext(t) { Text("\(b) bars → \(d.sections[i + 1].name)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary) }
                Button { d.nextSection() } label: { Image(systemName: "chevron.right") }.buttonStyle(.hit)
            }
        } else if d.analysing {
            Text("SECTIONS…").font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct Transport: View {
    @ObservedObject var d: Deck
    @ObservedObject var look = Look.shared
    var body: some View {
        let t = look.t
        HStack(spacing: 8) {
            Pill("CUE", on: d.loaded && !d.playing, tint: t.cue) { d.cuePress() }
            Pill(d.playing ? "❚❚" : "▶", on: d.playing, tint: t.play) { d.togglePlay() }
            Pill("SYNC", on: d.synced, tint: t.tint(d)) { if d.synced { d.synced = false } else { DJEngine.shared.sync(d) } }
            Pill("KEY", on: d.keyLock, tint: t.tint(d)) { d.keyLock.toggle() }
        }
        .onChange(of: d.playing) { _, _ in Midi.shared.leds() }
    }
}

struct Pill: View {
    let title: String, on: Bool, tint: Color, action: () -> Void
    init(_ t: String, on: Bool, tint: Color, action: @escaping () -> Void) { title = t; self.on = on; self.tint = tint; self.action = action }
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 12, weight: .heavy, design: .rounded))
                .frame(minWidth: 44, minHeight: 30)
                .foregroundStyle(on ? Color.black : tint)
                .background(Capsule().fill(on ? tint : tint.opacity(0.12)))
                .overlay(Capsule().stroke(tint.opacity(0.6), lineWidth: 1))
        }.buttonStyle(.hit)
    }
}

/// the turntable: it turns at 33⅓ with the music; a click opens the file picker, a drag moves through the track
struct Platter: View {
    @ObservedObject var d: Deck
    @ObservedObject var look = Look.shared
    var big = false
    @State private var last: CGFloat = 0
    @State private var dragged = false
    var body: some View {
        let t = look.t
        GeometryReader { g in
            let r = min(g.size.width, g.size.height) / 2
            TimelineView(.animation) { _ in
                let angle = d.time / 60 * 33.333 * 360
                ZStack {
                    Circle().fill(RadialGradient(colors: [Color(white: 0.17), Color(white: 0.05)], center: .center, startRadius: 4, endRadius: r))
                    Circle().stroke(t.tint(d).opacity(d.playing ? 0.9 : 0.35), lineWidth: big ? 4 : 2)
                    ForEach(0..<6) { i in Circle().stroke(Color.white.opacity(0.035), lineWidth: 1).padding(CGFloat(10 + i * Int(r / 9))) }
                    Circle().fill(t.tint(d).opacity(0.9)).frame(width: r * 0.62, height: r * 0.62)
                    VStack(spacing: 0) {
                        Text(d.name).font(.system(size: r * 0.24, weight: .black, design: .rounded)).foregroundStyle(.black)
                        if !d.loaded { Image(systemName: "folder").font(.system(size: r * 0.12, weight: .bold)).foregroundStyle(.black.opacity(0.7)) }
                    }
                    Rectangle().fill(Color.white.opacity(0.85)).frame(width: 2, height: r * 0.34).offset(y: -r * 0.78).rotationEffect(.degrees(angle))
                }
                .frame(width: r * 2, height: r * 2)
                .position(x: g.size.width / 2, y: g.size.height / 2)
            }
        }
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { v in
            if abs(v.translation.height) + abs(v.translation.width) > 4 { dragged = true }
            if dragged { d.seek(to: d.time + Double(v.translation.height - last) / -150); last = v.translation.height }
        }.onEnded { _ in
            if !dragged { pickFile(for: d.id) }
            last = 0; dragged = false
        })
        .help("Click: load a file from the disk. Drag: move through the track.")
    }
}

struct PitchFader: View {
    @ObservedObject var d: Deck
    @ObservedObject var look = Look.shared
    var body: some View {
        VStack(spacing: 4) {
            Button(String(format: "±%g", d.range)) { d.range = d.range == 8 ? 16 : (d.range == 16 ? 50 : 8) }
                .buttonStyle(.hit).font(.caption2.bold()).foregroundStyle(look.t.dim)
            VFader(value: Binding(get: { 0.5 + d.pitch / (2 * d.range) }, set: { d.pitch = ($0 - 0.5) * 2 * d.range; d.synced = false }),
                   tint: look.t.tint(d), center: true, inverted: true)
                .frame(width: 26)
                .onTapGesture(count: 2) { d.pitch = 0 }
        }
    }
}

/// the 8 pads under the jog wheel: the song's parts (SECTIONS), pressed = jump there; empty pads stay dark
struct SectionPads: View {
    @ObservedObject var d: Deck
    @ObservedObject var look = Look.shared
    var body: some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 6), count: 4)
        LazyVGrid(columns: cols, spacing: 6) {
            ForEach(0..<8, id: \.self) { i in
                let s = i < d.sections.count ? d.sections[i] : nil
                let now = s != nil && d.sectionIndex(d.time) == i
                Button { if let s = s { d.seek(to: s.start) } } label: {
                    Text(s?.name ?? "")
                        .font(.system(size: 9, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .foregroundStyle(.black)
                        .background(RoundedRectangle(cornerRadius: 6).fill(s.map { Color.section($0.name).opacity(now ? 1 : 0.6) } ?? look.t.tile))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(now ? 0.9 : 0), lineWidth: 2))
                }.buttonStyle(.hit)
            }
        }
    }
}

// MARK: the two deck layouts

struct MacDeck: View {
    @ObservedObject var d: Deck
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            DeckHeader(d: d)
            HStack(spacing: 12) {
                Platter(d: d).frame(width: 132, height: 132)
                VStack(alignment: .leading, spacing: 6) {
                    TimeRow(d: d)
                    Overview(d: d)
                    Transport(d: d)
                }
                PitchFader(d: d).frame(height: 132)
            }
        }
        .padding(12)
        .glass()
    }
}

/// the Mix Ultra's deck: the big jog wheel, the transport under it, the 8 pads at the bottom
struct ControllerDeck: View {
    @ObservedObject var d: Deck
    var body: some View {
        VStack(spacing: 8) {
            DeckHeader(d: d)
            TimeRow(d: d)
            Overview(d: d)
            Platter(d: d, big: true).frame(height: 190)
            Transport(d: d)
            SectionPads(d: d)
        }
        .padding(12)
        .glass()
    }
}

// MARK: mixer

struct MixerView: View {
    @ObservedObject var e = DJEngine.shared
    @ObservedObject var lib = Library.shared
    @ObservedObject var look = Look.shared
    var browse = false
    var body: some View {
        VStack(spacing: 10) {
            if browse {
                // the controller's BROWSE knob: turn = move in the list, press = load onto the free deck
                VStack(spacing: 2) {
                    Knob(value: Binding(get: { 0.5 }, set: { v in lib.move(v > 0.5 ? 1 : -1) }), label: "BROWSE", tint: look.t.a, center: true)
                    Button("LOAD") { lib.loadSelected() }.buttonStyle(.hit).font(.system(size: 9, weight: .heavy)).foregroundStyle(look.t.dim)
                }
            }
            HStack(alignment: .top, spacing: 14) {
                Channel(d: e.decks[0])
                VStack(spacing: 8) { Knob(value: $e.master, label: "MASTER", tint: look.t.text, center: false); Spacer() }
                Channel(d: e.decks[1])
            }
            HFader(value: $e.crossfader).frame(width: 190, height: 26).onTapGesture(count: 2) { e.crossfader = 0.5 }
        }
        .padding(12)
        .frame(width: 270)
        .glass()
    }
}

struct Channel: View {
    @ObservedObject var d: Deck
    @ObservedObject var look = Look.shared
    var body: some View {
        VStack(spacing: 6) {
            Knob(value: $d.high, label: "HIGH", tint: look.t.tint(d))
            Knob(value: $d.mid, label: "MID", tint: look.t.tint(d))
            Knob(value: $d.low, label: "LOW", tint: look.t.tint(d))
            Knob(value: $d.filter, label: "FILTER", tint: .cyan)
            VFader(value: $d.volume, tint: look.t.tint(d), center: false, inverted: false).frame(width: 22, height: 86)
        }
    }
}

/// a round knob: drag up or down; a double click brings it home (the middle, or 85 % for the master)
struct Knob: View {
    @Binding var value: Double
    let label: String, tint: Color
    var center = true
    var size: CGFloat = 34
    /// the value as text ("-12 dB", "KILL", "LP 800 Hz"); shown in place of the label while the knob is away from home (as the
    /// Android knob's caption shows "LOW −12 dB" while there is a cut)
    var text: ((Double) -> String)? = nil
    /// where a double click brings it (nil: the middle, or 85 % when not centred); the stem knobs rest at the top (1)
    var rest: Double? = nil
    /// SHIFT + drag turns this other control instead (Android V63: SHIFT turns the other mode's knobs)
    var alt: Binding<Double>? = nil
    var altLabel = ""
    var altText: ((Double) -> String)? = nil
    var altRest: Double = 0.5
    @State private var start: Double?
    @State private var usingAlt = false
    var home: Double { rest ?? (center ? 0.5 : 0.85) }
    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                if HW.isMac {
                    // v27: the HARDWARE knob (dotted copper ring, dark cap, lit copper line)
                    HWKnobFace(value: value, size: size, altDot: alt.flatMap { abs($0.wrappedValue - altRest) > 0.004 ? $0.wrappedValue : nil })
                } else {
                Circle().fill(Color(white: 0.12)).overlay(Circle().stroke(Color.white.opacity(0.1)))
                arc.stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                Rectangle().fill(Color.white).frame(width: 2, height: size * 0.27).offset(y: -size * 0.27).rotationEffect(.degrees(-135 + 270 * value))
                if let a = alt, abs(a.wrappedValue - altRest) > 0.004 {
                    // the other set is away from home: a small dot on the ring where it stands
                    Circle().fill(Color.orange).frame(width: 4, height: 4).offset(y: -size / 2 + 2).rotationEffect(.degrees(-135 + 270 * a.wrappedValue))
                }
                }
            }
            .frame(width: size, height: size)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                if start == nil {
                    usingAlt = alt != nil && NSEvent.modifierFlags.contains(.shift)
                    start = usingAlt ? (alt?.wrappedValue ?? 0) : value
                }
                let nv = max(0, min(1, (start ?? 0) - Double(v.translation.height) / 160))
                if usingAlt { alt?.wrappedValue = nv } else { value = nv }
            }.onEnded { _ in start = nil; usingAlt = false })
            .simultaneousGesture(TapGesture(count: 2).onEnded {
                if NSEvent.modifierFlags.contains(.shift), let a = alt { a.wrappedValue = altRest } else { value = home }
            })
            Text(caption).font(.system(size: 8, weight: HW.isMac ? .medium : .bold).monospacedDigit()).lineLimit(1).fixedSize()
                .foregroundStyle(usingAlt ? AnyShapeStyle(HW.isMac ? HW.amber : Color.orange)
                                 : (abs(value - home) > 0.004 && text != nil ? AnyShapeStyle(HW.isMac ? HW.hot : tint) : AnyShapeStyle(HW.isMac ? HW.ink : Color.secondary)))
        }
        .help(alt == nil ? "\(label): drag up or down; double click: back home" : "\(label): drag up or down; SHIFT + drag: \(altLabel); double click: back home")
    }
    var caption: String {
        if usingAlt, let a = alt { return altLabel + " " + (altText?(a.wrappedValue) ?? "") }
        guard let f = text, abs(value - home) > 0.004 || start != nil else { return label }
        return f(value)
    }
    var arc: Path {
        var p = Path()
        let a0 = center ? min(0.5, value) : 0, a1 = center ? max(0.5, value) : value
        if a1 - a0 > 0.002 {
            p.addArc(center: CGPoint(x: size / 2, y: size / 2), radius: size / 2 - 1, startAngle: .degrees(135 + 270 * a0), endAngle: .degrees(135 + 270 * a1), clockwise: false)
        }
        return p
    }
}

/// the knob texts of the mixer
enum KnobText {
    static func eq(_ v: Double) -> String {
        let db = Deck.db(v)
        if db <= -90 { return "KILL" }
        return String(format: "%+.0f dB", Double(db))
    }
    static func gain(_ v: Double) -> String { String(format: "%+.1f dB", (v - 0.5) * 24) }
    static func filter(_ v: Double) -> String {
        if let f = Deck.filterCut(v) { return (f.lowPass ? "LP " : "HP ") + hz(f.hz) }
        return "FILTER"
    }
    static func hz(_ f: Double) -> String { f >= 1000 ? String(format: "%.1fk", f / 1000) : String(format: "%.0f", f) }
}

struct VFader: View {
    @Binding var value: Double
    let tint: Color
    var center = false
    var inverted = false
    var body: some View {
        GeometryReader { g in
            let h = g.size.height
            let pos = inverted ? value : 1 - value
            ZStack(alignment: .top) {
                if HW.isMac { HWVFaderFace(pos: pos, cap: 16) } else {
                Capsule().fill(Color(white: 0.16)).frame(width: 5).frame(maxWidth: .infinity)
                if center { Rectangle().fill(Color.white.opacity(0.2)).frame(height: 1).offset(y: h / 2) }
                RoundedRectangle(cornerRadius: 3).fill(LinearGradient(colors: [Color(white: 0.85), Color(white: 0.55)], startPoint: .top, endPoint: .bottom))
                    .overlay(Rectangle().fill(tint).frame(height: 2))
                    .frame(height: 16).offset(y: CGFloat(pos) * (h - 16))
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let p = Double(max(0, min(1, (v.location.y - 8) / (h - 16))))
                value = inverted ? p : 1 - p
            })
        }
    }
}

struct HFader: View {
    @Binding var value: Double
    @ObservedObject var look = Look.shared
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .leading) {
                if look.kind == .mac {
                    // v27: the HARDWARE crossfader: whole tick rows above and below, the slot, the cap with its copper line
                    VStack(spacing: 0) {
                        HWTicks(vertical: false, count: 9).frame(height: g.size.height * 0.22)
                        Spacer(minLength: 0)
                        HWTicks(vertical: false, count: 9).frame(height: g.size.height * 0.22)
                    }
                    .padding(.horizontal, 9)
                    HWSlot().frame(height: 6).padding(.horizontal, 3)
                    HWCap(vertical: false).frame(width: 18, height: g.size.height * 0.5).offset(x: CGFloat(value) * (w - 18))
                } else {
                HStack(spacing: 0) { Rectangle().fill(look.t.a.opacity(0.5)); Rectangle().fill(look.t.b.opacity(0.5)) }
                    .frame(height: 4).clipShape(Capsule())
                RoundedRectangle(cornerRadius: 3).fill(Color(white: 0.85)).frame(width: 18, height: 26).offset(x: CGFloat(value) * (w - 18))
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in value = Double(max(0, min(1, (v.location.x - 9) / (w - 18)))) })
        }
    }
}

/// a level meter beside a fader: green, yellow over -6 dBFS, red over -1; peak = the line that falls back slowly
struct LevelMeter: View {
    let level: () -> (rms: Double, peak: Double)
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0 / 30)) { _ in
            let v = level()
            let r = Self.pos(v.rms), p = Self.pos(v.peak)
            if HW.isMac {
                // v27: the HARDWARE meter: segments, green, yellow over 62 %, red over 84 %, unlit segments dark
                Canvas { ctx, s in
                    let seg: CGFloat = 4, gap: CGFloat = 2, n = Int(s.height / (seg + gap))
                    for k in 0..<n {
                        let f = Double(k) / Double(max(1, n - 1))
                        let y = s.height - CGFloat(k + 1) * (seg + gap) + gap
                        let c = f > 0.84 ? HW.red : (f > 0.62 ? HW.yellow : HW.on)
                        let litK = f <= r && r > 0.001
                        let peakK = abs(f - p) < 0.5 / Double(n) && p > 0.02
                        ctx.fill(Path(CGRect(x: 0, y: y, width: s.width, height: seg)), with: .color(litK || peakK ? c : Color(hex: 0x2F2D2B)))
                    }
                }
            } else {
            GeometryReader { g in
                let h = g.size.height
                ZStack(alignment: .bottom) {
                    Rectangle().fill(Color.white.opacity(0.06))
                    Rectangle().fill(LinearGradient(colors: [Color(hex: 0x3BD16F), Color(hex: 0x3BD16F), Color(hex: 0xE8C547), Color(hex: 0xF0457A)],
                                                    startPoint: .bottom, endPoint: .top))
                        .mask(alignment: .bottom) { Rectangle().frame(height: h * CGFloat(r)) }
                    Rectangle().fill(Color.white.opacity(0.9)).frame(height: 1).offset(y: -h * CGFloat(p))
                }
            }
            }
        }
        .frame(width: HW.isMac ? 6 : 4)
        .allowsHitTesting(false)
    }
    /// dBFS -48 ... 0 to 0 ... 1
    static func pos(_ db: Double) -> Double { max(0, min(1, (db + 48) / 48)) }
}

// MARK: library

/// a track's waveform preview with its SECTIONS (djay 6's preview column), from the analysis
struct PreviewCell: View {
    let url: URL
    var body: some View {
        if let k = Library.shared.analysis(url), !k.preview.isEmpty {
            Canvas { ctx, size in
                let n = k.preview.count, h = size.height - 4
                let w = size.width / CGFloat(n)
                for (i, v) in k.preview.enumerated() {
                    let hh = max(1, CGFloat(v) / 255 * h / 2)
                    ctx.fill(Path(CGRect(x: CGFloat(i) * w, y: h / 2 - hh, width: max(1, w - 0.3), height: hh * 2)), with: .color(.white.opacity(0.55)))
                }
                let dur = Library.shared.track(url).duration
                if dur > 0 {
                    for (i, s) in k.sections.enumerated() {
                        let end = i + 1 < k.sections.count ? k.sections[i + 1].start : dur
                        ctx.fill(Path(CGRect(x: CGFloat(s.start / dur) * size.width, y: h, width: max(1, CGFloat((end - s.start) / dur) * size.width - 1), height: 4)), with: .color(Color.section(s.name)))
                    }
                }
            }
        } else {
            Text("not analysed").font(.caption2).foregroundStyle(.tertiary)
        }
    }
}

struct Sidebar: View {
    @ObservedObject var lib = Library.shared
    @ObservedObject var look = Look.shared
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                row("music.note.list", "Collection", .collection, sub: lib.folder?.lastPathComponent)
                row("folder", "Folders", .folder, sub: lib.browsePath.lastPathComponent)
                row("clock.arrow.circlepath", "History", .history, sub: "\(lib.history.count)")
                row("wand.and.stars", "Match", .match, sub: "tempo of the playing deck")
                if !lib.pins.isEmpty {
                    Text("PINNED").font(.system(size: 9, weight: .heavy)).foregroundStyle(look.t.dim).padding(.top, 8).padding(.leading, 6)
                    ForEach(lib.pins, id: \.self) { p in
                        row("pin.fill", URL(fileURLWithPath: p).lastPathComponent, .pinned(p), sub: nil)
                            .contextMenu { Button("Unpin") { lib.pin(p) } }
                    }
                }
                Text("PLACES").font(.system(size: 9, weight: .heavy)).foregroundStyle(look.t.dim).padding(.top, 8).padding(.leading, 6)
                ForEach(lib.places, id: \.1) { (n, u) in
                    Button { lib.source = .folder; lib.browse(u) } label: {
                        Label(n, systemImage: u.path.hasPrefix("/Volumes") ? "externaldrive" : "folder").font(.caption).frame(maxWidth: .infinity, alignment: .leading)
                    }.buttonStyle(.hit).padding(.horizontal, 6).padding(.vertical, 3)
                }
            }
            .padding(6)
        }
        .frame(width: 170)
    }

    func row(_ icon: String, _ title: String, _ s: Source, sub: String?) -> some View {
        Button { lib.source = s } label: {
            HStack {
                Image(systemName: icon).frame(width: 16)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.callout.weight(.semibold)).lineLimit(1)
                    if let sub = sub { Text(sub).font(.caption2).foregroundStyle(look.t.dim).lineLimit(1) }
                }
                Spacer()
            }
            .padding(.horizontal, 6).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6).fill(lib.source == s ? look.t.a.opacity(0.18) : .clear))
        }.buttonStyle(.hit)
    }
}

struct LibraryView: View {
    @ObservedObject var lib = Library.shared
    @ObservedObject var look = Look.shared
    var body: some View {
        let list = lib.shown
        HStack(spacing: 0) {
            Sidebar()
            Divider()
            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(look.t.dim)
                    TextField("Search title, artist or file", text: $lib.search).textFieldStyle(.plain).frame(minWidth: 140)
                    HStack(spacing: 3) {
                        Text("BPM").font(.caption2).foregroundStyle(look.t.dim)
                        TextField("min", text: $lib.bpmMin).frame(width: 38)
                        Text("–").foregroundStyle(look.t.dim)
                        TextField("max", text: $lib.bpmMax).frame(width: 38)
                    }.textFieldStyle(.roundedBorder).font(.caption)
                    Spacer()
                    Picker("", selection: $lib.loadMode) { ForEach(LoadMode.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                        .frame(width: 190).help("How a click in the list loads a track")
                    if lib.loadMode == .alternate {
                        Text("next: \(lib.nextDeck == 0 ? "A" : "B")").font(.caption.bold()).foregroundStyle(lib.nextDeck == 0 ? look.t.a : look.t.b)
                    }
                    Button(lib.analysing.isEmpty ? "Analyse all" : "Stop \(lib.analysing)") { lib.analyseAll() }
                        .help("Tempo and SECTIONS for every track in this list, in the background")
                    Text(lib.scanning ? "Reading…" : "\(list.count) tracks").font(.caption).foregroundStyle(look.t.dim)
                }
                .padding(.horizontal, 8).padding(.top, 8)
                if lib.source == .folder {
                    FolderBar()
                }
                Table(of: Track.self, selection: $lib.selected, sortOrder: $lib.sort) {
                    TableColumn("") { t in
                        HStack(spacing: 4) {
                            Button("A") { lib.load(t.url, deck: 0) }.foregroundStyle(look.t.a)
                            Button("B") { lib.load(t.url, deck: 1) }.foregroundStyle(look.t.b)
                        }.buttonStyle(.borderless).font(.caption.bold())
                    }.width(44)
                    TableColumn("Preview") { t in PreviewCell(url: t.url).frame(height: 22) }.width(min: 90, ideal: 150)
                    TableColumn("Title", value: \.title)
                    TableColumn("Artist", value: \.artist)
                    TableColumn("BPM", value: \.bpm) { t in Text(t.bpm > 0 ? String(format: "%.1f", t.bpm) : "").monospacedDigit() }.width(56)
                    TableColumn("Time", value: \.duration) { t in Text(t.duration > 0 ? String(format: "%d:%02d", Int(t.duration) / 60, Int(t.duration) % 60) : "").monospacedDigit() }.width(52)
                } rows: {
                    ForEach(list) { t in TableRow(t).draggable(t.url) }
                }
                .contextMenu(forSelectionType: URL.self) { sel in
                    if let u = sel.first {
                        Button("Load on A") { lib.load(u, deck: 0) }
                        Button("Load on B") { lib.load(u, deck: 1) }
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([u]) }
                    }
                } primaryAction: { sel in
                    if let u = sel.first, lib.loadMode == .free { lib.loadToFree(u) }
                }
                .onChange(of: lib.selected) { _, new in
                    // alternate mode: a click loads A, the next click B; the selection is let go so the same row can be clicked again
                    guard let u = new, lib.loadMode == .alternate, !lib.byKnob else { lib.byKnob = false; return }
                    lib.clicked(u)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { if lib.selected == u { lib.selected = nil } }
                }
                .scrollContentBackground(.hidden)
            }
        }
        .frame(minHeight: 220)
        .glass()
    }
}

/// Folders: where we are, one step up, the subfolders to step into, pin this folder
struct FolderBar: View {
    @ObservedObject var lib = Library.shared
    @ObservedObject var look = Look.shared
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Button { lib.browse(lib.browsePath.deletingLastPathComponent()) } label: { Image(systemName: "arrow.up") }.help("One folder up")
                Text(lib.browsePath.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")).font(.caption).foregroundStyle(look.t.dim)
                Button { lib.pin(lib.browsePath.path) } label: {
                    Image(systemName: lib.pins.contains(lib.browsePath.path) ? "pin.fill" : "pin")
                }.help("Pin this folder (one click away in the sidebar)")
                ForEach(lib.subfolders, id: \.self) { f in
                    Button { lib.browse(f) } label: { Label(f.lastPathComponent, systemImage: "folder").font(.caption) }
                }
            }
            .buttonStyle(.bordered).controlSize(.small)
            .padding(.horizontal, 8)
        }
    }
}

/// AUTOMIX: mixes the list in the order it is shown (sorted, filtered), chorus to chorus
struct AutoMixButton: View {
    @ObservedObject var am = AutoMix.shared
    var body: some View {
        Button { am.toggle() } label: {
            if HW.isMac {
                // v27: a key with a copper ring; lit green while Automix runs
                HStack(spacing: 5) {
                    Image(systemName: "infinity")
                    Text(am.on ? "AUTOMIX \(am.index + 1)/\(am.queue.count)" : "AUTOMIX").font(.system(size: 10, weight: .medium))
                }
                .padding(.horizontal, 10).frame(height: 22)
                .hwKey(lit: am.on ? HW.on : nil, ring: true)
            } else {
            HStack(spacing: 5) {
                Image(systemName: "infinity")
                Text(am.on ? "AUTOMIX \(am.index + 1)/\(am.queue.count)" : "AUTOMIX").font(.system(size: 11, weight: .bold))
            }
            .padding(.horizontal, 10).frame(height: 24)
            .foregroundStyle(am.on ? Color.black : Color.white)
            .background(Capsule().fill(am.on ? Color(hex: 0x3BD16F) : Color.white.opacity(0.1)))
            }
        }
        .buttonStyle(.hit)
        .help("Mix the list as it is sorted: each song's chorus, blended in its break into the next (from the selected row)")
    }
}
