// NeuralMix.swift (v24, 13.12.2026): Neural Mix on the Mac, translated from the Android app's StemEq
// (src/effects/backends/builtin/stemeq.{h,cpp}): no neural network, light signal processing that runs anywhere.
// A short-time FFT (1024 points, hop 256, Hann windows, ~23 ms latency, always the same so the two decks stay aligned) with one
// real mask per bin, applied to both channels:
// - drums = what is short in time (harmonic / percussive separation: the median over 17 bins against the median of the bin over
//   the last 9 frames);
// - vocals = what is steady AND in the middle of the stereo image, 150 Hz - 7 kHz;
// - harmonies = the rest.
// The masks add up to 1: at unity the sound passes unchanged (delayed). A cut cross-fades in over ~0.2 s, the knobs are smoothed.
// The LOW / MID / HIGH bands stay in the isolator after this unit (Engine.swift); this unit carries only the three stem levels.
// Hosted as an in-process AUAudioUnit between the time-pitch unit and the EQ of each deck.
import AVFoundation
import Accelerate

final class StemDSP {
    static let size = 1024, hop = 256, bins = 513, history = 9, spread = 8
    // the levels (linear, 1 = untouched), written by the main thread
    var drums: Double = 1, vocals: Double = 1, harmonies: Double = 1
    // smoothed, inside the audio thread
    private var gD = 1.0, gV = 1.0, gH = 1.0, blend = 0.0
    private var sampleRate = 44100.0
    private var win = [Float](repeating: 0, count: size)
    private var inBuf = [[Float]](repeating: [Float](repeating: 0, count: size), count: 2)
    private var acc = [[Float]](repeating: [Float](repeating: 0, count: size), count: 2)
    private var ready = [[Float]](repeating: [Float](repeating: 0, count: hop), count: 2)
    private var fill = 0
    private var frame = [Float](repeating: 0, count: size)
    private var ev = [Float](repeating: 0, count: size / 2), od = [Float](repeating: 0, count: size / 2)
    private var re = [[Float]](repeating: [Float](repeating: 0, count: size / 2), count: 2)
    private var im = [[Float]](repeating: [Float](repeating: 0, count: size / 2), count: 2)
    private var oe = [Float](repeating: 0, count: size / 2), oo = [Float](repeating: 0, count: size / 2)
    private var mag = [Double](repeating: 0, count: bins)
    private var hist = [[Double]](repeating: [Double](repeating: 0, count: bins), count: history)
    private var histPos = 0
    private var vocalBand = [Double](repeating: 0, count: bins)
    private var mask = [Float](repeating: 1, count: bins)
    private var sorted = [Double](repeating: 0, count: 2 * spread + 2)
    private var scratch = [Double](repeating: 0, count: history)
    private let fwd: vDSP_DFT_Setup, inv: vDSP_DFT_Setup
    /// forward + inverse of vDSP's packed real DFT scale the signal; measured once at the start, so the round trip is exactly 1
    private var roundTrip: Float = 1
    /// the stem cut is audible (for /state)
    var active: Bool { blend > 0 }

    init() {
        fwd = vDSP_DFT_zrop_CreateSetup(nil, vDSP_Length(StemDSP.size), .FORWARD)!
        inv = vDSP_DFT_zrop_CreateSetup(fwd, vDSP_Length(StemDSP.size), .INVERSE)!
        for i in 0..<StemDSP.size { win[i] = Float(0.5 - 0.5 * cos(2 * Double.pi * Double(i) / Double(StemDSP.size))) }
        configure(sampleRate: 44100)
        // calibration: a known signal there and back
        for i in 0..<StemDSP.size { frame[i] = Float(sin(Double(i) * 0.37) + 0.3) }
        let x0 = frame[100]
        forward(0); inverse(0)
        roundTrip = abs(frame[100]) > 1e-9 ? x0 / frame[100] : 1
        for c in 0..<2 { for i in 0..<StemDSP.size / 2 { re[c][i] = 0; im[c][i] = 0 } }
    }

