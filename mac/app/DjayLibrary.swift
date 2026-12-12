// DjayLibrary.swift: read djay Pro's own analysis (BPM and key of every title it analysed) from its media library, so a song
// analysed in djay Pro has the same tempo and key in DJ Mantra (Marko, 12.12.2026: "when djay Pro analyzes something, we can use
// its analysis in my software"). Source: ~/Music/djay/djay Media Library.djayMediaLibrary/MediaLibrary.db (SQLite, table
// database2, collection mediaItemAnalyzedData, TSAF records: value before its name). Opened READ ONLY; nothing is ever written.
// The per-song files with beat grid and sections (*.djayMetadata) are encrypted by djay and are not read.
import Foundation
import SQLite3

final class DjayLibrary {
    static let shared = DjayLibrary()
    struct Entry { let artist: String; let duration: Double; let bpm: Double; let key: String? }
    private var byTitle: [String: [Entry]] = [:]
    private let lock = NSLock()
    private(set) var count = 0

    /// djay's keySignatureIndex 0...23: even = major, odd = its relative minor, by the major tonic C, Db, D ...
    static let keys = ["C", "Am", "C#", "Bbm", "D", "Bm", "Eb", "Cm", "E", "C#m", "F", "Dm", "F#", "Ebm", "G", "Em", "Ab", "Fm", "A", "F#m", "Bb", "Gm", "B", "Abm"]

    static func norm(_ s: String) -> String {
        let f = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        var out = "", space = false
        for ch in f.unicodeScalars {
            if (ch.value >= 97 && ch.value <= 122) || (ch.value >= 48 && ch.value <= 57) { if space && !out.isEmpty { out += " " }; out.unicodeScalars.append(ch); space = false }
            else { space = true }
        }
        return out
    }

    func load() {
        DispatchQueue.global(qos: .utility).async {
            let path = NSString(string: "~/Music/djay/djay Media Library.djayMediaLibrary/MediaLibrary.db").expandingTildeInPath
            guard FileManager.default.fileExists(atPath: path) else { return }
            var db: OpaquePointer?
            guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { sqlite3_close(db); return }
            defer { sqlite3_close(db) }
            var st: OpaquePointer?
            guard sqlite3_prepare_v2(db, "select data from database2 where collection='mediaItemAnalyzedData'", -1, &st, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(st) }
            var map: [String: [Entry]] = [:], n = 0
            while sqlite3_step(st) == SQLITE_ROW {
                guard let p = sqlite3_column_blob(st, 0) else { continue }
                let d = Data(bytes: p, count: Int(sqlite3_column_bytes(st, 0)))
                guard let e = DjayLibrary.parse(d) else { continue }
                map[e.0, default: []].append(e.1); n += 1
            }
            self.lock.lock(); self.byTitle = map; self.count = n; self.lock.unlock()
        }
    }

    private static func index(_ d: Data, _ name: String) -> Int? {
        d.range(of: Data([8] + Array(name.utf8) + [0]))?.lowerBound
    }
    private static func string(_ d: Data, before name: String) -> String {
        guard let i = d.range(of: Data([0, 8] + Array(name.utf8) + [0]))?.lowerBound, let j = d[..<i].lastIndex(of: 8) else { return "" }
        return String(decoding: d[(j + 1)..<i], as: UTF8.self)
    }
    private static func float(_ d: Data, before name: String) -> Double? {
        guard let i = index(d, name), i >= 4 else { return nil }
        let b = [UInt8](d[(i - 4)..<i])
        return Double(Float(bitPattern: UInt32(b[0]) | UInt32(b[1]) << 8 | UInt32(b[2]) << 16 | UInt32(b[3]) << 24))
    }
    static func parse(_ d: Data) -> (String, Entry)? {
        guard let bpm = float(d, before: "bpm"), bpm > 30, bpm < 300 else { return nil }
        let title = norm(string(d, before: "title"))
        guard !title.isEmpty else { return nil }
        var key: String?
        if let i = index(d, "keySignatureIndex"), i >= 1 {
            let b = Int(d[i - 1])
            if b < 24 { key = keys[b] }
            else if let j = index(d, "keySignatureIndices") {
                // a song with key changes keeps a list; the first entry is the key shown in the library
                let from = i + 2 + "keySignatureIndex".utf8.count
                if j - from >= 4 { let v = Int(d[from + 3]); if v < 24 { key = keys[v] } }
            }
        }
        return (title, Entry(artist: norm(string(d, before: "artist")), duration: float(d, before: "duration") ?? 0, bpm: bpm, key: key))
    }

    /// djay's analysis of a title: same title, an artist word in common (when both name one), the nearest duration
    func find(title: String, artist: String, duration: Double) -> Entry? {
        lock.lock(); let list = byTitle[DjayLibrary.norm(title)] ?? []; lock.unlock()
        let a = Set(DjayLibrary.norm(artist).split(separator: " "))
        let ok = list.filter { e in e.artist.isEmpty || a.isEmpty || !a.isDisjoint(with: Set(e.artist.split(separator: " "))) }
        let best = ok.min { abs($0.duration - duration) < abs($1.duration - duration) }
        if let b = best, duration > 0, b.duration > 0, abs(b.duration - duration) > 8 { return nil }      // another version of the song
        return best
    }
    func find(_ u: URL) -> Entry? {
        let t = Library.shared.track(u)
        if let e = find(title: t.title, artist: t.artist, duration: t.duration) { return e }
        // tags not read yet: "07. Black Box - Ride on Time.m4a" = artist and title
        var name = u.deletingPathExtension().lastPathComponent
        if let r = name.range(of: #"^\d+[\.\-]?\s*"#, options: .regularExpression) { name.removeSubrange(r) }
        if let r = name.range(of: " - ") {
            return find(title: String(name[r.upperBound...]), artist: String(name[..<r.lowerBound]), duration: t.duration)
        }
        return find(title: name, artist: "", duration: t.duration)
    }
}
