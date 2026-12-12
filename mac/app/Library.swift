// Library.swift: the music library, after djay Pro 6's (Marko, 11.12.2026: "research features of djay app 6 file browser and file
// selector and build these features here"): a sidebar of sources (the Collection = the music folder and everything below it,
// Folders = any folder of any disk browsed like Finder, Pinned = bookmarked folders one click away, History = what was loaded,
// Match = tracks whose tempo fits the deck that plays), a waveform preview with the SECTIONS colours in every row, sorting by
// any column, a BPM filter, "Analyse all". Loading: click = A, the next click = B (switchable to djay's double click = the
// free deck), drag a row onto a deck, the deck's turntable opens a file picker for any file on the disk.
import AVFoundation
import AppKit

struct Track: Identifiable, Hashable {
    let id: URL
    var url: URL { id }
    var title: String
    var artist: String
    var duration: Double
    var bpm: Double = 0
    var genre: String = ""
    var label: String = ""
    var key: String = ""      // Camelot ("8A"), from the analysis
    var album: String = ""
    var year: String = ""
}

struct Meta { var title: String, artist: String, duration: Double, genre: String, label: String; var album = "", year = "" }

struct Known: Codable { var bpm: Double; var offset: Double; var sections: [Section]; var preview: [UInt8]; var key: String? = nil }

enum Source: Hashable { case collection, folder, pinned(String), history, match }

enum LoadMode: String, CaseIterable { case alternate = "Click: A, then B", free = "Double click: free deck" }