    func configure(sampleRate sr: Double) {
        sampleRate = sr > 0 ? sr : 44100
        for k in 0..<StemDSP.bins {
            let f = Double(k) * sampleRate / Double(StemDSP.size)
            vocalBand[k] = StemDSP.softStep(f, 150) * (1 - StemDSP.softStep(f, 7000))
        }
    }

    /// 0 below hz/sqrt(2), 1 above hz*sqrt(2): a raised cosine over one octave
    static func softStep(_ f: Double, _ hz: Double) -> Double {
        if f <= 0 { return 0 }
        let x = log2(f / hz) + 0.5
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        return 0.5 - 0.5 * cos(Double.pi * x)
    }

    func reset() {
        for c in 0..<2 {
            for i in 0..<StemDSP.size { inBuf[c][i] = 0; acc[c][i] = 0 }
            for i in 0..<StemDSP.hop { ready[c][i] = 0 }
        }
        for t in 0..<StemDSP.history { for k in 0..<StemDSP.bins { hist[t][k] = 0 } }
        fill = 0
    }

    /// deinterleaved channels in place (or out != in); mono uses channel 0 for both sides
    func process(_ l: UnsafeMutablePointer<Float>, _ r: UnsafeMutablePointer<Float>?, frames: Int) {
        let base = StemDSP.size - StemDSP.hop
        for i in 0..<frames {
            let a = l[i], b = r?[i] ?? a
            inBuf[0][base + fill] = a
            inBuf[1][base + fill] = b
            l[i] = ready[0][fill]
            r?[i] = ready[1][fill]
            fill += 1
            if fill == StemDSP.hop { processFrame(); fill = 0 }
        }
    }

    private func forward(_ c: Int) {
        for i in 0..<StemDSP.size / 2 { ev[i] = frame[2 * i]; od[i] = frame[2 * i + 1] }
        vDSP_DFT_Execute(fwd, ev, od, &re[c], &im[c])
    }
    private func inverse(_ c: Int) {
        vDSP_DFT_Execute(inv, re[c], im[c], &oe, &oo)
        for i in 0..<StemDSP.size / 2 { frame[2 * i] = oe[i] * roundTrip; frame[2 * i + 1] = oo[i] * roundTrip }
    }
    /// bin k of channel c as (re, im); vDSP packs the Nyquist bin into im[0]
    @inline(__always) private func bin(_ c: Int, _ k: Int) -> (Double, Double) {
        if k == 0 { return (Double(re[c][0]), 0) }
        if k == StemDSP.bins - 1 { return (Double(im[c][0]), 0) }
        return (Double(re[c][k]), Double(im[c][k]))
    }

