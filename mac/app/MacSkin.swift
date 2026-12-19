// MacSkin.swift: the MAC skin, built to Marko's reference screenshot of djay Pro 6 (Two Decks, Phrase Meter), 11.12.2026:
// "this image is ground truth for our UI ... with what features we don't have, we don't put that buttons".
// Top to bottom: toolbar · deck headers + Phrase Meter in the middle · overviews with the SECTIONS strip · SYNC column, section
// pads, part rings, the mixer and the moving waveforms in the middle · transport (PLAY, Set/MIX IN, LOOP, PHRASE, crossfader) ·
// library (source icons, Playlists panel, table with artwork). Names and wording are ours (DJ Mantra, SECTIONS).
import SwiftUI
import AppKit

enum M {
    // v27: the HARDWARE template's tokens (HW.swift, kit/hardware.css)
    static let bg = HW.device, panel = HW.panel, tile = Color(hex: 0x2B2A29), raised = Color(hex: 0x2A2928), deck = HW.panel
    static let line = Color.black.opacity(0.55), text = HW.ink, dim = HW.ink2, faint = HW.ink3
    static let play = HW.on, select = HW.blue
    /// part colours as djay draws them: intro / outro blue, verse green, chorus pink-red
    static func part(_ n: String) -> Color {
        switch n {
        case "INTRO", "OUTRO", "AMBIENT": return Color(hex: 0x3B82F6)
        case "VERSE", "MAIN", "PART A", "PART C": return Color(hex: 0x22C98A)
        case "CHORUS", "DROP": return Color(hex: 0xF0457A)
        case "BUILD-UP": return Color(hex: 0xF5A23A)
        case "BREAKDOWN", "BRIDGE", "PART B": return Color(hex: 0xA77BF3)
        default: return Color(hex: 0x8A93B8)
        }
    }
    static func nice(_ n: String) -> String { n.prefix(1) + n.dropFirst().lowercased() }
}

// MARK: the screen

struct MacSkinView: View {
    @ObservedObject var e = DJEngine.shared
    /// the height of everything above the library as it is drawn (toolbar 38, deck tops 104, deck bodies 232, transport 66; v27: the
    /// device's edge 6 and the 4 px between its plates)
    static let topDesign: CGFloat = 440 + MWaveTop.height + 6 + 4 * 4
    var top: some View {
        // v27 (HARDWARE): one device; the waveforms behind glass, each group a plate 4 px from the next
        VStack(spacing: 4) {
            MToolbar()
            MWaveTop().hwDisplay()
            ZStack(alignment: .top) {
                VStack(spacing: 4) {
                    HStack(spacing: 4) {
                        MDeckTop(d: e.decks[0]).hwPanel()
                        PhraseMeter().frame(width: 300, height: 104)
                        MDeckTop(d: e.decks[1]).hwPanel()
                    }
                    HStack(spacing: 4) {
                        MDeckBody(d: e.decks[0])
                        MCentre().frame(maxHeight: .infinity).hwPanel()
                        MDeckBody(d: e.decks[1])
                    }
                    .frame(height: 232)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            MTransport().frame(height: 66)
        }
        .padding(.horizontal, 6).padding(.top, 6)
        .frame(height: Self.topDesign, alignment: .top)
    }
    var body: some View {
        // Marko, 12.12.2026: compared full screen to full screen, djay's decks grow with the window and take more than half of
        // it, ours stayed small. The deck zone is now drawn at its own size and enlarged as one piece: half the window, at most 1.7x.
        GeometryReader { g in
            let k = min(1.7, max(1, g.size.height * 0.64 / Self.topDesign))   // the reference gives the decks 65 % of the window
            VStack(spacing: 0) {
                top.frame(width: g.size.width / k)
                    .scaleEffect(k, anchor: .topLeading)
                    .frame(width: g.size.width, height: Self.topDesign * k, alignment: .topLeading)
                MLibrary().padding(6)
            }
        }
        .background(HW.device)
        .foregroundStyle(M.text)
        .preferredColorScheme(.dark)
    }
}

struct MToolbar: View {
    @ObservedObject var midi = Midi.shared
    @ObservedObject var look = Look.shared
    @ObservedObject var lib = Library.shared
    var body: some View {
        HStack(spacing: 18) {
            Menu {
                Button("Choose Music Folder…") { lib.choose() }
                Button(lib.analysing.isEmpty ? "Analyse All (tempo and SECTIONS)" : "Stop Analysing") { lib.analyseAll() }
                Picker("Click in the list", selection: $lib.loadMode) { ForEach(LoadMode.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                Divider()
                Button("Check for Updates…") { Updater.checkAtStart(delay: 0, manual: true) }
            } label: { Image(systemName: "line.3.horizontal").font(.system(size: 13)).foregroundStyle(HW.ink) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .frame(width: 28, height: 22).hwKey()
            Text("DJ MANTRA").font(.system(size: 14, weight: .semibold)).tracking(0.7).foregroundStyle(HW.copper2)
            AutoMixButton()
            Spacer()
            HStack(spacing: 6) {
                HWLed(on: midi.herculesConnected)
                Text(midi.herculesConnected ? "Mix Ultra" : "No controller").font(HW.label(10)).foregroundStyle(HW.ink)
            }
            HWSeg(value: $look.kind, items: SkinKind.allCases.map { ($0, $0.rawValue) })
            HStack(spacing: 5) { Image(systemName: "rectangle.split.2x1"); Text("Two Decks") }.font(HW.label(10))
                .padding(.horizontal, 9).frame(height: 22).hwKey()
        }
        .padding(.horizontal, 12).frame(height: 38)
        // Marko, 12.12.2026: where djay has its logo, the top middle, DJ Mantra shows the real time (v27: behind a small glass)
        .overlay(TimelineView(.periodic(from: .now, by: 1)) { t in
            Text(t.date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits))
                .font(HW.mono(18, .medium)).tracking(1).foregroundStyle(HW.hot).shadow(color: HW.hot.opacity(0.5), radius: 6)
                .padding(.horizontal, 12).frame(height: 28).hwDisplay(radius: 4)
        }.allowsHitTesting(false))
        .background(RoundedRectangle(cornerRadius: 8).fill(HW.strip))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(HW.edge, lineWidth: 1))
    }
}

// MARK: deck top: header + overview with SECTIONS

struct ArtView: View {
    let url: URL?
    var size: CGFloat = 40
    var wide: CGFloat? = nil
    @State private var img: NSImage?
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3).fill(LinearGradient(colors: [Color(hex: 0x2A2928), Color(hex: 0x161616)], startPoint: .top, endPoint: .bottom))
            if let i = img { Image(nsImage: i).resizable().aspectRatio(contentMode: .fill) }
            else { Image(systemName: "music.note").font(.system(size: size * 0.35)).foregroundStyle(HW.copper) }
        }
        .frame(width: wide ?? size, height: size).clipShape(RoundedRectangle(cornerRadius: 3))
        .task(id: url) { img = nil; if let u = url { Library.shared.artwork(u) { img = $0 } } }
    }
}

