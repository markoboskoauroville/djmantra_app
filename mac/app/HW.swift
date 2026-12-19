// HW.swift: the Mantra Production HARDWARE template for the Mac skin (v27, 19.12.2026). Marko approved the picture
// MANTRA_PRODUCTION_DESIGN_GUIDE/examples/dj-mantra-after.html ("Design is good, publish."): the app is ONE device seen from
// above, a charcoal body carrying plates 4 px apart; every function is a physical control; copper is printed, colour only where
// something is lit; anything that changes by itself sits behind black glass. Tokens taken unchanged from kit/hardware.css.
import SwiftUI

enum HW {
    static let room = Color(hex: 0x0E0D0C), device = Color(hex: 0x1D1C1B), panel = Color(hex: 0x262523), panel2 = Color(hex: 0x202020)
    static let strip = Color(hex: 0x181818), edge = Color(hex: 0x111111), cap1 = Color(hex: 0x3B3B3B), cap2 = Color(hex: 0x121212)
    static let copper = Color(hex: 0xBEA387), copper2 = Color(hex: 0xD9B48C), hot = Color(hex: 0xF0C890)
    static let ink = Color(hex: 0xCFC6BC), ink2 = Color(hex: 0x8D857B), ink3 = Color(hex: 0x5B5650)
    static let amber = Color(hex: 0xFDB45F), red = Color(hex: 0xF0604D), yellow = Color(hex: 0xF4CD74), blue = Color(hex: 0x6FB6FF), on = Color(hex: 0x33D17A)
    static let slot = Color(hex: 0x0A0A0A), slotEdge = Color(hex: 0x2E2C2A)
    static func mono(_ s: CGFloat, _ w: Font.Weight = .regular) -> Font { .system(size: s, weight: w, design: .monospaced) }
    static func label(_ s: CGFloat = 10, _ w: Font.Weight = .regular) -> Font { .system(size: s, weight: w) }
    /// the Mac skin draws the hardware controls; the Android skin keeps its own look
    static var isMac: Bool { Look.shared.kind == .mac }
}

// MARK: plates, glass, keys

/// a plate screwed to the device: panel colour, 1 px black edge, a faint light line on its top edge
struct HWPanel: ViewModifier {
    var low = false
    var radius: CGFloat = 8
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: radius).fill(low ? HW.panel2 : HW.panel))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(HW.edge, lineWidth: 1))
            .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.045)).frame(height: 1).padding(.horizontal, radius) }
    }
}

/// a black glass window set into the panel: everything on it is light
struct HWDisplay: ViewModifier {
    var radius: CGFloat = 6
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: radius).fill(LinearGradient(colors: [Color(hex: 0x090908), Color(hex: 0x11100F)], startPoint: .top, endPoint: .bottom)))
            .clipShape(RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(Color.black.opacity(0.9), lineWidth: 2).blur(radius: 1.5).clipShape(RoundedRectangle(cornerRadius: radius)))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(Color(hex: 0x050505), lineWidth: 1))
    }
}

/// a small dark key with a printed word; ring = a copper line round it; lit = it glows in its colour (cue red, play green)
struct HWKey: ViewModifier {
    var lit: Color? = nil
    var ring = false
    var radius: CGFloat = 5
    func body(content: Content) -> some View {
        content
            .foregroundStyle(lit ?? HW.ink)
            .background(
                RoundedRectangle(cornerRadius: radius)
                    .fill(LinearGradient(colors: [Color(hex: 0x2A2928), Color(hex: 0x161616)], startPoint: .top, endPoint: .bottom))
                    .shadow(color: Color.black.opacity(0.5), radius: 2, y: 2)
            )
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(Color(hex: 0x0A0A0A), lineWidth: 1))
            .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1).padding(.horizontal, radius).padding(.top, 1) }
            .overlay {
                if let c = lit {
                    RoundedRectangle(cornerRadius: radius).inset(by: 1).stroke(c, lineWidth: 2)
                        .shadow(color: c.opacity(0.45), radius: 7)
                        .background(RoundedRectangle(cornerRadius: radius).fill(c.opacity(0.10)))
                } else if ring {
                    RoundedRectangle(cornerRadius: radius).inset(by: 1).stroke(HW.copper, lineWidth: 1.5)
                }
            }
    }
}