    private func processFrame() {
        let sm = 0.5
        gD += sm * (drums - gD); gV += sm * (vocals - gV); gH += sm * (harmonies - gH)
        let cut = abs(drums - 1) > 1e-4 || abs(vocals - 1) > 1e-4 || abs(harmonies - 1) > 1e-4
        blend = cut ? min(1, blend + 0.035) : max(0, blend - 0.035)
        for c in 0..<2 {
            for i in 0..<StemDSP.size { frame[i] = inBuf[c][i] * win[i] }
            forward(c)
        }
        let bins = StemDSP.bins
        if cut || blend > 0 {
            for k in 0..<bins {
                let (lr, li) = bin(0, k), (rr, ri) = bin(1, k)
                let m = 0.5 * ((lr * lr + li * li).squareRoot() + (rr * rr + ri * ri).squareRoot())
                mag[k] = m; hist[histPos][k] = m
            }
            histPos = (histPos + 1) % StemDSP.history
        }
        if blend <= 0 {
            for k in 0..<bins { mask[k] = 1 }
        } else {
            let sp = StemDSP.spread, hn = StemDSP.history
            for k in 0..<bins {
                // the percussive median: the bins k-8 ... k+8 that exist
                let lo = max(0, k - sp), hi = min(bins - 1, k + sp)
                var n = 0
                for j in lo...hi {
                    let v = mag[j]
                    var p = n
                    while p > 0 && sorted[p - 1] > v { sorted[p] = sorted[p - 1]; p -= 1 }
                    sorted[p] = v; n += 1
                }
                let percussive = sorted[n / 2]
                // steady in time: the median of this bin over the last 9 frames
                for t in 0..<hn {
                    let v = hist[t][k]
                    var j = t
                    while j > 0 && scratch[j - 1] > v { scratch[j] = scratch[j - 1]; j -= 1 }
                    scratch[j] = v
                }
                let harmonic = scratch[hn / 2]
                let p2 = percussive * percussive
                let dr = p2 / (p2 + harmonic * harmonic + 1e-12)
                var vo = 0.0
                if vocalBand[k] > 0 {
                    let (a, b) = bin(0, k), (c2, d) = bin(1, k)
                    let ll = a * a + b * b, rr = c2 * c2 + d * d, lr = a * c2 + b * d
                    var centre = min(1, max(0, 2 * lr / (ll + rr + 1e-12)))
                    centre *= centre; centre *= centre
                    vo = (1 - dr) * centre * vocalBand[k]
                }
                let ha = max(0, 1 - dr - vo)
                let stems = gD * dr + gV * vo + gH * ha
                mask[k] = Float(blend * stems + (1 - blend))
            }
        }
        let norm: Float = 1.0 / 1.5      // Hann analysis x Hann synthesis at 75 % overlap
        let half = StemDSP.size / 2
        for c in 0..<2 {
            re[c][0] *= mask[0]; im[c][0] *= mask[bins - 1]
            for k in 1..<half { re[c][k] *= mask[k]; im[c][k] *= mask[k] }
            inverse(c)
            for i in 0..<StemDSP.size { acc[c][i] += frame[i] * win[i] * norm }
            for i in 0..<StemDSP.hop { ready[c][i] = acc[c][i] }
            for i in 0..<(StemDSP.size - StemDSP.hop) { acc[c][i] = acc[c][i + StemDSP.hop]; inBuf[c][i] = inBuf[c][i + StemDSP.hop] }
            for i in (StemDSP.size - StemDSP.hop)..<StemDSP.size { acc[c][i] = 0 }
        }
    }
}

/// the audio unit around StemDSP: one input, one output, the same format on both, processed in place
final class StemAU: AUAudioUnit {
    static let desc = AudioComponentDescription(componentType: kAudioUnitType_Effect, componentSubType: 0x646D_7374 /* dmst */,
                                                componentManufacturer: 0x446A_4D6E /* DjMn */, componentFlags: 0, componentFlagsMask: 0)
    static var registered = false
    static func register() {
        guard !registered else { return }
        AUAudioUnit.registerSubclass(StemAU.self, as: desc, name: "DJ Mantra: Neural Mix", version: 1)
        registered = true
    }

    let dsp = StemDSP()
    private let holder = Holder()
    private var inBus: AUAudioUnitBus
    private var outBus: AUAudioUnitBus
    private var ins: AUAudioUnitBusArray!
    private var outs: AUAudioUnitBusArray!

    final class Holder { var buf: AVAudioPCMBuffer? }

    override init(componentDescription: AudioComponentDescription, options: AudioComponentInstantiationOptions = []) throws {
        let f = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        inBus = try AUAudioUnitBus(format: f)
        outBus = try AUAudioUnitBus(format: f)
        try super.init(componentDescription: componentDescription, options: options)
        ins = AUAudioUnitBusArray(audioUnit: self, busType: .input, busses: [inBus])
        outs = AUAudioUnitBusArray(audioUnit: self, busType: .output, busses: [outBus])
        maximumFramesToRender = 4096
    }
    override var inputBusses: AUAudioUnitBusArray { ins }
    override var outputBusses: AUAudioUnitBusArray { outs }
    override var canProcessInPlace: Bool { true }
    override var latency: TimeInterval { Double(StemDSP.size) / max(1, inBus.format.sampleRate) }