struct MDeckTop: View {
    @ObservedObject var d: Deck
    var body: some View {
        // as the reference draws both decks: artwork, title over artist | BPM, the time left with a minus, the key in Camelot
        // with KEY ‹ › under it
        VStack(spacing: 4) {
            HStack(spacing: 10) {
                ArtView(url: d.url)
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.title).font(.system(size: 15, weight: .medium)).foregroundStyle(HW.ink).lineLimit(1)
                    HStack(spacing: 8) {
                        Text(d.artist).lineLimit(1)
                        if d.loaded {
                            Rectangle().fill(M.line).frame(width: 1, height: 14)
                            Menu {
                                Button("BPM Half (÷2)") { d.bpmHalf() }
                                Button("BPM Double (×2)") { d.bpmDouble() }
                                Divider()
                                Button("Shift Downbeat Left") { d.shiftDownbeat(-1) }
                                Button("Shift Downbeat Right") { d.shiftDownbeat(1) }
                                Button("Beat 1 of the phrase here") { d.phraseOneHere() }
                                Button("Tap BPM") { d.tap() }
                            } label: { Text(d.bpm.map { String(format: "%.0f BPM", $0) } ?? (d.analysing ? "… BPM" : "")).font(.system(size: 13)).foregroundStyle(M.dim) }
                                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                                .help("BPM: half, double, shift the downbeat")
                        }
                    }.font(.system(size: 11)).foregroundStyle(M.dim)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                TimelineView(.periodic(from: .now, by: 0.05)) { _ in
                    Text(d.loaded ? "-" + clock2(d.duration - d.time) : "").font(HW.mono(14, .medium)).foregroundStyle(HW.hot)
                        .help("Time left. Whole track: \(clock2(d.duration, short: true))")
                }
                VStack(spacing: 3) {
                    Text(d.keyNow.map { Keys.camelot($0) } ?? "").font(HW.mono(13, .medium)).foregroundStyle(HW.hot)
                        .help(d.keyNow.map { "Key of this part: \($0). Whole song: \(d.key ?? "?")" } ?? "")
                    HStack(spacing: 0) {
                        Button { d.shiftKey(-1) } label: { Image(systemName: "chevron.left").font(.system(size: 9, weight: .bold)).frame(width: 18, height: 20) }.buttonStyle(.hit)
                        Text("KEY").font(.system(size: 10, weight: .medium)).padding(.horizontal, 6).frame(height: 18)
                            .hwKey(lit: d.keyShift == 0 ? nil : HW.hot, ring: true, radius: 4)
                            .contentShape(Rectangle()).onTapGesture { d.matchKeyToggle() }.help("KEY ‹ ›: move the key by half steps. Click KEY: Match Key (to the other deck); again: back to the track's own key.")
                        Button { d.shiftKey(1) } label: { Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).frame(width: 18, height: 20) }.buttonStyle(.hit)
                    }.foregroundStyle(M.dim)
                }
                .frame(width: 74).opacity(d.loaded ? 1 : 0.3)
                MMoreMenu(d: d).opacity(d.loaded ? 1 : 0.3)
            }
            .padding(.horizontal, 12).padding(.top, 8)
            MOverview(d: d).frame(height: 46).padding(.horizontal, 4).hwDisplay(radius: 4).padding(.horizontal, 8).padding(.bottom, 4)
        }
        .frame(maxWidth: .infinity).frame(height: 104, alignment: .top)
        .modifier(DeckDrop(deck: d.id))
    }
}

/// djay's "More" button of the deck: the track options of its manual (Double, Load previous / next, Eject) and the grid and part tools
struct MMoreMenu: View {
    @ObservedObject var d: Deck
    var body: some View {
        Menu {
            Button("Double (the other deck's track, at its place)") { _ = Shortcuts.run("double", target: "\(d.id)") }
            Button("Load previous track") { Library.shared.loadNeighbour(d.id, -1) }
            Button("Load next track") { Library.shared.loadNeighbour(d.id, 1) }
            Button("Eject") { d.eject() }
            Divider()
            Button("Phrase Sync") { d.phraseSync() }
            Button("Match Key") { d.matchKeyToggle() }
            Divider()
            Button("BPM Half (÷2)") { d.bpmHalf() }
            Button("BPM Double (×2)") { d.bpmDouble() }
            Button("Shift Downbeat Left") { d.shiftDownbeat(-1) }
            Button("Shift Downbeat Right") { d.shiftDownbeat(1) }
            Divider()
            Button("Reset Sections") { d.resetSections() }
            Button("Delete all cue points") { d.clearCues() }
            Button("Reset EQ, filter, gain, tempo") { d.resetSliders() }
            if let u = d.url { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([u]) } }
        } label: { Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).foregroundStyle(HW.ink) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .frame(width: 28, height: 20).hwKey()
            .help("More: track options, Phrase Sync, Match Key, beat grid, Reset Sections")
    }
}

func clock2(_ t: Double, short: Bool = false) -> String {
    let s = max(0, t)
    return short ? String(format: "%02d:%02d", Int(s) / 60, Int(s) % 60)
                 : String(format: "%02d:%02d.%02d", Int(s) / 60, Int(s) % 60, Int((s * 100).truncatingRemainder(dividingBy: 100)))
}