final class Library: ObservableObject {
    static let shared = Library()
    static let exts: Set<String> = ["mp3", "wav", "aif", "aiff", "m4a", "aac", "flac", "caf", "alac", "mp4"]
    @Published var folder: URL?
    @Published var collection: [Track] = []
    @Published var browsed: [Track] = []
    @Published var subfolders: [URL] = []
    @Published var browsePath: URL
    @Published var source: Source = .collection
    @Published var search = ""
    @Published var bpmMin = ""
    @Published var bpmMax = ""
    @Published var selected: URL?
    @Published var scanning = false
    @Published var analysing = ""
    @Published var sort: [KeyPathComparator<Track>] = []
    @Published var pins: [String] = UserDefaults.standard.stringArray(forKey: "pins") ?? []
    @Published var history: [URL] = (UserDefaults.standard.stringArray(forKey: "history") ?? []).map { URL(fileURLWithPath: $0) }
    @Published var loadMode = LoadMode(rawValue: UserDefaults.standard.string(forKey: "loadMode") ?? "") ?? .alternate {
        didSet { UserDefaults.standard.set(loadMode.rawValue, forKey: "loadMode") }
    }
    /// the deck the next click loads (alternate mode)
    @Published var nextDeck = 0
    /// the selection was moved by the BROWSE knob (not a click): it does not load
    var byKnob = false
    private var known: [String: Known] = [:]
    private var meta: [URL: Meta] = [:]
    private var art: [URL: NSImage] = [:]
    private var artMissing: Set<URL> = []
    private let store: URL

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("DJ Mantra")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        store = dir.appendingPathComponent("analysis-v4.json")
        if let d = try? Data(contentsOf: store), let j = try? JSONDecoder().decode([String: Known].self, from: d) { known = j }
        let music = FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSHomeDirectory())
        let f = UserDefaults.standard.string(forKey: "folder").map { URL(fileURLWithPath: $0) } ?? music
        browsePath = f
        folder = f
        scan()
        browse(browsePath)
    }

    // MARK: the number of songs in front of every folder
    /// Marko, 12.12.2026: "in front of every folder, in parentheses, there is a number of songs." Counted once per folder,
    /// with everything below it, off the main thread; the name shows without a number until the count is there.
    @Published var songCounts: [URL: Int] = [:]
    private var counting: Set<URL> = []
    func counted(_ u: URL, _ name: String) -> String {
        if let n = songCounts[u] { return "(\(n)) \(name)" }
        if !counting.contains(u) {
            counting.insert(u)
            DispatchQueue.global(qos: .utility).async {
                var n = 0
                if let e = FileManager.default.enumerator(at: u, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
                    for case let f as URL in e where Library.exts.contains(f.pathExtension.lowercased()) { n += 1; if n >= 100_000 { break } }
                }
                DispatchQueue.main.async { self.songCounts[u] = n; self.counting.remove(u) }
            }
        }
        return name
    }

    // MARK: what the list shows

    func track(_ u: URL) -> Track {
        let m = meta[u]
        return Track(id: u, title: m?.title ?? u.deletingPathExtension().lastPathComponent, artist: m?.artist ?? "", duration: m?.duration ?? 0,
                     bpm: known[u.path]?.bpm ?? 0, genre: m?.genre ?? "", label: m?.label ?? "",
                     key: known[u.path]?.key.map { Keys.camelot($0) } ?? "", album: m?.album ?? "", year: m?.year ?? "")
    }

    var base: [Track] {
        switch source {
        case .collection: return collection
        case .folder: return browsed
        case .pinned(let p): return collection.filter { $0.url.path.hasPrefix(p) }
        case .history: return history.map { track($0) }
        case .match:
            guard let d = DJEngine.shared.decks.first(where: { $0.playing }) ?? DJEngine.shared.decks.first(where: { $0.loaded }),
                  let b = d.bpm else { return [] }
            let target = b * d.speed
            return collection.filter { t in
                guard t.bpm > 0, t.url != d.url else { return false }
                return [0.5, 1, 2].contains { abs(t.bpm * $0 - target) / target <= 0.06 }
            }.sorted { abs($0.bpm - target) < abs($1.bpm - target) }
        }
    }

    var shown: [Track] {
        var list = base.map { var t = $0; let k = known[t.url.path]; t.bpm = k?.bpm ?? 0; t.key = k?.key.map { Keys.camelot($0) } ?? ""; return t }
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty { list = list.filter { ($0.title + " " + $0.artist + " " + $0.url.lastPathComponent).lowercased().contains(q) } }
        if let lo = Double(bpmMin) { list = list.filter { $0.bpm >= lo } }
        if let hi = Double(bpmMax) { list = list.filter { $0.bpm > 0 && $0.bpm <= hi } }
        if !sort.isEmpty { list.sort(using: sort) }
        return list
    }

    // MARK: folders

    func choose() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.prompt = "Use this folder"
        p.message = "Choose the folder with your music (the Collection)"
        if p.runModal() == .OK, let u = p.url { folder = u; UserDefaults.standard.set(u.path, forKey: "folder"); scan() }
    }

    func scan() {
        guard let root = folder else { return }
        scanning = true
        DispatchQueue.global(qos: .userInitiated).async {
            let urls = Library.audio(in: root, deep: true)
            DispatchQueue.main.async {
                self.collection = urls.map { self.track($0) }
                self.scanning = false
                self.fillTags(urls)
            }
        }
    }

    static func audio(in root: URL, deep: Bool) -> [URL] {
        var out: [URL] = []
        if deep {
            if let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
                for case let u as URL in en where exts.contains(u.pathExtension.lowercased()) { out.append(u); if out.count >= 30000 { break } }
            }
        } else {
            out = ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [])
                .filter { exts.contains($0.pathExtension.lowercased()) }
        }
        return out.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// Folders: one folder at a time, its subfolders to step into, its audio files in the list (Finder-like)
    func browse(_ u: URL) {
        browsePath = u
        let items = (try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        subfolders = items.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true && $0.pathExtension.isEmpty }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        let files = Library.audio(in: u, deep: false)
        browsed = files.map { track($0) }
        fillTags(files)
        if autoAnalyse && source == .folder { analyse(files) }
    }

    var places: [(String, URL)] {
        let fm = FileManager.default
        var p: [(String, URL)] = [("Home", fm.homeDirectoryForCurrentUser)]
        for (n, d) in [("Music", FileManager.SearchPathDirectory.musicDirectory), ("Downloads", .downloadsDirectory), ("Desktop", .desktopDirectory)] {
            if let u = fm.urls(for: d, in: .userDomainMask).first { p.append((n, u)) }
        }
        for v in (try? fm.contentsOfDirectory(at: URL(fileURLWithPath: "/Volumes"), includingPropertiesForKeys: nil)) ?? [] where v.lastPathComponent != "Macintosh HD" {
            p.append((v.lastPathComponent, v))
        }
        return p
    }

    func pin(_ path: String) {
        if pins.contains(path) { pins.removeAll { $0 == path } } else { pins.append(path) }
        UserDefaults.standard.set(pins, forKey: "pins")
    }

    func played(_ u: URL) {
        history.removeAll { $0 == u }; history.insert(u, at: 0)
        if history.count > 500 { history.removeLast(history.count - 500) }
        UserDefaults.standard.set(history.map { $0.path }, forKey: "history")
    }

    /// titles, artists, genre and label from the tags, in the background
    func fillTags(_ urls: [URL]) {
        let todo = urls.filter { meta[$0] == nil }
        guard !todo.isEmpty else { return }
        Task.detached(priority: .utility) {
            var batch: [(URL, Meta)] = []
            for u in todo {
                let a = AVURLAsset(url: u)
                var m = Meta(title: u.deletingPathExtension().lastPathComponent, artist: "", duration: 0, genre: "", label: "")
                if let md = try? await a.load(.metadata) {
                    for item in md {
                        guard let s = try? await item.load(.stringValue), !s.isEmpty else { continue }
                        let id = item.identifier?.rawValue ?? ""
                        if item.commonKey == .commonKeyTitle { m.title = s }
                        else if item.commonKey == .commonKeyArtist { m.artist = s }
                        else if item.commonKey == .commonKeyAlbumName { m.album = s }
                        else if item.commonKey == .commonKeyCreationDate || id.hasSuffix("TYER") || id.hasSuffix("TDRC") || id.hasSuffix("%A9day") { m.year = String(s.prefix(4)) }
                        else if item.commonKey == .commonKeyPublisher || id.hasSuffix("TPUB") || id.lowercased().contains("label") { m.label = s }
                        else if id.hasSuffix("TCON") || id.hasSuffix("%A9gen") || id.hasSuffix("gnre") || id.lowercased().contains("genre") { m.genre = s }
                    }
                }
                let dur = (try? await a.load(.duration)).map { CMTimeGetSeconds($0) } ?? 0
                m.duration = dur.isFinite ? dur : 0
                batch.append((u, m))
                if batch.count >= 200 || u == todo.last {
                    let done = batch; batch = []
                    await MainActor.run {
                        for (u, m) in done { self.meta[u] = m }
                        self.collection = self.collection.map { self.track($0.url) }
                        self.browsed = self.browsed.map { self.track($0.url) }
                    }
                }
            }
        }
    }

    /// the cover from the file's tags, loaded once when a row or a deck shows it
    func artwork(_ u: URL, _ done: @escaping (NSImage?) -> Void) {
        if let i = art[u] { done(i); return }
        if artMissing.contains(u) { done(nil); return }
        Task.detached(priority: .utility) {
            var img: NSImage?
            if let md = try? await AVURLAsset(url: u).load(.commonMetadata) {
                for item in md where item.commonKey == .commonKeyArtwork {
                    if let d = try? await item.load(.dataValue), let i = NSImage(data: d) {
                        let t = NSImage(size: NSSize(width: 96, height: 96))
                        t.lockFocus(); i.draw(in: NSRect(x: 0, y: 0, width: 96, height: 96)); t.unlockFocus()
                        img = t; break
                    }
                }
            }
            await MainActor.run {
                if let img = img { self.art[u] = img; if self.art.count > 3000 { self.art.removeAll() } } else { self.artMissing.insert(u) }
                done(img)
            }
        }
    }

    // MARK: analysis cache

    func analysis(_ u: URL) -> Known? { known[u.path] }
    func bpm(_ u: URL) -> Double? { known[u.path]?.bpm }

    func remember(_ u: URL, _ r: AnalysisResult) {
        guard let b = r.bpm else { return }
        var prev: [UInt8] = []
        let n = 160, c = r.wave.count
        if c > 0 { for k in 0..<n { let a = k * c / n, e = max(a + 1, (k + 1) * c / n); var m: UInt8 = 0; for i in a..<min(e, c) { m = max(m, r.wave.low[i], r.wave.mid[i], r.wave.high[i]) }; prev.append(m) } }
        known[u.path] = Known(bpm: b, offset: r.offset ?? 0, sections: r.sections, preview: prev, key: r.key)
        save()
        objectWillChange.send()
    }

    /// sections edited by hand (right-click menu) are kept with the analysis
    func setSections(_ u: URL, _ sec: [Section]) {
        guard var k = known[u.path] else { return }
        k.sections = sec; known[u.path] = k; save(); objectWillChange.send()
    }

    /// a grid edited by hand (BPM Half / Double, Shift Downbeat, v25) is kept with the analysis
    func setGrid(_ u: URL, bpm: Double, offset: Double) {
        guard var k = known[u.path] else { return }
        k.bpm = bpm; k.offset = offset; known[u.path] = k; save(); objectWillChange.send()
    }

    private var saveTimer: Timer?
    private func save() {
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in
            guard let self = self, let d = try? JSONEncoder().encode(self.known) else { return }
            try? d.write(to: self.store)
        }
    }

    /// tempo and SECTIONS for every track of the list shown, one at a time in the background
    /// tempo and SECTIONS for every track of the list, one after the other in the background; again = stop
    func analyseAll() {
        if !analysing.isEmpty { batch += 1; analysing = ""; return }
        analyse(shown.map { $0.url })
    }

    /// opening a folder analyses what is in it by itself, one track after the other (Marko, 11.12.2026)
    @Published var autoAnalyse = UserDefaults.standard.object(forKey: "autoAnalyse") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoAnalyse, forKey: "autoAnalyse") }
    }
    private var batch = 0

    func analyse(_ urls: [URL]) {
        batch += 1
        let mine = batch
        let todo = urls.filter { known[$0.path] == nil }
        guard !todo.isEmpty else { analysing = ""; return }
        analysing = "0 / \(todo.count)"
        DispatchQueue.global(qos: .utility).async {
            for (i, u) in todo.enumerated() {
                if self.batch != mine { return }
                let dj = DispatchQueue.main.sync { DjayLibrary.shared.find(u) }
                if var r = Analysis.run(u, hint: dj?.bpm) {
                    let k = Keys.detect(u, r.sections); r.sections = k.sections; r.key = dj?.key ?? k.overall
                    DispatchQueue.main.async { self.remember(u, r) }
                }
                DispatchQueue.main.async { if self.batch == mine { self.analysing = "\(i + 1) / \(todo.count)" } }
            }
            DispatchQueue.main.async { if self.batch == mine { self.analysing = "" } }
        }
    }

    func load(_ u: URL, deck: Int) {
        let t = track(u)
        DJEngine.shared.decks[deck].load(u, title: t.title, artist: t.artist)
        played(u)
    }

    /// a click on a row (alternate mode): A, then B, then A ...
    func clicked(_ u: URL) {
        guard loadMode == .alternate else { return }
        load(u, deck: nextDeck)
        nextDeck = 1 - nextDeck
    }

    /// a double click (free mode) or the controller's BROWSE press: the deck that is not playing, A first
    func loadToFree(_ u: URL) {
        let d = DJEngine.shared.decks
        let i = !d[0].playing ? 0 : (!d[1].playing ? 1 : -1)
        if i >= 0 { load(u, deck: i) }
    }

    func move(_ steps: Int) {
        let list = shown; guard !list.isEmpty else { return }
        let i = selected.flatMap { s in list.firstIndex { $0.id == s } } ?? -1
        byKnob = true
        selected = list[max(0, min(list.count - 1, i + steps))].id
    }

    func loadSelected() { if let s = selected { loadToFree(s) } }

    /// More > Load previous / next track: the track before or after the deck's own in the list as shown
    func loadNeighbour(_ deck: Int, _ dir: Int) {
        let list = shown; guard !list.isEmpty else { return }
        let cur = DJEngine.shared.decks[deck].url
        let i = cur.flatMap { u in list.firstIndex { $0.url == u } } ?? (dir > 0 ? -1 : list.count)
        let j = i + dir
        guard j >= 0, j < list.count else { return }
        load(list[j].url, deck: deck)
    }
}
