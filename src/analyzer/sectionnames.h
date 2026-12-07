#pragma once

#include <string>
#include <utility>
#include <vector>

/// DJ Mantra V91: song sections named as on Marko's page (djmantra.pages.dev, "Kako je pjesma
/// građena", the instrumental structure): INTRO, BREAKDOWN, BUILD-UP, DROP, MAIN, OUTRO, and
/// AMBIENT for a song that never has a beat. Used by the rbxport analysis (src/analyzer/
/// rbxanalysis.cpp) and by the app's own section finder (sectiondetector.cpp), so both name alike.
namespace djmantra::sections {

struct Bar {
    double energy = 0; ///< the bar's level, dB (any reference)
    double kick = 0;   ///< the low band at the beats (the kick), dB
    double high = 0;   ///< the highs, dB
    /// V96: 1 when the bar is four on the floor (its beats hit the low band alike), else 0
    double steady = 0;
    double low = 0; ///< V96: the low band, dB (for the parts' similarity)
    double mid = 0; ///< V96: the mid band, dB
    double rise = 0; ///< V96: how much the low band rises into the beats, dB (the weakest of the beats)
    double even = 0; ///< V96: the weakest beat's low peak under the strongest's, dB (<= 0; 0 = all alike)
    double off = 0;  ///< V96: the low peaks between the beats against those on the beats, dB (< 0: on the beat)
};

/// V96 (Marko 7.12.2026): one decision per track, club or song, made once and kept. Club = a steady
/// four-on-the-floor kick over most bars: INTRO, BUILD-UP, DROP, BREAKDOWN, MAIN, OUTRO. Song =
/// everything else: INTRO, VERSE, CHORUS, BRIDGE, OUTRO, and PART A / PART B / PART C when the
/// verse / chorus guess would be weak. kAuto = the rules before V96 (a breakdown makes it club).
enum class Vocabulary {
    kAuto = 0,
    kClub = 1,
    kSong = 2,
};
/// Club when at least half the bars with a beat are steady (Bar::steady: the four beats hit the low
/// band alike, within 4 dB)
Vocabulary decideVocabulary(const std::vector<Bar>& bars);
const char* vocabularyName(Vocabulary vocabulary);

/// Names the parts that start at `startBars` (bar indices, ascending; a first start at 0 is added).
/// Returns (start bar, name); a breakdown whose highs rise into the beat's return ends in a BUILD-UP
/// of up to 8 bars, so there can be more names than starts.
///
/// The rules (measured 18.10.2026 on 82 of Marko's songs against rekordbox's phrase classes):
/// - the song plays "in full" where a part's level is within 11 dB of its main level (the 75th
///   percentile of its bars); INTRO before the first such part, OUTRO after the last: as rekordbox
///   (80 % of the time against 77 % for "all full")
/// - a bar is beatless when its kick is 9 dB under the song's usual kick (Marko's test, request 51:
///   "the easiest test is when the beat stops and then comes back"); a part of 4 bars or more that
///   is beatless for half its bars is a BREAKDOWN (a shorter one is a fill)
/// - the last bars of a breakdown are a BUILD-UP when the highs rise 4 dB or more into the return
/// - the first part with the beat after a breakdown is the DROP; every other one MAIN
/// - V93: in a song with no breakdown the full parts are VERSE / CHORUS by level, BRIDGE after the
///   second chorus (see sectionnames.cpp)
/// - neighbours with the same name are merged into one section
std::vector<std::pair<size_t, std::string>> name(const std::vector<Bar>& bars,
        std::vector<size_t> startBars,
        Vocabulary vocabulary = Vocabulary::kAuto);
/// Neighbours with the same name as one part: every name with kAuto; with a vocabulary (V96) only
/// INTRO, OUTRO and AMBIENT
std::vector<std::pair<size_t, std::string>> mergeNeighbours(
        const std::vector<std::pair<size_t, std::string>>& parts, Vocabulary vocabulary);

} // namespace djmantra::sections