/// the whole track: cue triangles over it, the waveform in the part colours, the SECTIONS strip with names under it
struct MOverview: View {
    @ObservedObject var d: Deck
    @State private var width: CGFloat = 1
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { tl in
            Canvas { ctx, size in
                let top: CGFloat = 8, strip: CGFloat = 14, h = size.height - top - strip - 2, cy = top + h / 2
                guard let w = d.wave, w.count > 0, d.duration > 0 else {
                    ctx.fill(Path(CGRect(x: 0, y: cy, width: size.width, height: 1)), with: .color(M.line)); return
                }
                let playX = CGFloat(d.time / d.duration) * size.width
                let n = Int(size.width / 2), per = max(1, w.count / max(1, n))
                for k in 0..<n {
                    let s = k * per, e = min(w.count, s + per)
                    guard s < e else { break }
                    var p: Float = 0
                    for i in stride(from: s, to: e, by: max(1, (e - s) / 12)) { p = max(p, w.peak(i)) }
                    let t = Double(s) / Wave.perSecond
                    let c = d.sectionIndex(t).map { M.part(d.sections[$0].name) } ?? M.dim
                    let hh = max(1, CGFloat(p) * (h / 2))
                    ctx.fill(Path(CGRect(x: CGFloat(k) * 2, y: cy - hh, width: 1.4, height: hh * 2)), with: .color(c.opacity(CGFloat(k) * 2 < playX ? 0.4 : 0.95)))
                }
                for (i, s) in d.sections.enumerated() {
                    let end = i + 1 < d.sections.count ? d.sections[i + 1].start : d.duration
                    let x0 = CGFloat(s.start / d.duration) * size.width, x1 = CGFloat(end / d.duration) * size.width
                    let now = d.sectionIndex(d.time) == i
                    let r = CGRect(x: x0, y: size.height - strip, width: max(1, x1 - x0 - 1), height: strip)
                    ctx.fill(Path(r), with: .color(M.part(s.name).opacity(now ? 0.55 : 0.18)))
                    if r.width > 28 { ctx.draw(Text(r.width > 90 ? d.sectionFull(i) : d.sectionLabel(i)).font(.system(size: 9)).foregroundColor(now ? .white : M.part(s.name)), at: CGPoint(x: r.midX, y: r.midY)) }
                    // the part start marker (djay's little triangles)
                    var tri = Path(); tri.move(to: CGPoint(x: x0 - 4, y: 0)); tri.addLine(to: CGPoint(x: x0 + 4, y: 0)); tri.addLine(to: CGPoint(x: x0, y: 6)); tri.closeSubpath()
                    ctx.stroke(tri, with: .color(M.part(s.name)), lineWidth: 1)
                }
                let cx = CGFloat(d.cue / d.duration) * size.width
                var c = Path(); c.move(to: CGPoint(x: cx - 5, y: 0)); c.addLine(to: CGPoint(x: cx + 5, y: 0)); c.addLine(to: CGPoint(x: cx, y: 7)); c.closeSubpath()
                ctx.fill(c, with: .color(.white))
                ctx.fill(Path(CGRect(x: playX - 1, y: top, width: 2, height: h)), with: .color(.white))
            }
            .id(tl.date)
        }
        .contentShape(Rectangle())
        .overlay(alignment: .topLeading) {
            // right click on any part of the overview: that section's menu
            ZStack(alignment: .topLeading) {
                ForEach(Array(d.sections.enumerated()), id: \.offset) { i, s in
                    let x0 = d.duration > 0 ? CGFloat(s.start / d.duration) * width : 0
                    let x1 = d.duration > 0 ? CGFloat(d.sectionEnd(i) / d.duration) * width : 0
                    Color.clear.contentShape(Rectangle()).frame(width: max(1, x1 - x0), height: 200)
                        .offset(x: x0).contextMenu { SectionMenu(d: d, i: i) }
                }
            }
        }
        .gesture(DragGesture(minimumDistance: 0).onEnded { v in
            guard d.duration > 0 else { return }
            let at = Double(v.location.x / max(1, width)) * d.duration
            if v.location.y > 30, let i = d.sectionIndex(at) { d.seek(to: d.sections[i].start) } else { d.seek(to: at) }
        })
        .background(GeometryReader { g in Color.clear.onAppear { width = g.size.width }.onChange(of: g.size.width) { _, n in width = n } })
    }
}

// MARK: Phrase Meter

/// for each deck a ruler of beats coloured by part, the play line in the middle; the beats to the next part, the part's name,
/// ‹ PHRASE › to jump to the previous or the next part
struct PhraseMeter: View {
    @ObservedObject var e = DJEngine.shared
    var body: some View {
        VStack(spacing: 4) {
            VStack(spacing: 2) {
                PhraseRuler(d: e.decks[0], up: false)
                PhraseRuler(d: e.decks[1], up: true)
            }
            .overlay(Rectangle().fill(Color.white.opacity(0.9)).frame(width: 2))
            .frame(height: 54)
            HStack(spacing: 0) {
                PhraseHalf(d: e.decks[0])
                Rectangle().fill(M.line).frame(width: 1, height: 26)
                PhraseHalf(d: e.decks[1])
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .hwDisplay(radius: 6)
        .padding(4).hwPanel(low: true)
    }
}

/// one deck's ruler of the Phrase Meter: it watches its own deck, so it draws as soon as a track is loaded
struct PhraseRuler: View {
    @ObservedObject var d: Deck
    let up: Bool
    var body: some View {
        TimelineView(.animation) { tl in
            Canvas { ctx, size in ruler(ctx, d, CGRect(origin: .zero, size: size), up: up) }
                .id(tl.date)
        }
    }

    func ruler(_ ctx: GraphicsContext, _ d: Deck, _ r: CGRect, up: Bool) {
        guard d.loaded, let bpm = d.bpm, let off = d.beatOffset else {
            ctx.fill(Path(CGRect(x: r.minX, y: up ? r.minY : r.maxY - 2, width: r.width, height: 2)), with: .color(M.line)); return
        }
        let l = 60 / bpm, t = d.time, beats = 32.0
        let pps = Double(r.width) / (beats * l), mid = Double(r.midX)
        var k = ((t - beats / 2 * l - off) / l).rounded(.down)
        while true {
            let bt = off + k * l, x = mid + (bt - t) * pps
            if x > Double(r.maxX) { break }
            if x >= Double(r.minX) {
                let i = d.sectionIndex(bt)
                let c = i.map { M.part(d.sections[$0].name) } ?? M.dim
                let start = i.map { abs(d.sections[$0].start - bt) < l / 2 } ?? false
                let bar = Int(k) % 4 == 0
                let hh: CGFloat = start ? r.height * 0.8 : (bar ? r.height * 0.42 : r.height * 0.26)
                let y = up ? r.maxY - hh : r.minY
                ctx.fill(Path(CGRect(x: CGFloat(x) - (start ? 1.5 : 1), y: y, width: start ? 3 : 2, height: hh)), with: .color(c))
            }
            k += 1
        }
        // the baseline in the colour of each part
        for (i, s) in d.sections.enumerated() {
            let end = i + 1 < d.sections.count ? d.sections[i + 1].start : d.duration
            let x0 = max(Double(r.minX), mid + (s.start - t) * pps), x1 = min(Double(r.maxX), mid + (end - t) * pps)
            if x1 > x0 { ctx.fill(Path(CGRect(x: x0, y: up ? Double(r.maxY) - 2 : Double(r.minY), width: x1 - x0, height: 2)), with: .color(M.part(s.name))) }
        }
    }
}

struct PhraseHalf: View {
    @ObservedObject var d: Deck
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            let i = d.sectionIndex(d.time)
            let name = i.map { d.sectionFull($0) }
            // one line: ‹  -16  Verse  ›
            HStack(spacing: 4) {
                Button { d.previousSection() } label: { Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold)).frame(width: 22, height: 24) }
                    .help("PHRASE: previous part")
                Text(d.beatsToNext(d.time).map { "-\($0)" } ?? "–").font(.system(size: 14, weight: .semibold).monospacedDigit())
                Text(name ?? (d.analysing ? "…" : "")).font(.system(size: 13, weight: .medium))
                    .foregroundStyle(i.map { M.part(d.sections[$0].name) } ?? M.dim).lineLimit(1).minimumScaleFactor(0.6)
                    .contextMenu { if let i = i { SectionMenu(d: d, i: i) } }
                Button { d.nextSection() } label: { Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).frame(width: 22, height: 24) }
                    .help("PHRASE: next part")
            }
            .buttonStyle(.hit).foregroundStyle(M.text)
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: deck body: SYNC column + section pads (mirrored on deck B)

