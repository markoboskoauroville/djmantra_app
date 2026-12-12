// SectionEdit.swift: section labels (type + running number + beats) and the edits of the right-click menu (Marko, 11.12.2026:
// "next to verse in parentheses how many beats ... all sections always need to have number and the letters"; right click on a section).
import AppKit
import SwiftUI

extension Deck {
    static let sectionTypes = ["INTRO", "VERSE", "CHORUS", "BRIDGE", "INSTRUMENTAL", "BREAK", "BUILD-UP", "DROP", "BREAKDOWN", "OUTRO"]

    func niceName(_ n: String) -> String { n.prefix(1).uppercased() + n.dropFirst().lowercased() }
    func sectionEnd(_ i: Int) -> Double { i + 1 < sections.count ? sections[i + 1].start : duration }
    func sectionBeats(_ i: Int) -> Int { max(1, Int(((sectionEnd(i) - sections[i].start) / beatLen).rounded())) }
    /// Verse 1, Verse 2, Chorus 1 ...: the running number of that type
    func sectionNumber(_ i: Int) -> Int { sections[0...i].filter { $0.name == sections[i].name }.count }
    func sectionLabel(_ i: Int) -> String { "\(niceName(sections[i].name)) \(sectionNumber(i))" }
    /// Verse 1 (32)
    /// Marko, 12.12.2026: "In front of every section, in parentheses, there is a number of beats of that section."
    func sectionFull(_ i: Int) -> String { "(\(sectionBeats(i))) \(sectionLabel(i))" }

    private func saveSections() {
        if let u = url { Library.shared.setSections(u, sections) }
        objectWillChange.send()
    }
    func sectionRename(_ i: Int, _ n: String) { guard i < sections.count else { return }; sections[i].name = n.uppercased(); saveSections() }
    /// split at the playhead when it is inside, else in the middle (on the beat grid)
    func sectionSplit(_ i: Int) {
        guard i < sections.count else { return }
        let s = sections[i].start, e = sectionEnd(i)
        let t = gridSnap((time > s + 1 && time < e - 1) ? time : (s + e) / 2)
        guard t > s + 0.5, t < e - 0.5 else { return }
        sections.insert(Section(start: t, name: sections[i].name, key: sections[i].key), at: i + 1); saveSections()
    }
    func sectionMerge(_ i: Int) { guard i + 1 < sections.count else { return }; sections.remove(at: i + 1); saveSections() }
    func sectionDelete(_ i: Int) {
        guard sections.count > 1, i < sections.count else { return }
        sections.remove(at: i); if i == 0 { sections[0].start = 0 }; saveSections()
    }
    func sectionJump(_ i: Int) { guard i < sections.count else { return }; seek(to: sections[i].start) }
    func sectionLoop(_ i: Int) { guard i < sections.count else { return }; startLoop(sections[i].start, sectionEnd(i)) }
    func sectionStartCue(_ i: Int) { guard i < sections.count else { return }; cue = sections[i].start; objectWillChange.send() }
}

/// the right-click menu of one section (pads, overview, Phrase Meter)
struct SectionMenu: View {
    @ObservedObject var d: Deck
    let i: Int
    var body: some View {
        if i < d.sections.count {
            Text(d.sectionFull(i))
            Button("Jump here") { d.sectionJump(i) }
            Button("Loop this section") { d.sectionLoop(i) }
            Button("Set as start cue") { d.sectionStartCue(i) }
            Divider()
            Menu("Change type") {
                ForEach(Deck.sectionTypes, id: \.self) { t in Button(d.niceName(t)) { d.sectionRename(i, t) } }
            }
            Button("Split here") { d.sectionSplit(i) }
            Button("Merge with next") { d.sectionMerge(i) }.disabled(i + 1 >= d.sections.count)
            Button("Delete section") { d.sectionDelete(i) }.disabled(d.sections.count < 2)
        }
    }
}