extension View {
    func hwPanel(low: Bool = false, radius: CGFloat = 8) -> some View { modifier(HWPanel(low: low, radius: radius)) }
    func hwDisplay(radius: CGFloat = 6) -> some View { modifier(HWDisplay(radius: radius)) }
    func hwKey(lit: Color? = nil, ring: Bool = false, radius: CGFloat = 5) -> some View { modifier(HWKey(lit: lit, ring: ring, radius: radius)) }
    /// a printed word under a control: 10 px, quiet
    func hwLabel() -> some View { font(HW.label(10)).foregroundStyle(HW.ink2) }
}

/// a small light: dark when off, its colour with a glow when on
struct HWLed: View {
    let on: Bool
    var colour = HW.on
    var body: some View {
        Circle().fill(on ? colour : Color(hex: 0x3A3836)).frame(width: 7, height: 7)
            .shadow(color: on ? colour : .clear, radius: on ? 4 : 0)
    }
}

/// a pad of dark rubber; lit = a soft light from inside in its own colour, dim (Marko: "a little bit dim"); strong = the one that plays
struct HWPadFace: View {
    var lit: Color? = nil
    var strong = false
    var level: Double = 1
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7).fill(LinearGradient(colors: [Color(hex: 0x2B2A29), Color(hex: 0x1A1918)], startPoint: .top, endPoint: .bottom))
            if let c = lit, level > 0 {
                let k = (strong ? 1.0 : 0.72) * level
                RoundedRectangle(cornerRadius: 7).fill(Color.black)
                    .overlay(RoundedRectangle(cornerRadius: 7).fill(RadialGradient(colors: [c.opacity(0.74 * k), c.opacity(0.58 * k), c.opacity(0.38 * k), c.opacity(0.22 * k)],
                                                                                   center: UnitPoint(x: 0.5, y: 0.46), startRadius: 0, endRadius: 70)))
                    .opacity(min(1, level * 1.6))
                RoundedRectangle(cornerRadius: 7).inset(by: 0.5).stroke(Color.white.opacity(strong ? 0.28 : 0.14), lineWidth: 1)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(hex: 0x0C0C0C), lineWidth: 1))
        .shadow(color: lit.map { $0.opacity(strong ? 0.35 : 0.2) } ?? Color.black.opacity(0.5), radius: lit == nil ? 2 : (strong ? 8 : 6), y: lit == nil ? 2 : 0)
    }
}

/// the words on a pad: lit pads print in warm white, unlit in the quiet ink
enum HWPadInk {
    static func top(_ lit: Bool) -> Color { lit ? Color(red: 1, green: 0.965, blue: 0.91).opacity(0.86) : HW.ink2 }
    static func num(_ lit: Bool) -> Color { lit ? Color(red: 1, green: 0.965, blue: 0.91).opacity(0.86) : HW.ink }
}

// MARK: the turning and sliding controls (Canvas, no web view)

/// a knob seen from above: printed dotted copper ring, a dark cap with one light edge, a lit copper line that turns -135...+135
struct HWKnobFace: View {
    let value: Double
    let size: CGFloat
    var altDot: Double? = nil
    var body: some View {
        let cap = size * 0.72
        ZStack {
            Canvas { ctx, s in
                let c = CGPoint(x: s.width / 2, y: s.height / 2), r = s.width / 2 - 1.2
                for k in 0...10 {
                    let a = (-135 + 27 * Double(k) - 90) * .pi / 180
                    let p = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - 0.9, y: p.y - 0.9, width: 1.8, height: 1.8)), with: .color(HW.copper))
                }
            }
            Circle().fill(RadialGradient(colors: [HW.cap1, Color(hex: 0x0D0D0D)], center: UnitPoint(x: 0.5, y: 0.36), startRadius: 0, endRadius: cap * 0.6))
                .frame(width: cap, height: cap)
                .overlay(Circle().stroke(HW.copper, lineWidth: 1.5))
                .overlay(Circle().inset(by: -1.5).stroke(Color(hex: 0x0A0A0A), lineWidth: 1))
                .shadow(color: Color.black.opacity(0.6), radius: cap * 0.12, y: cap * 0.08)
            Rectangle().fill(HW.hot).frame(width: 2, height: cap * 0.34).offset(y: -cap * 0.28).rotationEffect(.degrees(-135 + 270 * value))
            if let a = altDot {
                Circle().fill(HW.amber).frame(width: 4, height: 4).offset(y: -size / 2 + 2).rotationEffect(.degrees(-135 + 270 * a))
            }
        }
        .frame(width: size, height: size)
    }
}