struct MDeckBody: View {
    @ObservedObject var d: Deck
    var body: some View {
        HStack(spacing: 0) {
            if d.id == 0 { MSyncColumn(d: d); MPads(d: d) } else { MPads(d: d); MSyncColumn(d: d) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .hwPanel()
        .modifier(DeckDrop(deck: d.id))
    }
}

struct MSyncColumn: View {
    @ObservedObject var d: Deck
    var body: some View {
        VStack(spacing: 6) {
            Button { if d.synced { d.synced = false } else { DJEngine.shared.sync(d) } } label: {
                Text("SYNC").font(.system(size: 11, weight: .medium)).frame(width: 60, height: 24)
                    .hwKey(lit: d.synced ? HW.amber : nil, ring: true)
            }.buttonStyle(.hit)
            // the tempo and the pitch behind a small glass
            VStack(spacing: 1) {
                Text(d.bpm.map { String(format: "%.1f", $0 * d.speed) } ?? "--").font(HW.mono(13, .medium)).foregroundStyle(HW.hot)
                Menu {
                    ForEach([8.0, 16, 50], id: \.self) { r in Button("±\(Int(r)) %") { d.range = r } }
                    Button("Key lock: \(d.keyLock ? "on" : "off")") { d.keyLock.toggle() }
                } label: { Text(String(format: "%+.1f %%", d.pitch)).font(HW.mono(10)).foregroundStyle(HW.ink2) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
            .frame(width: 66, height: 36).hwDisplay(radius: 4)
            MPitchSlider(d: d).frame(width: 52, height: 92)
            HStack(spacing: 4) {
                Button { d.pitch = max(-d.range, d.pitch - 0.1); d.synced = false } label: { Image(systemName: "minus").font(.system(size: 9, weight: .semibold)).frame(width: 26, height: 18).hwKey(radius: 4) }.help("Tempo -0.1 %")
                Button { d.pitch = min(d.range, d.pitch + 0.1); d.synced = false } label: { Image(systemName: "plus").font(.system(size: 9, weight: .semibold)).frame(width: 26, height: 18).hwKey(radius: 4) }.help("Tempo +0.1 %")
            }.buttonStyle(.hit)
        }
        .frame(width: 96).padding(.vertical, 8)
    }
}

/// djay's small pitch slider: a short vertical track with a horizontal handle; double click = 0
struct MPitchSlider: View {
    @ObservedObject var d: Deck
    var body: some View {
        GeometryReader { g in
            let h = g.size.height, v = 0.5 + d.pitch / (2 * d.range)
            // v27: a HARDWARE fader, ticks the whole length at half strength (Marko: "I don't need these holes")
            HWVFaderFace(pos: v, cap: 11)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g2 in
                let p = Double(max(0, min(1, (g2.location.y - 5) / (h - 11))))
                d.pitch = (p - 0.5) * 2 * d.range; d.synced = false
            })
            .onTapGesture(count: 2) { d.pitch = 0 }
        }
    }
}

/// the tool row, 2 × 4 pads (one per part of the song: name + play triangle in its colour), the bank line
struct MPads: View {
    @ObservedObject var d: Deck
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button { d.quantize.toggle() } label: { Text("Q").font(.system(size: 11, weight: .medium)).frame(width: 24, height: 20).hwKey(lit: d.quantize ? HW.blue : nil, radius: 4) }
                    .help("Quantize: loops and Set snap to the beat")
                Button { d.toggleLoop() } label: { Image(systemName: "repeat").font(.system(size: 11)).frame(width: 26, height: 20).hwKey(lit: d.looping ? HW.on : nil, radius: 4) }
                    .help("Loop \(beatsText(d.loopBeats)) beats")
                if d.padMode == 1 {
                    // djay's "Slice options" popup: slicing length, repeat length while a pad is held
                    Menu {
                        SwiftUI.Section("Slicing (8 slices over)") {
                            ForEach(Deck.sliceLengths, id: \.self) { b in
                                Button(ticked(d.sliceBeats == b, beatsText(b * 8) + " beats")) { d.setSliceBeats(b) }
                            }
                        }
                        SwiftUI.Section("Repeat while a pad is held") {
                            ForEach(Deck.sliceRepeatLens, id: \.self) { b in
                                Button(ticked(d.sliceRepeatLen == b, beatsText(b) + " beat")) { d.sliceRepeatLen = b }
                            }
                        }
                    } label: { Text(beatsText(d.sliceBeats * 8)).font(.system(size: 13, weight: .semibold)).foregroundStyle(M.dim) }
                        .menuStyle(.borderlessButton).fixedSize().help("Slice options: slicing length and repeat length")
                    Button { d.toggleSliceRepeat() } label: { Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 11)).frame(width: 26, height: 20).hwKey(lit: d.sliceRepeat ? HW.on : nil, radius: 4) }
                        .help("Slice repeat: the eight slices go round")
                }
                Spacer()
                Menu {
                    ForEach(0..<Deck.padModeNames.count, id: \.self) { m in
                        Button(ticked(d.padMode == m, Deck.padModeNames[m])) { d.setPadMode(m) }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "square.grid.2x2").font(.system(size: 10))
                        Text(Deck.padModeNames[d.padMode]).font(.system(size: 10, weight: .medium))
                    }
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .padding(.horizontal, 9).frame(height: 20).hwKey(lit: d.padMode == 0 ? nil : HW.hot, radius: 4)
                .help("Pads: SECTIONS, SLICE, HOT CUES (cue points 1-8) or LOOP ROLL")
            }
            .buttonStyle(.hit).font(.system(size: 13)).padding(.horizontal, 10).frame(height: 32)
            if d.padMode == 1 { MSlicePads(d: d).padding(.horizontal, 10) } else if d.padMode == 2 { MCuePads(d: d).padding(.horizontal, 10) } else if d.padMode == 3 { MRollPads(d: d).padding(.horizontal, 10) } else {
            TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                let now = d.sectionIndex(d.time)
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(0..<2) { row in
                        GridRow {
                            ForEach(0..<4) { col in
                                let i = row * 4 + col
                                MPad(section: i < d.sections.count ? d.sections[i] : nil, label: i < d.sections.count ? d.sectionFull(i) + (d.sectionKeyText(i).isEmpty ? "" : "\n" + d.sectionKeyText(i)) : "", current: now == i, n: i + 1) {
                                    if i < d.sections.count { d.seek(to: d.sections[i].start) }
                                }
                                .contextMenu { SectionMenu(d: d, i: i) }
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
            }
            }
            HStack {
                Text(padFooter).font(HW.label(10)).foregroundStyle(HW.ink2)
                Spacer()
                Text("Bank A").font(HW.label(10)).foregroundStyle(HW.ink)
            }
            .padding(.horizontal, 10).frame(height: 24)
        }
        .frame(maxWidth: .infinity)
    }
}

extension MPads {
    var padFooter: String {
        switch d.padMode {
        case 1: return "8 slices of \(beatsText(d.sliceBeats)) \(d.sliceBeats == 1 ? "beat" : "beats"), hold: repeat \(beatsText(d.sliceRepeatLen))"
        case 2: return "\(d.cuePoints.compactMap { $0 }.count) of 8 cue points · ⇧ click: delete"
        case 3: return "hold a pad: loop roll"
        default: return d.sections.count > 8 ? "\(d.sections.count) parts, 8 shown" : "\(d.sections.count) parts"
        }
    }
}

