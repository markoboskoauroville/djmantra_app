// Api.swift: the API door of DJ Mantra for Mac (Marko, 11.12.2026: "make API door for API Python controlling of every aspect of my
// app very easily with AI outside externally"). A small HTTP server on 127.0.0.1 (loopback only, port 8851, the next free one when
// it is taken; the chosen port is written to ~/.mantra/djmantra_api.json). JSON in, JSON out. Client: tools/djmantra_api.py.
// Safety: loopback only; a request with an Origin header (any web page) or a foreign Host header is refused, so a website cannot
// drive the app through the browser.
import AppKit
import Network

final class Api {
    static let shared = Api()
    private var listener: NWListener?
    private(set) var port: UInt16 = 8851
    private let q = DispatchQueue(label: "djmantra.api")

    func start(_ p: UInt16 = 8851) {
        port = p
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: p)!)
        guard let l = try? NWListener(using: params) else { if p < 8870 { start(p + 1) }; return }
        l.stateUpdateHandler = { [weak self] st in
            switch st {
            case .ready:
                let dir = NSString(string: "~/.mantra").expandingTildeInPath
                try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
                try? "{\"port\": \(p), \"pid\": \(ProcessInfo.processInfo.processIdentifier)}".write(toFile: dir + "/djmantra_api.json", atomically: true, encoding: .utf8)
            case .failed:
                l.cancel()
                if p < 8870 { self?.start(p + 1) }
            default: break
            }
        }
        l.newConnectionHandler = { [weak self] c in self?.serve(c) }
        l.start(queue: q)
        listener = l
    }

    // MARK: HTTP

    private func serve(_ c: NWConnection) {
        c.start(queue: q)
        read(c, Data())
    }

    private func read(_ c: NWConnection, _ have: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, err in
            guard let self = self else { return }
            var buf = have
            if let d = data { buf.append(d) }
            if let r = self.parse(buf) {
                DispatchQueue.main.async {
                    let (code, ctype, body) = self.route(r)
                    var head = "HTTP/1.1 \(code) \(code == 200 ? "OK" : "Error")\r\nContent-Type: \(ctype)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
                    head += ""
                    var out = Data(head.utf8); out.append(body)
                    c.send(content: out, completion: .contentProcessed { _ in c.cancel() })
                }
            } else if err != nil || done || buf.count > (8 << 20) { c.cancel() }
            else { self.read(c, buf) }
        }
    }

    struct Req { var method: String; var path: String; var query: [String: String]; var headers: [String: String]; var body: [String: Any] }

    private func parse(_ d: Data) -> Req? {
        guard let split = d.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let head = String(decoding: d[..<split.lowerBound], as: UTF8.self)
        let lines = head.components(separatedBy: "\r\n")
        let first = lines[0].split(separator: " ").map(String.init)
        guard first.count >= 2 else { return nil }
        var h: [String: String] = [:]
        for l in lines.dropFirst() { if let i = l.firstIndex(of: ":") { h[l[..<i].lowercased()] = l[l.index(after: i)...].trimmingCharacters(in: .whitespaces) } }
        let need = Int(h["content-length"] ?? "0") ?? 0
        let body = d[split.upperBound...]
        if body.count < need { return nil }
        var obj: [String: Any] = [:]
        if need > 0, let j = try? JSONSerialization.jsonObject(with: body.prefix(need)) as? [String: Any] { obj = j }
        let comps = URLComponents(string: first[1])
        var qs: [String: String] = [:]
        for i in comps?.queryItems ?? [] { qs[i.name] = i.value ?? "" }
        return Req(method: first[0].uppercased(), path: comps?.path ?? first[1], query: qs, headers: h, body: obj)
    }

    private func json(_ o: Any, _ code: Int = 200) -> (Int, String, Data) {
        (code, "application/json", (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .prettyPrinted])) ?? Data("{}".utf8))
    }
    private func fail(_ m: String, _ code: Int = 400) -> (Int, String, Data) { json(["ok": false, "error": m], code) }

    // MARK: routes

    private func route(_ r: Req) -> (Int, String, Data) {
        if r.headers["origin"] != nil { return fail("browser requests are refused", 403) }
        let host = (r.headers["host"] ?? "").split(separator: ":").first.map(String.init) ?? ""
        if host != "127.0.0.1" && host != "localhost" { return fail("bad host", 403) }
        let p = r.path.split(separator: "/").map(String.init)
        let en = DJEngine.shared, lib = Library.shared
        func deckAt(_ s: String?) -> Deck? { s.flatMap { Int($0) }.flatMap { $0 >= 0 && $0 < 2 ? en.decks[$0] : nil } }

        switch (r.method, p.first ?? "") {
        case ("GET", ""), ("GET", "help"): return json(Api.help)
        case ("GET", "state"): return json(state())
        case ("GET", "actions"): return json(["actions": actionNames()])
        case ("GET", "screenshot"): return screenshot()
        case ("GET", "analysis"):
            guard let path = r.query["path"] else { return fail("path=") }
            let u = URL(fileURLWithPath: path)
            guard let k = lib.analysis(u) else { return json(["analysed": false]) }
            let dj = DjayLibrary.shared.find(u)
            var out: [String: Any] = ["analysed": true, "bpm": k.bpm, "offset": k.offset]
            out["key"] = k.key ?? "" as Any
            if let dj = dj { var o: [String: Any] = ["bpm": dj.bpm]; o["key"] = dj.key ?? ""; out["djay"] = o }
            var secs: [[String: Any]] = []
            for x in k.sections { var o: [String: Any] = ["start": x.start, "name": x.name]; o["key"] = x.key ?? ""; secs.append(o) }
            out["sections"] = secs
            return json(out)
        case ("GET", "deck"):
            guard let d = deckAt(p.dropFirst().first) else { return fail("deck 0 or 1") }
            return json(deckState(d))
        case ("POST", "deck"):
            guard let d = deckAt(p.dropFirst().first), p.count >= 3 else { return fail("POST /deck/{0|1}/{verb}") }
            return deckVerb(d, p[2], r.body)
        case ("POST", "do"):
            // {"action": "play", "deck": 0}  any action name of /actions
            guard let a = r.body["action"] as? String else { return fail("action") }
            let t = r.body["deck"].map { "\($0)" } ?? "m"
            return json(["ok": Shortcuts.run(a, target: t, rollHold: r.body["hold"] as? Double ?? 1)])
        case ("POST", "key"):
            // press a shortcut as djay's Default set names it: {"key": "1", "mods": ""}  mods: s shift, c control, a option, m command
            let k = String((r.body["mods"] as? String ?? "").sorted()) + "|" + (r.body["key"] as? String ?? "")
            guard let row = Shortcuts.byDeck[k] else { return fail("no shortcut " + k) }
            return json(["ok": Shortcuts.run(row.act, target: row.target), "action": row.act, "target": row.target])
        case ("POST", "mixer"):
            var done: [String] = []
            if let v = num(r.body["crossfader"]) { en.jump(to: clamp(v)); done.append("crossfader") }
            if let v = num(r.body["master"]) { en.master = clamp(v); done.append("master") }
            if let c = r.body["curve"] as? String, let i = DJEngine.curveNames.firstIndex(of: c.uppercased()) { en.xCurve = i; done.append("curve") }
            if let t = num(r.body["transition"]) { en.transition(to: clamp(t), seconds: num(r.body["seconds"]) ?? 4); done.append("transition") }
            if let o = r.body["output"] as? String {
                guard let used = AudioOut.use(o) else { return fail("no such output device; devices: " + AudioOut.devices().map { $0.name }.joined(separator: ", ")) }
                return json(["ok": true, "set": done, "output": used])
            }
            return json(["ok": true, "set": done])
        case ("POST", "library"):
            return library(p.dropFirst().first ?? "", r.body)
        case ("POST", "midi"):
            // feed controller messages as if they came from the Mix Ultra: {"messages": [[0x91, 0x07, 0x7F], ...]}
            let msgs = r.body["messages"] as? [[Any]] ?? []
            for m in msgs {
                let b = m.compactMap { ($0 as? NSNumber)?.intValue }
                if b.count == 3 { Midi.shared.handle(b[0], b[1], b[2]) }
            }
            if r.body["refresh"] as? Bool == true { Midi.shared.refresh(force: true) }
            return json(["ok": true, "fed": msgs.count])
        case ("GET", "midi"):
            let m = Midi.shared
            var lights: [[Bool]] = []
            for i in 0..<2 { lights.append(m.padLights(i)) }
            return json(["connected": m.connected, "hercules": m.herculesConnected, "modes": m.mode, "beatLights": m.beatLights,
                         "padLights": lights, "in": m.inLog.suffix(40).map { $0 }, "out": m.outLog.suffix(120).map { $0 },
                         "ghosts": m.ghosts])
        case ("POST", "automix"):
            switch p.dropFirst().first ?? "" {
            case "start": if !AutoMix.shared.on { AutoMix.shared.start() }
            case "stop": if AutoMix.shared.on { AutoMix.shared.stop() }
            case "next": AutoMix.shared.mixNow()
            case "panel": AutoMix.shared.panel = r.body["show"] as? Bool ?? !AutoMix.shared.panel
            default: return fail("start or stop")
            }
            return json(["ok": true, "automix": AutoMix.shared.on, "upNext": AutoMix.shared.upNext.prefix(5).map(\.path), "panel": AutoMix.shared.panel])
        default: return fail("unknown route: GET / for the list", 404)
        }
    }

    private func num(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
    private func clamp(_ v: Double) -> Double { max(0, min(1, v)) }

    private func deckVerb(_ d: Deck, _ verb: String, _ b: [String: Any]) -> (Int, String, Data) {
        switch verb {
        case "load":
            guard let path = b["path"] as? String, FileManager.default.fileExists(atPath: path) else { return fail("path of an existing file") }
            Library.shared.load(URL(fileURLWithPath: path), deck: d.id)
            if b["play"] as? Bool == true { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { d.play() } }
        case "play": d.play()
        case "bpmhalf": d.bpmHalf()
        case "bpmdouble": d.bpmDouble()
        case "downbeatleft": d.shiftDownbeat(-1)
        case "downbeatright": d.shiftDownbeat(1)
        case "resetsections": d.resetSections()
        case "phrasesync": d.phraseSync()
        case "matchkeytoggle": d.matchKeyToggle()
        case "eject": d.eject()
        case "loadnext": Library.shared.loadNeighbour(d.id, 1)
        case "loadprevious": Library.shared.loadNeighbour(d.id, -1)
        case "pause": d.pause()
        case "toggle": d.togglePlay()
        case "pads":
            // {"mode": "slice" | "sections", "beats": 1, "repeat": true, "press": 3}
            if let m = b["mode"] as? String, let i = ["sections", "slice", "cues", "roll"].firstIndex(of: m) { d.setPadMode(i) }
            if let x = num(b["repeatLen"]) { d.sliceRepeatLen = x }
            if let x = num(b["beats"]) { d.setSliceBeats(x) }
            if let r = b["repeat"] as? Bool, r != d.sliceRepeat { d.toggleSliceRepeat() }
            if let i = (b["press"] as? NSNumber)?.intValue { d.padPress(i, shift: b["shift"] as? Bool ?? false) }
            if b["release"] as? Bool == true { d.padRelease() }
        case "seek":
            guard let t = num(b["time"]) else { return fail("time (seconds)") }
            d.seek(to: max(0, t))
        case "section":
            guard let i = (b["index"] as? NSNumber)?.intValue, i >= 0, i < d.sections.count else { return fail("index of a section") }
            d.seek(to: d.sections[i].start)
        case "set":
            var done: [String] = [], bad: [String] = []
            for (k, v) in b {
                switch k {
                case "volume": if let x = num(v) { d.volume = clamp(x); done.append(k) }
                case "gain": if let x = num(v) { d.gain = clamp(x); done.append(k) }
                case "low": if let x = num(v) { d.low = clamp(x); done.append(k) }
                case "mid": if let x = num(v) { d.mid = clamp(x); done.append(k) }
                case "high": if let x = num(v) { d.high = clamp(x); done.append(k) }
                case "filter": if let x = num(v) { d.filter = clamp(x); done.append(k) }
                case "vocals": if let x = num(v) { d.vocals = clamp(x); done.append(k) }
                case "harmonies": if let x = num(v) { d.harmonies = clamp(x); done.append(k) }
                case "drums": if let x = num(v) { d.drums = clamp(x); done.append(k) }
                case "neural": if let x = v as? Bool { d.neural = x; done.append(k) }
                case "solo": if let x = v as? String { d.soloStem(x); done.append(k) }
                case "pitch": if let x = num(v) { d.pitch = max(-d.range, min(d.range, x)); d.synced = false; done.append(k) }
                case "range": if let x = num(v), [8, 16, 50].contains(Int(x)) { d.range = x; done.append(k) }
                case "keyLock": if let x = v as? Bool { d.keyLock = x; done.append(k) }
                case "quantize": if let x = v as? Bool { d.quantize = x; done.append(k) }
                case "loopBeats": if let x = num(v) { d.loopBeats = max(0.0625, min(32, x)); done.append(k) }
                case "jumpBeats": if let x = num(v) { d.jumpBeats = max(0.25, min(64, x)); done.append(k) }
                case "keyShift": if let x = num(v) { d.keyShift = max(-12, min(12, Int(x))); done.append(k) }
                case "bpm": if let x = num(v), x > 40, x < 250 { d.bpm = x; done.append(k) }
                case "sync": if let x = v as? Bool { if x { DJEngine.shared.sync(d) } else { d.synced = false }; done.append(k) }
                case "loop": if let x = v as? Bool { if x != d.looping { d.toggleLoop() }; done.append(k) }
                default: bad.append(k)
                }
            }
            return json(["ok": bad.isEmpty, "set": done, "unknown": bad])
        default:
            // anything else is an action name of /actions: POST /deck/0/startcue
            if !Shortcuts.run(verb, target: "\(d.id)") { return fail("unknown verb or action '\(verb)'") }
        }
        return json(["ok": true])
    }

    private func library(_ verb: String, _ b: [String: Any]) -> (Int, String, Data) {
        let lib = Library.shared
        switch verb {
        case "browse":
            guard let path = b["path"] as? String else { return fail("path") }
            lib.source = .folder; lib.browse(URL(fileURLWithPath: path))
        case "search": lib.search = b["text"] as? String ?? ""
        case "bpm": lib.bpmMin = b["min"].map { "\($0)" } ?? ""; lib.bpmMax = b["max"].map { "\($0)" } ?? ""
        case "select":
            guard let path = b["path"] as? String else { return fail("path") }
            lib.selected = URL(fileURLWithPath: path)
        case "analyse":
            let list = (b["paths"] as? [String])?.map { URL(fileURLWithPath: $0) } ?? lib.shown.map(\.url)
            lib.analyse(list)
        case "tracks":
            return json(["tracks": lib.shown.map { ["path": $0.url.path, "title": $0.title, "artist": $0.artist, "duration": $0.duration, "bpm": $0.bpm, "genre": $0.genre, "label": $0.label] as [String: Any] },
                         "folder": lib.browsePath.path, "search": lib.search])
        default: return fail("browse, search, bpm, select, analyse, tracks")
        }
        return json(["ok": true, "shown": lib.shown.count])
    }

    // MARK: state

    private func deckState(_ d: Deck) -> [String: Any] {
        var o: [String: Any] = ["deck": d.id, "name": d.name, "loaded": d.loaded, "title": d.title, "artist": d.artist]
        o["path"] = d.url?.path ?? NSNull()
        o["duration"] = d.duration; o["time"] = d.time; o["playing"] = d.playing
        o["bpm"] = d.bpm ?? NSNull(); o["beatOffset"] = d.beatOffset ?? NSNull()
        o["pitch"] = d.pitch; o["range"] = d.range; o["keyLock"] = d.keyLock; o["synced"] = d.synced; o["quantize"] = d.quantize
        o["volume"] = d.volume; o["gain"] = d.gain; o["low"] = d.low; o["mid"] = d.mid; o["high"] = d.high; o["filter"] = d.filter
        o["padMode"] = ["sections", "slice", "cues", "roll"][d.padMode]
        o["rollPad"] = d.rollPad; o["slicePadHeld"] = d.slicePadHeld; o["sliceRepeatLen"] = d.sliceRepeatLen
        o["sliceBeats"] = d.sliceBeats; o["sliceRepeat"] = d.sliceRepeat; o["slice"] = d.sliceNow()?.index ?? -1
        o["looping"] = d.looping; o["loopBeats"] = d.loopBeats; o["jumpBeats"] = d.jumpBeats
        o["cuePoints"] = d.cuePoints.map { v -> Any in if let v = v { return v } else { return NSNull() } }
        o["mixIn"] = d.cue; o["analysing"] = d.analysing
        o["sections"] = d.sections.indices.map { i -> [String: Any] in ["start": d.sections[i].start, "name": d.sections[i].name, "label": d.sectionFull(i), "key": d.sections[i].key ?? NSNull()] }
        o["key"] = d.key ?? NSNull(); o["keyNow"] = d.keyNow ?? NSNull(); o["keyShift"] = d.keyShift
        o["section"] = d.sectionIndex(d.time).map { d.sections[$0].name } ?? NSNull()
        o["beatInPhrase"] = d.beatInPhrase ?? NSNull()
        o["meter"] = meterState(d)
        var n: [String: Any] = ["on": d.neural, "vocals": d.vocals, "harmonies": d.harmonies, "drums": d.drums]
        n["solo"] = d.solo; n["active"] = d.stemActive; n["unit"] = d.stemUnit != nil
        o["neural"] = n
        return o
    }

    /// the deck's level in dBFS after EQ, filter, fader, crossfader and gain (what reaches the master); low / high = the bands under
    /// 246 Hz and over 2484 Hz; preRms = the same before the fader
    private func meterState(_ d: Deck) -> [String: Any] {
        let m = d.meter.read(), p = d.meter.post
        func r(_ x: Double) -> Double { (x * 10).rounded() / 10 }
        let pre: Double = m.rms - Meter.db(d.meter.volume)
        let vb = d.meter.vocalBand()
        return ["peak": r(m.peak), "rms": r(m.rms), "low": r(m.low), "high": r(m.high), "postRms": r(p.rms), "postPeak": r(p.peak),
                "preRms": r(pre), "stripVolume": r(d.meter.volume * 1000) / 1000, "centreVocal": r(vb.centre), "sideVocal": r(vb.side)]
    }

    private func state() -> [String: Any] {
        let en = DJEngine.shared, lib = Library.shared
        let mm = en.masterMeter.read()
        var mixer: [String: Any] = ["crossfader": en.crossfader, "master": en.master, "status": en.status]
        mixer["curve"] = DJEngine.curveNames[en.xCurve]
        mixer["xfadeA"] = en.decks[0].xfade
        mixer["xfadeB"] = en.decks[1].xfade
        let pk: Double = (mm.peak * 10).rounded() / 10
        let rm: Double = (mm.rms * 10).rounded() / 10
        mixer["masterPeak"] = pk
        mixer["masterRms"] = rm
        return [
            "app": APP_NAME, "version": VERSION, "djayTitles": DjayLibrary.shared.count, "audioOut": AudioOut.current, "audioDevices": AudioOut.devices().map { $0.name }, "decks": en.decks.map { deckState($0) },
            "mixer": mixer,
            "automix": ["on": AutoMix.shared.on, "index": AutoMix.shared.index, "queue": AutoMix.shared.queue.map(\.path)],
            "library": ["folder": lib.browsePath.path, "shown": lib.shown.count, "search": lib.search, "selected": lib.selected?.path ?? NSNull(),
                        "analysing": lib.analysing],
        ]
    }

    private func actionNames() -> [String] {
        var s = Set<String>()
        for line in Shortcuts.table.split(separator: "\n") {
            let p = line.split(separator: " ")
            if p.count == 4 { s.insert(String(p[3])) }
        }
        return s.sorted()
    }

    private func screenshot() -> (Int, String, Data) {
        guard let v = NSApp.windows.first(where: { $0.isVisible })?.contentView,
              let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return fail("no window", 500) }
        v.cacheDisplay(in: v.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return fail("png", 500) }
        return (200, "image/png", png)
    }

    static let help: [String: Any] = [
        "about": "DJ Mantra for Mac API. JSON in and out, loopback only. Python client: djmantra_api.py (DJMantra().play(0)).",
        "GET /state": "everything: both decks, mixer, automix, library",
        "GET /deck/{0|1}": "one deck",
        "GET /actions": "the action names usable in /do and /deck/{n}/{action} (djay's keyboard actions: play, sync, cue:1, setcue:1, roll:0.5, loopin, ...)",
        "GET /analysis?path=": "the stored beat grid and sections of a file",
        "GET /screenshot": "PNG of the window",
        "POST /deck/{n}/load": "{path, play?}",
        "POST /deck/{n}/play | pause | toggle": "transport",
        "POST /deck/{n}/seek": "{time}  seconds",
        "POST /deck/{n}/section": "{index} jump to a section start",
        "POST /deck/{n}/set": "{volume,gain,low,mid,high,filter,vocals,harmonies,drums: 0-1, neural: bool, solo: vocals|harmonies|drums|none, pitch: percent, range: 8|16|50, keyLock, quantize, loopBeats, jumpBeats, bpm, sync: bool, loop: bool}",
        "POST /deck/{n}/{action}": "any name of GET /actions",
        "POST /do": "{action, deck?}  deck 0 or 1 for deck actions, none for mixer actions",
        "POST /key": "{key, mods}  press a djay Default shortcut",
        "POST /mixer": "{crossfader, master: 0-1, transition: 0-1, seconds, curve: MIX|CUT|DIP}",
        "POST /library/browse": "{path}",
        "POST /library/search": "{text}",
        "POST /library/bpm": "{min, max}",
        "POST /library/select": "{path}",
        "POST /library/analyse": "{paths?} everything shown when none",
        "POST /library/tracks": "the tracks as shown",
        "POST /automix/start | stop | next | panel": "AutoMix of the list as shown; next = mix into the next song now; panel {show}",
        "POST /midi": "{messages: [[status, data1, data2], ...], refresh?} as if from the Mix Ultra",
        "GET /midi": "controller modes, pad lights, the last messages in and out",
        "POST /deck/{n}/pads": "{mode: sections|slice|cues|roll, beats, repeat, repeatLen, press: 0-7, shift, release: true}",
        "POST /deck/{n}/bpmhalf | bpmdouble | downbeatleft | downbeatright | resetsections | phrasesync | matchkeytoggle | eject | loadnext | loadprevious": "deck tools",
    ]
}