/// tick marks beside a fader or the crossfader: they run the whole length, never interrupted, at half strength
struct HWTicks: View {
    var vertical = true
    var count = 11
    var body: some View {
        Canvas { ctx, s in
            for k in 0..<count {
                let f = CGFloat(k) / CGFloat(count - 1)
                let r = vertical ? CGRect(x: 0, y: f * (s.height - 1), width: s.width, height: 1)
                                 : CGRect(x: f * (s.width - 1), y: 0, width: 1, height: s.height)
                ctx.fill(Path(r), with: .color(HW.copper))
            }
        }
        .opacity(0.5)
        .allowsHitTesting(false)
    }
}

/// the slot a fader cap rides in
struct HWSlot: View {
    var body: some View {
        Capsule().fill(HW.slot).overlay(Capsule().stroke(HW.slotEdge, lineWidth: 1))
    }
}

/// a fader or crossfader cap: dark gradient, one light edge, a short shadow, the lit copper line across
struct HWCap: View {
    var vertical = true      // true: a fader cap (line across), false: a crossfader cap (line along)
    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(LinearGradient(colors: [HW.cap1, HW.cap2], startPoint: vertical ? .top : .leading, endPoint: vertical ? .bottom : .trailing))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(hex: 0x0A0A0A), lineWidth: 1))
            .overlay(alignment: vertical ? .top : .leading) {
                if vertical { Rectangle().fill(Color.white.opacity(0.16)).frame(height: 1).padding(.horizontal, 3).padding(.top, 1) }
                else { Rectangle().fill(Color.white.opacity(0.16)).frame(width: 1).padding(.vertical, 3).padding(.leading, 1) }
            }
            .overlay {
                if vertical { Rectangle().fill(HW.hot).frame(height: 2).padding(.horizontal, -3) }
                else { Rectangle().fill(HW.hot).frame(width: 2).padding(.vertical, -3) }
            }
            .shadow(color: Color.black.opacity(0.6), radius: 2.5, y: 3)
    }
}

/// a vertical fader drawn as hardware: ticks left and right, the slot, the cap; pos 0 = top, 1 = bottom
struct HWVFaderFace: View {
    let pos: Double
    var cap: CGFloat = 16
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack(alignment: .top) {
                HStack(spacing: 0) {
                    HWTicks().frame(width: w * 0.24)
                    Spacer(minLength: 0)
                    HWTicks().frame(width: w * 0.24)
                }
                .padding(.vertical, cap / 2)
                HWSlot().frame(width: 6).padding(.vertical, 3).frame(maxWidth: .infinity)
                HWCap(vertical: true).frame(width: w * 0.5, height: cap).offset(y: CGFloat(pos) * (h - cap))
            }
        }
    }
}