/// a pad that knows press and release (a Button only knows the click): the roll and the held slice need both. The whole pad reacts.
struct PressPad<Label: View>: View {
    let down: () -> Void, up: () -> Void
    @ViewBuilder var label: Label
    @State private var held = false
    var body: some View {
        label
            .contentShape(Rectangle())
            .opacity(held ? 0.75 : 1)
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in if !held { held = true; down() } }
                .onEnded { _ in held = false; up() })
    }
}

/// HOT CUES: djay's Cue Points pads, 1-8; an empty pad sets the cue here, a set pad jumps there; ⇧ click or the menu deletes it
struct MCuePads: View {
    @ObservedObject var d: Deck
    static let colours: [Int] = [0xF0457A, 0xF5A23A, 0xE8C547, 0x22C98A, 0x3BC9DB, 0x3B82F6, 0xA77BF3, 0xEC6CD0]
    var body: some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(0..<2) { row in
                GridRow {
                    ForEach(0..<4) { col in
                        let i = row * 4 + col
                        let c = d.cuePoints[i]
                        Button { d.padPress(i, shift: NSEvent.modifierFlags.contains(.shift)) } label: {
                            // v27: a rubber pad; a set cue glows dimly in its colour
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Cue \(i + 1)").font(.system(size: 10, weight: .medium)).foregroundStyle(HWPadInk.top(c != nil))
                                Text(c.map { clock2($0) } ?? "＋ set").font(HW.mono(10)).foregroundStyle(HWPadInk.num(c != nil))
                            }
                            .padding(.horizontal, 8).padding(.vertical, 7)
                            .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
                            .background(HWPadFace(lit: c == nil ? nil : Color(hex: MCuePads.colours[i])))
                        }
                        .buttonStyle(.hit)
                        .contextMenu {
                            Button("Set cue \(i + 1) here") { d.setCuePoint(i) }
                            Button("Delete cue \(i + 1)") { d.clearCue(i) }.disabled(c == nil)
                            Button("Delete all cue points") { d.clearCues() }
                        }
                    }
                }
            }
        }
    }
}

/// LOOP ROLL: hold a pad, the track rolls that many beats; let go, it goes on where it would have been
struct MRollPads: View {
    @ObservedObject var d: Deck
    var body: some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            ForEach(0..<2) { row in
                GridRow {
                    ForEach(0..<4) { col in
                        let i = row * 4 + col
                        let on = d.rollPad == i
                        PressPad(down: { d.padPress(i) }, up: { d.padRelease() }) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(beatsText(Deck.rollSizes[i])).font(.system(size: 15, weight: .medium)).foregroundStyle(HWPadInk.num(on))
                                Text(Deck.rollSizes[i] == 1 ? "beat" : "beats").font(HW.label(10)).foregroundStyle(HWPadInk.top(on))
                            }
                            .padding(.horizontal, 8).padding(.vertical, 7)
                            .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
                            .background(HWPadFace(lit: on ? HW.on : nil, strong: on))
                        }
                        .help("Hold: loop roll of \(beatsText(Deck.rollSizes[i])) beats")
                    }
                }
            }
        }
        .opacity(d.loaded ? 1 : 0.4)
    }
}

struct MPad: View {
    let section: Section?, label: String, current: Bool
    var n = 0
    let action: () -> Void
    var body: some View {
        // v27: a rubber pad that glows dimly in its part's colour; the part that plays glows a little more
        Button(action: action) {
            Text(label.uppercased()).font(.system(size: 9, weight: .medium)).tracking(0.4).lineLimit(2).minimumScaleFactor(0.7)
                .foregroundStyle(HWPadInk.top(section != nil))
                .padding(.horizontal, 7).padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
                .overlay(alignment: .bottomTrailing) {
                    Text("\(n)").font(.system(size: 10, weight: .semibold)).foregroundStyle(HWPadInk.num(section != nil)).padding(.trailing, 7).padding(.bottom, 5)
                }
                .background(HWPadFace(lit: section.map { M.part($0.name) }, strong: current))
        }.buttonStyle(.hit).disabled(section == nil)
    }
}

/// a menu line with a tick when it is the one chosen
func ticked(_ on: Bool, _ s: String) -> String { on ? "✓ " + s : s }

func beatsText(_ b: Double) -> String { b >= 1 ? String(Int(b)) : "1/\(Int((1 / b).rounded()))" }

// MARK: centre: the two part rings, the mixer and the moving waveforms

struct MCentre: View {
    @ObservedObject var e = DJEngine.shared
    var body: some View {
        // v27: the jog wheels, and under each its N key (Marko, 19.12.2026: the N is a small key BELOW the jog wheel)
        HStack(spacing: 6) {
            jog(e.decks[0])
            MChannel(d: e.decks[0])
            MChannel(d: e.decks[1])
            jog(e.decks[1])
        }
        .fixedSize(horizontal: true, vertical: false)      // as wide as its parts: at 560 the Deck B ring was cut at its right edge
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }
    func jog(_ d: Deck) -> some View {
        VStack(spacing: 8) {
            MRing(d: d).frame(width: 136, height: 136)
            MNeuralButton(d: d)
        }
    }
}