    override func allocateRenderResources() throws {
        try super.allocateRenderResources()
        holder.buf = AVAudioPCMBuffer(pcmFormat: inBus.format, frameCapacity: maximumFramesToRender)
        dsp.configure(sampleRate: inBus.format.sampleRate)
        dsp.reset()
    }
    override func deallocateRenderResources() { holder.buf = nil; super.deallocateRenderResources() }

    override var internalRenderBlock: AUInternalRenderBlock {
        let dsp = self.dsp, holder = self.holder
        return { _, timestamp, frameCount, _, outputData, _, pullInputBlock in
            guard let pull = pullInputBlock, let buf = holder.buf else { return kAudioUnitErr_NoConnection }
            if frameCount > buf.frameCapacity { return kAudioUnitErr_TooManyFramesToProcess }
            buf.frameLength = frameCount
            let inList = UnsafeMutableAudioBufferListPointer(buf.mutableAudioBufferList)
            for i in 0..<inList.count { inList[i].mDataByteSize = frameCount * 4 }
            var flags = AudioUnitRenderActionFlags()
            let st = pull(&flags, timestamp, frameCount, 0, buf.mutableAudioBufferList)
            if st != noErr { return st }
            let out = UnsafeMutableAudioBufferListPointer(outputData)
            for i in 0..<min(out.count, inList.count) {
                if out[i].mData == nil { out[i].mData = inList[i].mData }
                else if out[i].mData != inList[i].mData, let s = inList[i].mData, let d = out[i].mData { memcpy(d, s, Int(frameCount) * 4) }
                out[i].mDataByteSize = frameCount * 4
            }
            guard out.count > 0, let l = out[0].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            let r: UnsafeMutablePointer<Float>? = out.count > 1 ? out[1].mData?.assumingMemoryBound(to: Float.self) : nil
            dsp.process(l, r, frames: Int(frameCount))
            return noErr
        }
    }
}

extension Deck {
    /// a stem knob 0...1 (the top = untouched) to the linear level: (v)^1.5, the curve of the EQ's cut (-9 dB at the middle, 0 = out)
    static func stemGain(_ v: Double) -> Double { v <= 0.005 ? 0 : pow(v, 1.5) }
    func applyStems() {
        guard let u = stemUnit?.auAudioUnit as? StemAU else { return }
        u.dsp.vocals = Deck.stemGain(vocals); u.dsp.harmonies = Deck.stemGain(harmonies); u.dsp.drums = Deck.stemGain(drums)
    }
    /// Neural Mix Solo: only this stem is heard; again = all back
    func soloStem(_ name: String) {
        let now = (vocals, harmonies, drums)
        let want: (Double, Double, Double)
        switch name {
        case "vocals": want = (1, 0, 0)
        case "harmonies": want = (0, 1, 0)
        case "drums": want = (0, 0, 1)
        case "instrumental": want = (0, 1, 1)       // djay "Neural Mix Solo Exclusive (2ch: Instrumental)": everything but the vocals
        case "acapella": want = (1, 0, 0)           // "(2ch: Acappella)": the vocals alone
        default: want = (1, 1, 1)
        }
        if now == want { vocals = 1; harmonies = 1; drums = 1 } else { vocals = want.0; harmonies = want.1; drums = want.2 }
        solo = (vocals, harmonies, drums) == (1, 1, 1) ? "" : name
    }
    var stemActive: Bool { (stemUnit?.auAudioUnit as? StemAU)?.dsp.active ?? false }
}

enum KnobStem {
    static func text(_ v: Double) -> String {
        if v <= 0.005 { return "OUT" }
        return String(format: "%.0f dB", 30 * log10(v))
    }
}