/// the jog wheel: ribbed rim, copper line, platter with a copper ring, a hub of fine ticks that turns with the record
struct HWJogFace: View {
    let angle: Double
    var lit = false
    var body: some View {
        Canvas { ctx, s in
            let d = min(s.width, s.height), c = CGPoint(x: s.width / 2, y: s.height / 2), R = d / 2 - 3
            func ring(_ r: CGFloat) -> CGRect { CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r) }
            // the rim: fine ribs
            ctx.fill(Path(ellipseIn: ring(R)), with: .color(Color(hex: 0x0E0E0E)))
            var ribs = Path()
            for k in 0..<180 {
                let a = Double(k) * 2 * .pi / 180
                ribs.move(to: CGPoint(x: c.x + R * 0.9 * cos(a), y: c.y + R * 0.9 * sin(a)))
                ribs.addLine(to: CGPoint(x: c.x + R * cos(a), y: c.y + R * sin(a)))
            }
            ctx.stroke(ribs, with: .color(Color(hex: 0x1F1F1F)), lineWidth: 1)
            ctx.stroke(Path(ellipseIn: ring(R + 1)), with: .color(lit ? HW.hot : HW.copper), lineWidth: 2)
            ctx.stroke(Path(ellipseIn: ring(R + 2.5)), with: .color(Color(hex: 0x0A0A0A)), lineWidth: 1)
            // the platter and its copper ring
            let P = R * 0.86
            ctx.fill(Path(ellipseIn: ring(P)), with: .radialGradient(Gradient(colors: [Color(hex: 0x1E1E1E), Color(hex: 0x0F0F0F)]), center: c, startRadius: 0, endRadius: P))
            ctx.stroke(Path(ellipseIn: ring(P)), with: .color(Color(hex: 0x050505)), lineWidth: 1)
            ctx.stroke(Path(ellipseIn: ring(P * 0.92)), with: .color(HW.copper), lineWidth: 1.2)
            // the hub of ticks, turning
            let r0 = R * 0.31, r1 = R * 0.45, turn = angle * .pi / 180
            var ticks = Path()
            for k in 0..<72 {
                let a = turn + Double(k) * 2 * .pi / 72
                ticks.move(to: CGPoint(x: c.x + r0 * cos(a), y: c.y + r0 * sin(a)))
                ticks.addLine(to: CGPoint(x: c.x + r1 * cos(a), y: c.y + r1 * sin(a)))
            }
            ctx.stroke(ticks, with: .color(HW.copper.opacity(0.8)), lineWidth: 0.8)
            let m = turn - .pi / 2
            var mark = Path()
            mark.move(to: CGPoint(x: c.x + R * 0.26 * cos(m), y: c.y + R * 0.26 * sin(m)))
            mark.addLine(to: CGPoint(x: c.x + R * 0.58 * cos(m), y: c.y + R * 0.58 * sin(m)))
            ctx.stroke(mark, with: .color(HW.hot), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            // the centre cap
            let C = R * 0.15
            ctx.fill(Path(ellipseIn: ring(C)), with: .radialGradient(Gradient(colors: [Color(hex: 0x2C2C2C), Color(hex: 0x0B0B0B)]), center: CGPoint(x: c.x, y: c.y - C * 0.3), startRadius: 0, endRadius: C))
            ctx.stroke(Path(ellipseIn: ring(C)), with: .color(HW.copper2), lineWidth: 1.4)
        }
        .shadow(color: lit ? HW.amber.opacity(0.28) : Color.black.opacity(0.65), radius: lit ? 10 : 8, y: lit ? 0 : 6)
    }
}

/// two or more keys side by side in a dark well, the chosen one lit in copper (Mac | Android)
struct HWSeg<T: Hashable>: View {
    @Binding var value: T
    let items: [(T, String)]
    var body: some View {
        HStack(spacing: 2) {
            ForEach(items.indices, id: \.self) { i in
                let on = items[i].0 == value
                Button { value = items[i].0 } label: {
                    Text(items[i].1).font(HW.label(11, .medium)).padding(.horizontal, 10).frame(height: 20)
                        .foregroundStyle(on ? HW.hot : HW.ink2)
                        .background(RoundedRectangle(cornerRadius: 5).fill(on ? AnyShapeStyle(LinearGradient(colors: [Color(hex: 0x34322F), Color(hex: 0x1C1B1A)], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(Color.clear)))
                        .overlay(alignment: .bottom) { if on { Rectangle().fill(HW.hot).frame(height: 2).padding(.horizontal, 2) } }
                }.buttonStyle(.hit)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x0C0C0C)))
    }
}