/// the deck's ring: the part's colour, the part and the beats to the next; a click = file picker, a drag = move through the track
struct MRing: View {
    @ObservedObject var d: Deck
    @State private var last: CGFloat = 0
    @State private var dragged = false
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            let i = d.sectionIndex(d.time)
            let c = i.map { M.part(d.sections[$0].name) } ?? M.dim
            let a = d.time / 60 * 33.333 * 360
            // v27: a HARDWARE jog wheel; the hub turns with the record, the ring is lit while the deck plays; the part's name in its
            // colour (lit) at the top, the beats to the next part at the bottom
            ZStack {
                HWJogFace(angle: a.truncatingRemainder(dividingBy: 360), lit: d.playing)
                VStack(spacing: 0) {
                    if d.loaded {
                        Text(i.map { d.sectionLabel($0) } ?? d.name).font(.system(size: 10, weight: .semibold)).foregroundStyle(i == nil ? HW.copper : c)
                            .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: 60)
                        Spacer()
                        Text(d.beatsToNext(d.time).map { "- \($0)" } ?? "Deck \(d.name)").font(HW.mono(10, .medium)).foregroundStyle(HW.copper)
                    } else {
                        Spacer()
                        Text("Deck \(d.name) · load").font(.system(size: 9, weight: .medium)).tracking(0.4).foregroundStyle(HW.copper)
                    }
                }
                .padding(.vertical, 30)
                .allowsHitTesting(false)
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

/// a slim channel: GAIN, HIGH, MID, LOW, FILTER, the volume fader and its level meter (v21: the value of a knob shows under it while
/// it is away from the middle, as on Android: "LOW -12 dB", "KILL", "LP 800")
struct MChannel: View {
    @ObservedObject var d: Deck
    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            if d.id == 1 { meter; fader }
            VStack(spacing: 2) {
                Knob(value: $d.gain, label: "GAIN", tint: Color(hex: 0xE8C547), size: 26, text: KnobText.gain)
                if d.neural {
                    // djay's Neural Mix column: FILTER, then VOCALS, HARM., DRUMS (SHIFT + drag: the EQ band under it)
                    Knob(value: $d.filter, label: "FILTER", tint: .cyan, size: 26, text: KnobText.filter)
                    Knob(value: $d.vocals, label: "VOCALS", tint: Color(hex: 0xF0457A), center: false, size: 26, text: KnobStem.text, rest: 1,
                         alt: $d.mid, altLabel: "MID", altText: KnobText.eq)
                    Knob(value: $d.harmonies, label: "HARM.", tint: Color(hex: 0x3B82F6), center: false, size: 26, text: KnobStem.text, rest: 1,
                         alt: $d.high, altLabel: "HIGH", altText: KnobText.eq)
                    Knob(value: $d.drums, label: "DRUMS", tint: Color(hex: 0xF5A23A), center: false, size: 26, text: KnobStem.text, rest: 1,
                         alt: $d.low, altLabel: "LOW", altText: KnobText.eq)
                } else {
                    Knob(value: $d.high, label: "HIGH", tint: Color.white.opacity(0.75), size: 26, text: KnobText.eq,
                         alt: $d.harmonies, altLabel: "HARM.", altText: KnobStem.text, altRest: 1)
                    Knob(value: $d.mid, label: "MID", tint: Color.white.opacity(0.75), size: 26, text: KnobText.eq,
                         alt: $d.vocals, altLabel: "VOCALS", altText: KnobStem.text, altRest: 1)
                    Knob(value: $d.low, label: "LOW", tint: Color.white.opacity(0.75), size: 26, text: KnobText.eq,
                         alt: $d.drums, altLabel: "DRUMS", altText: KnobStem.text, altRest: 1)
                    Knob(value: $d.filter, label: "FILTER", tint: .cyan, size: 26, text: KnobText.filter)
                }
            }
            .frame(width: 44)
            if d.id == 0 { fader; meter }
        }
        .frame(width: 84)
    }
    // v27: a HARDWARE fader between whole tick rows, the segmented meter beside it
    var fader: some View { VFader(value: $d.volume, tint: M.play, center: false, inverted: false).frame(width: 26, height: 150) }
    var meter: some View { LevelMeter { d.meter.post }.frame(height: 150) }
}

/// djay's "N ▾": the knobs' mode (EQ or Neural Mix) and Neural Mix Solo
struct MNeuralButton: View {
    @ObservedObject var d: Deck
    var body: some View {
        Menu {
            Button((d.neural ? "" : "✓ ") + "EQ: HIGH / MID / LOW") { d.neural = false }
            Button((d.neural ? "✓ " : "") + "Neural Mix: VOCALS / HARM. / DRUMS") { d.neural = true }
            Divider()
            Button((d.solo == "vocals" ? "✓ " : "") + "Neural Mix Solo: Vocals") { d.soloStem("vocals") }
            Button((d.solo == "harmonies" ? "✓ " : "") + "Neural Mix Solo: Harmonies") { d.soloStem("harmonies") }
            Button((d.solo == "drums" ? "✓ " : "") + "Neural Mix Solo: Drums") { d.soloStem("drums") }
            Divider()
            Button(ticked(d.solo == "acapella", "Neural Mix Solo Exclusive: Acapella")) { d.soloStem("acapella") }
            Button(ticked(d.solo == "instrumental", "Neural Mix Solo Exclusive: Instrumental")) { d.soloStem("instrumental") }
            Button("All stems back") { d.soloStem("none") }
        } label: {
            Text("N").font(.system(size: 10, weight: .semibold))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .frame(width: 26, height: 16)
        .hwKey(lit: d.neural ? HW.amber : nil, ring: true, radius: 4)
        .help("N: the knobs turn the EQ or Neural Mix (vocals, harmonies, drums). SHIFT + drag a knob turns the other set.")
    }
}

// MARK: transport

struct MTransport: View {
    @ObservedObject var e = DJEngine.shared
    var body: some View {
        HStack(spacing: 4) {
            HStack(spacing: 14) {
                MPlay(d: e.decks[0]); MSet(d: e.decks[0]); MLoop(d: e.decks[0]); MPhrase(d: e.decks[0])
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).frame(maxWidth: .infinity, maxHeight: .infinity).hwPanel()
            VStack(spacing: 2) {
                HFader(value: $e.crossfader).frame(width: 190, height: 40)
                    .simultaneousGesture(TapGesture(count: 2).onEnded { e.crossfader = 0.5 })
                Menu {
                    ForEach(0..<DJEngine.curveNames.count, id: \.self) { i in
                        Button((e.xCurve == i ? "✓ " : "") + DJEngine.curveNames[i]) { e.xCurve = i }
                    }
                } label: { Text("CURVE " + DJEngine.curveNames[e.xCurve]).font(HW.label(9)).foregroundStyle(HW.ink2) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .help("Crossfader curve: MIX (both full in the middle), CUT (scratch), DIP (constant power)")
            }
            .frame(width: 236).frame(maxHeight: .infinity).hwPanel(low: true)
            HStack(spacing: 14) {
                Spacer(minLength: 0)
                MPhrase(d: e.decks[1]); MLoop(d: e.decks[1]); MSet(d: e.decks[1]); MPlay(d: e.decks[1])
            }
            .padding(.horizontal, 12).frame(maxWidth: .infinity, maxHeight: .infinity).hwPanel()
        }
    }
}

struct Group2<Content: View>: View {
    let label: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 3) {
            // v27: a row of small dark keys, the printed word under it
            HStack(spacing: 4) { content }
                .font(.system(size: 11))
                .buttonStyle(.hit)
            Text(label).font(HW.label(9)).tracking(0.5).foregroundStyle(HW.ink2)
        }
    }
}

struct MPlay: View {
    @ObservedObject var d: Deck
    var body: some View {
        Button { d.togglePlay() } label: {
            Image(systemName: d.playing ? "pause.fill" : "play.fill").font(.system(size: 16))
                .frame(width: 70, height: 40)
                .hwKey(lit: d.playing ? HW.on : nil, radius: 6)
        }.buttonStyle(.hit).padding(.bottom, 10)
    }
}

struct MSet: View {
    @ObservedObject var d: Deck
    var body: some View {
        Group2(label: "MIX IN") {
            Button { d.setMixIn() } label: { Text("Set").frame(width: 40, height: 26).hwKey() }
                .help("Set the mix-in point here")
            Button { d.cuePress() } label: { Image(systemName: "arrow.uturn.forward").frame(width: 34, height: 26).hwKey() }
                .help("Back to the mix-in point (CUE)")
        }
    }
}

struct MLoop: View {
    @ObservedObject var d: Deck
    var body: some View {
        Group2(label: "LOOP") {
            Button { d.loopSize(-1) } label: { Image(systemName: "chevron.left").font(.system(size: 9, weight: .semibold)).frame(width: 22, height: 26).hwKey() }
            Button { d.toggleLoop() } label: {
                Text(beatsText(d.loopBeats)).font(HW.mono(13, .medium)).foregroundStyle(d.looping ? HW.on : HW.hot)
                    .frame(width: 38, height: 26).hwDisplay(radius: 4)
            }.help("Loop on / off")
            Button { d.loopSize(1) } label: { Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).frame(width: 22, height: 26).hwKey() }
        }
    }
}

struct MPhrase: View {
    @ObservedObject var d: Deck
    var body: some View {
        Group2(label: "PHRASE") {
            Button { d.previousSection() } label: { Image(systemName: "backward.fill").font(.system(size: 10)).frame(width: 34, height: 26).hwKey() }.help("Previous part")
            Button { d.phraseSync() } label: { Image(systemName: "arrow.left.arrow.right").font(.system(size: 10)).frame(width: 30, height: 26).hwKey() }.help("Phrase Sync: this deck's next part starts with the other deck's next part")
            Button { d.nextSection() } label: { Image(systemName: "forward.fill").font(.system(size: 10)).frame(width: 34, height: 26).hwKey() }.help("Next part")
        }
    }
}

// MARK: library

struct MLibrary: View {
    @ObservedObject var lib = Library.shared
    @ObservedObject var am = AutoMix.shared
    var body: some View {
        // v27: plates side by side: the source keys, the playlists, the list behind glass, the Automix panel
        HStack(spacing: 4) {
            MSourceIcons().hwPanel(low: true)
            MPlaylists().frame(width: 250).hwPanel()
            // v26: the table takes what is left and never pushes the Automix panel out of the window
            MTrackTable().padding(4).frame(minWidth: 0, maxWidth: .infinity).hwPanel().clipped()
            if am.panel {
                MAutomixPanel().frame(width: 290).hwPanel().clipped()
            }
        }
        .frame(minHeight: 260)
    }
}

struct MSourceIcons: View {
    @ObservedObject var lib = Library.shared
    var body: some View {
        VStack(spacing: 14) {
            icon("music.note.house", .collection, "Collection")
            icon("folder", .folder, "Folders")
            icon("clock.arrow.circlepath", .history, "History")
            icon("wand.and.stars", .match, "Match: tempo of the playing deck")
            Spacer()
            Button { lib.choose() } label: { Image(systemName: "plus.rectangle.on.folder").frame(width: 30, height: 26).hwKey() }.buttonStyle(.hit)
                .help("Choose the music folder")
        }
        .font(.system(size: 13)).padding(.vertical, 10).frame(width: 46)
    }
    func icon(_ n: String, _ s: Source, _ h: String) -> some View {
        Button { lib.source = s } label: {
            Image(systemName: n).frame(width: 30, height: 26).hwKey(lit: lib.source == s ? HW.hot : nil)
        }.buttonStyle(.hit).help(h)
    }
}

struct MPlaylists: View {
    @ObservedObject var lib = Library.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Playlists").font(.system(size: 13, weight: .semibold)).foregroundStyle(HW.copper2)
                Spacer()
                Button { lib.pin(lib.browsePath.path) } label: { Image(systemName: "plus").font(.system(size: 11)).foregroundStyle(HW.copper2).frame(width: 24, height: 22) }.help("Pin the open folder")
            }
            .buttonStyle(.hit).padding(.horizontal, 12).padding(.vertical, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    row("music.note", "All Music", .collection)
                    row("clock", "History", .history)
                    row("wand.and.stars", "Match", .match)
                    ForEach(lib.pins, id: \.self) { p in
                        row("music.note.list", URL(fileURLWithPath: p).lastPathComponent, .pinned(p)).contextMenu { Button("Unpin") { lib.pin(p) } }
                    }
                    Text("FOLDERS").font(HW.mono(9.5, .medium)).tracking(1.3).foregroundStyle(HW.ink2).padding(.leading, 10).padding(.top, 10).padding(.bottom, 4)
                    ForEach(lib.places, id: \.1) { (n, u) in
                        Button { lib.source = .folder; lib.browse(u) } label: { line(u.path.hasPrefix("/Volumes") ? "externaldrive" : "folder", lib.counted(u, n), on: lib.source == .folder && lib.browsePath == u) }
                            .buttonStyle(.hit)
                    }
                    if lib.source == .folder {
                        ForEach(lib.subfolders, id: \.self) { f in
                            Button { lib.browse(f) } label: { line("folder", "  " + lib.counted(f, f.lastPathComponent), on: false) }.buttonStyle(.hit)
                        }
                    }
                }
                .padding(.horizontal, 6).padding(.vertical, 6)
            }
            .hwDisplay(radius: 5).padding([.horizontal, .bottom], 6)
        }
    }
    func row(_ icon: String, _ t: String, _ s: Source) -> some View {
        Button { lib.source = s } label: { line(icon, t, on: lib.source == s) }.buttonStyle(.hit)
    }
    func line(_ icon: String, _ t: String, on: Bool) -> some View {
        // v27: a line on the glass in mono; the chosen one warm with a bar of light on its left
        HStack(spacing: 8) { Image(systemName: icon).font(.system(size: 11)).frame(width: 16); Text(t).lineLimit(1); Spacer() }
            .font(HW.mono(11.5)).foregroundStyle(on ? HW.hot : HW.ink).padding(.horizontal, 8).frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 4).fill(on ? HW.hot.opacity(0.13) : .clear))
            .overlay(alignment: .leading) { if on { Rectangle().fill(HW.hot).frame(width: 2) } }
            .contentShape(Rectangle())
    }
}

struct MTrackTable: View {
    @ObservedObject var lib = Library.shared
    var title: String {
        switch lib.source {
        case .collection: return "All Music"
        case .folder: return lib.browsePath.lastPathComponent
        case .pinned(let p): return URL(fileURLWithPath: p).lastPathComponent
        case .history: return "History"
        case .match: return "Match"
        }
    }
    var body: some View {
        let list = lib.shown
        let mins = Int(list.reduce(0) { $0 + $1.duration } / 60)
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if lib.source == .folder {
                    Button { lib.analyseAll() } label: {
                        Label(lib.analysing.isEmpty ? "Analyse" : "Stop", systemImage: lib.analysing.isEmpty ? "waveform.badge.magnifyingglass" : "stop.fill")
                            .font(.system(size: 11, weight: .medium)).padding(.horizontal, 10).frame(height: 22)
                            .hwKey(lit: lib.analysing.isEmpty ? nil : HW.amber, ring: true)
                    }.buttonStyle(.hit).help("Tempo and SECTIONS for every track in this folder, one after the other")
                    Toggle("auto", isOn: $lib.autoAnalyse).toggleStyle(.checkbox).font(.system(size: 11))
                        .help("Analyse a folder by itself when it is opened")
                }
                Text(title).font(HW.mono(11.5, .semibold)).foregroundStyle(HW.ink)
                Text("\(list.count) Songs · \(mins) min").font(HW.mono(10.5)).foregroundStyle(HW.ink2)
                if lib.scanning { ProgressView().controlSize(.small) }
                if !lib.analysing.isEmpty {
                    ProgressView().controlSize(.small)
                    Text("analysing \(lib.analysing)").font(.system(size: 11)).foregroundStyle(M.dim)
                }
                Spacer()
                if lib.loadMode == .alternate {
                    Text("click loads \(lib.nextDeck == 0 ? "A" : "B")").font(.system(size: 11)).foregroundStyle(M.dim)
                }
                HStack(spacing: 3) {
                    TextField("BPM", text: $lib.bpmMin).frame(width: 36)
                    Text("–").foregroundStyle(M.faint)
                    TextField("", text: $lib.bpmMax).frame(width: 36)
                }.textFieldStyle(.plain).font(.system(size: 12))
                Button { AutoMix.shared.panel.toggle() } label: {
                    Image(systemName: "sidebar.right").foregroundStyle(AutoMix.shared.panel ? HW.blue : HW.ink2).frame(width: 28, height: 24)
                }.buttonStyle(.hit).help("Show or hide the Automix panel")
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass").foregroundStyle(M.dim)
                    TextField("Search in Playlist", text: $lib.search).textFieldStyle(.plain)
                }
                .font(HW.mono(11)).padding(.horizontal, 8).frame(width: 220, height: 24)
                .hwDisplay(radius: 5)
            }
            .padding(.horizontal, 8).frame(height: 34)
            Table(of: Track.self, selection: $lib.selected, sortOrder: $lib.sort) {
                // the reference's order: artwork, Preview, Title, Artist, BPM, Key, Time, Genre, Album, Year
                TableColumn("") { t in ArtView(url: t.url, size: 34, wide: 84) }.width(88)
                TableColumn("Preview") { t in PreviewCell(url: t.url).frame(height: 18) }.width(min: 80, ideal: 120)
                TableColumn("Title", value: \.title) { t in Text(t.title).lineLimit(1) }
                TableColumn("Artist", value: \.artist) { t in Text(t.artist).lineLimit(1) }
                TableColumn("BPM", value: \.bpm) { t in Text(t.bpm > 0 ? String(format: "%.0f", t.bpm) : "").monospacedDigit() }.width(48)
                TableColumn("Key", value: \.key) { t in Text(t.key).foregroundStyle(HW.hot) }.width(44)
                TableColumn("Time", value: \.duration) { t in Text(t.duration > 0 ? clock2(t.duration, short: true) : "").monospacedDigit() }.width(56)
                TableColumn("Genre", value: \.genre) { t in Text(t.genre).lineLimit(1) }.width(min: 60, ideal: 110)
                TableColumn("Album", value: \.album) { t in Text(t.album).lineLimit(1) }.width(min: 60, ideal: 200)
                TableColumn("Year", value: \.year) { t in Text(t.year).monospacedDigit() }.width(48)
            } rows: {
                ForEach(list) { t in TableRow(t).draggable(t.url) }
            }
            .contextMenu(forSelectionType: URL.self) { sel in
                if let u = sel.first {
                    Button("Load on Deck A") { lib.load(u, deck: 0) }
                    Button("Load on Deck B") { lib.load(u, deck: 1) }
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([u]) }
                }
            } primaryAction: { sel in
                if let u = sel.first, lib.loadMode == .free { lib.loadToFree(u) }
            }
            .onChange(of: lib.selected) { _, new in
                guard let u = new, lib.loadMode == .alternate, !lib.byKnob else { lib.byKnob = false; return }
                lib.clicked(u)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { if lib.selected == u { lib.selected = nil } }
            }
            .scrollContentBackground(.hidden)
            .alternatingRowBackgrounds(.disabled)
            .font(HW.mono(11.5)).foregroundStyle(HW.ink).tint(HW.hot)
            .environment(\.defaultMinListRowHeight, 40)
            .hwDisplay(radius: 5)
        }
    }
}


// MARK: Automix panel (djay: "Automix", "Start Automix", "Up Next", the list with artwork, title, artist, time, key, BPM)

struct MAutomixPanel: View {
    @ObservedObject var am = AutoMix.shared
    @ObservedObject var lib = Library.shared
    @ObservedObject var e = DJEngine.shared
    var body: some View {
        let next = am.upNext
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(systemName: "infinity").foregroundStyle(HW.copper2)
                Text("Automix").font(.system(size: 13, weight: .semibold)).foregroundStyle(HW.copper2)
                Spacer()
                Button { am.panel = false } label: { Image(systemName: "xmark").font(.system(size: 10)).frame(width: 22, height: 22) }
                    .buttonStyle(.hit).foregroundStyle(M.dim).help("Hide the Automix panel")
            }
            .padding(.horizontal, 12).frame(height: 36)
            HStack(spacing: 6) {
                Button { am.toggle() } label: {
                    Label(am.on ? "Stop Automix" : "Start Automix", systemImage: am.on ? "stop.fill" : "play.fill")
                        .font(.system(size: 11, weight: .medium)).frame(maxWidth: .infinity).frame(height: 26)
                        .hwKey(lit: am.on ? HW.on : nil, ring: true)
                }.buttonStyle(.hit)
                if am.on {
                    Button { am.mixNow() } label: {
                        Image(systemName: "forward.end.fill").frame(width: 40, height: 26).hwKey()
                    }.buttonStyle(.hit).help("Next track: mix into the next song from the next bar")
                }
            }
            .padding(.horizontal, 12).padding(.bottom, 8)
            if am.on, let now = am.queue[safe: am.index] {
                Text("NOW PLAYING").font(HW.mono(9.5, .medium)).tracking(1.3).foregroundStyle(HW.ink2).padding(.horizontal, 12)
                MAutomixRow(u: now, big: false).opacity(0.8)
            }
            Text("UP NEXT").font(HW.mono(9.5, .medium)).tracking(1.3).foregroundStyle(HW.ink2).padding(.horizontal, 12).padding(.top, 6)
            if let first = next.first { MAutomixRow(u: first, big: true) }
            else { Text("Nothing in the list").font(.system(size: 12)).foregroundStyle(M.faint).padding(12) }
            Rectangle().fill(M.line).frame(height: 1).padding(.top, 4)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(next.dropFirst().prefix(300).enumerated()), id: \.offset) { _, u in
                        MAutomixRow(u: u, big: false)
                    }
                }
            }
        }
    }
}

struct MAutomixRow: View {
    let u: URL
    let big: Bool
    var body: some View {
        let t = Library.shared.track(u)
        Button {
            if AutoMix.shared.on { AutoMix.shared.playNext(u) } else { Library.shared.byKnob = true; Library.shared.selected = u }
        } label: {
            HStack(spacing: 8) {
                ArtView(url: u, size: big ? 44 : 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(t.title).font(.system(size: big ? 13 : 12, weight: big ? .semibold : .regular)).lineLimit(1)
                    Text(t.artist).font(.system(size: 11)).foregroundStyle(M.dim).lineLimit(1)
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(t.bpm > 0 ? String(format: "%.0f BPM", t.bpm) : "").font(.system(size: 11).monospacedDigit())
                    HStack(spacing: 6) {
                        Text(t.key).font(.system(size: 11)).foregroundStyle(HW.hot)
                        Text(t.duration > 0 ? clock2(t.duration, short: true) : "").font(.system(size: 11).monospacedDigit()).foregroundStyle(M.dim)
                    }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, big ? 8 : 5)
        }
        .buttonStyle(.hit)
        .help(AutoMix.shared.on ? "Click: this song comes next" : "Click: Automix starts from this song")
    }
}
