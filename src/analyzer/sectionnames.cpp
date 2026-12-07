#include "analyzer/sectionnames.h"

#include <algorithm>
#include <cmath>

namespace djmantra::sections {

namespace {

double percentile(std::vector<double> v, double p) {
    if (v.empty()) {
        return 0;
    }
    std::sort(v.begin(), v.end());
    return v[std::min(v.size() - 1, static_cast<size_t>(p / 100.0 * (v.size() - 1) + 0.5))];
}

constexpr double kFullWithinDb = 11.0;
constexpr double kBeatlessDb = 9.0;
constexpr double kBuildUpRiseDb = 4.3;
constexpr size_t kFillBars = 4;
// V93: the full parts of a song differ by at least this much before they are VERSE and CHORUS
constexpr double kVerseChorusDb = 1.0;
// V96: a bar is "steady" (four on the floor) when its four beats hit the low band alike (measured by
// the finder: Bar::even within 4 dB, Bar::steady = 1); a track is club when at least half its bars
// with a beat are steady. Tuned on 59 of Marko's test songs whose kind is clear (50 right).
constexpr double kSteadyBar = 0.5;
constexpr double kClubSteadyShare = 0.5;
constexpr double kSongGapDb = 1.5;
constexpr double kSongSpreadDb = 2.5;
// ... and the loud ones (the choruses) are at most this share of the full parts' time (when nearly
// everything is "loud", the louder parts are not choruses: on Marko's songs CHORUS was then right 38 %
// of the time against rekordbox, with this rule 90 %)
constexpr double kChorusShare = 0.6;
constexpr double kSameArrangementDb = 2.0;

} // namespace

Vocabulary decideVocabulary(const std::vector<Bar>& bars) {
    if (bars.empty()) {
        return Vocabulary::kSong;
    }
    std::vector<double> kick;
    for (const auto& bar : bars) {
        kick.push_back(bar.kick);
    }
    const double usualKick = percentile(kick, 80);
    size_t withBeat = 0;
    size_t steady = 0;
    for (const auto& bar : bars) {
        if (bar.kick >= usualKick - kBeatlessDb) {
            ++withBeat;
            steady += bar.steady >= kSteadyBar ? 1 : 0;
        }
    }
    return withBeat >= 8 && steady >= kClubSteadyShare * static_cast<double>(withBeat)
            ? Vocabulary::kClub
            : Vocabulary::kSong;
}

const char* vocabularyName(Vocabulary vocabulary) {
    switch (vocabulary) {
    case Vocabulary::kClub:
        return "club";
    case Vocabulary::kSong:
        return "song";
    case Vocabulary::kAuto:
        break;
    }
    return "auto";
}

std::vector<std::pair<size_t, std::string>> name(const std::vector<Bar>& bars,
        std::vector<size_t> startBars,
        Vocabulary vocabulary) {
    std::vector<std::pair<size_t, std::string>> out;
    const size_t n = bars.size();
    if (n == 0) {
        return out;
    }
    startBars.erase(std::remove_if(startBars.begin(), startBars.end(), [n](size_t b) { return b >= n; }),
            startBars.end());
    startBars.push_back(0);
    std::sort(startBars.begin(), startBars.end());
    startBars.erase(std::unique(startBars.begin(), startBars.end()), startBars.end());

    std::vector<double> energy, kick;
    for (const auto& bar : bars) {
        energy.push_back(bar.energy);
        kick.push_back(bar.kick);
    }
    const double usualKick = percentile(kick, 80);
    std::vector<bool> beatless(n);
    size_t withBeat = 0;
    for (size_t b = 0; b < n; ++b) {
        beatless[b] = bars[b].kick < usualKick - kBeatlessDb;
        withBeat += beatless[b] ? 0 : 1;
    }
    if (withBeat < 8) {
        out.emplace_back(0, "AMBIENT");
        return out;
    }
    const double mainLevel = percentile(energy, 75);
    struct Part {
        size_t from, to;
        double beatless, energy, low, mid, high, kick;
    };
    std::vector<Part> parts;
    for (size_t i = 0; i < startBars.size(); ++i) {
        const size_t from = startBars[i];
        const size_t to = i + 1 < startBars.size() ? startBars[i + 1] : n;
        Part part{from, to, 0, 0, 0, 0, 0, 0};
        for (size_t b = from; b < to; ++b) {
            part.beatless += beatless[b] ? 1 : 0;
            part.energy += bars[b].energy;
            part.low += bars[b].low;
            part.mid += bars[b].mid;
            part.high += bars[b].high;
            part.kick += bars[b].kick;
        }
        const double length = static_cast<double>(to - from);
        part.beatless /= length;
        part.energy /= length;
        part.low /= length;
        part.mid /= length;
        part.high /= length;
        part.kick /= length;
        parts.push_back(part);
    }
    std::vector<bool> full(parts.size());
    int first = -1, last = -1;
    for (size_t i = 0; i < parts.size(); ++i) {
        full[i] = parts[i].energy >= mainLevel - kFullWithinDb && parts[i].beatless < 0.5;
        if (full[i]) {
            last = static_cast<int>(i);
            if (first < 0) {
                first = static_cast<int>(i);
            }
        }
    }
    if (vocabulary == Vocabulary::kSong) {
        // V96: a song's words. INTRO / OUTRO as for a club track; a long part without the beat in
        // the middle is the BRIDGE; the full parts are VERSE / CHORUS only when they fall into two
        // clear levels, otherwise PART A / B / C by how alike they sound (never a confident guess)
        std::vector<size_t> mids;
        for (size_t i = 0; i < parts.size(); ++i) {
            const int index = static_cast<int>(i);
            const size_t length = parts[i].to - parts[i].from;
            if (first < 0 || index < first) {
                out.emplace_back(parts[i].from, "INTRO");
            } else if (index > last) {
                out.emplace_back(parts[i].from, "OUTRO");
            } else if (parts[i].beatless >= 0.5 && length >= kFillBars) {
                out.emplace_back(parts[i].from, "BRIDGE");
            } else {
                out.emplace_back(parts[i].from, "");
                mids.push_back(i);
            }
        }
        std::vector<double> levels;
        for (size_t i : mids) {
            levels.push_back(parts[i].energy);
        }
        std::sort(levels.begin(), levels.end());
        double gap = 0;
        double split = 0;
        for (size_t i = 1; i < levels.size(); ++i) {
            if (levels[i] - levels[i - 1] > gap) {
                gap = levels[i] - levels[i - 1];
                split = (levels[i] + levels[i - 1]) / 2.0;
            }
        }
        bool clear = levels.size() >= 2 && gap >= kSongGapDb &&
                levels.back() - levels.front() >= kSongSpreadDb;
        if (clear) {
            double loud = 0;
            double all = 0;
            for (size_t i : mids) {
                const double length = static_cast<double>(parts[i].to - parts[i].from);
                all += length;
                loud += parts[i].energy >= split ? length : 0;
            }
            clear = loud <= kChorusShare * all;
        }
        if (clear) {
            for (size_t i : mids) {
                out[i].second = parts[i].energy >= split ? "CHORUS" : "VERSE";
            }
            int choruses = 0;
            for (size_t k = 0; k < mids.size(); ++k) {
                const size_t i = mids[k];
                if (out[i].second == "CHORUS" && (i == 0 || out[i - 1].second != "CHORUS")) {
                    ++choruses;
                } else if (out[i].second == "VERSE" && choruses >= 2 && i + 1 < out.size() &&
                        out[i + 1].second == "CHORUS") {
                    out[i].second = "BRIDGE";
                }
            }
        } else {
            // PART A, B, C: a part like an earlier letter (every band within kSameArrangementDb of
            // that letter's first part) takes its letter
            std::vector<size_t> letters; // the first part of each letter
            for (size_t i : mids) {
                int letter = -1;
                for (size_t l = 0; l < letters.size() && letter < 0; ++l) {
                    const Part& a = parts[letters[l]];
                    const Part& b = parts[i];
                    const double d = std::max({std::fabs(a.low - b.low), std::fabs(a.mid - b.mid),
                            std::fabs(a.high - b.high), std::fabs(a.kick - b.kick)});
                    if (d < kSameArrangementDb) {
                        letter = static_cast<int>(l);
                    }
                }
                if (letter < 0) {
                    letter = static_cast<int>(std::min<size_t>(letters.size(), 2));
                    if (letters.size() < 3) {
                        letters.push_back(i);
                    }
                }
                out[i].second = std::string("PART ") + static_cast<char>('A' + letter);
            }
        }
        return mergeNeighbours(out, vocabulary);
    }
    std::string previous;
    for (size_t i = 0; i < parts.size(); ++i) {
        const Part& part = parts[i];
        const int index = static_cast<int>(i);
        const size_t length = part.to - part.from;
        std::string label;
        if (first < 0 || index < first) {
            label = "INTRO";
        } else if (index > last) {
            label = "OUTRO";
        } else if (part.beatless >= 0.5 && length >= kFillBars) {
            const size_t tail = std::min<size_t>(8, length);
            const bool rising = tail >= 2 && bars[part.to - 1].high - bars[part.to - tail].high >= kBuildUpRiseDb;
            if (rising && length <= 8) {
                label = "BUILD-UP";
            } else if (rising) {
                out.emplace_back(part.from, "BREAKDOWN");
                out.emplace_back(part.to - 8, "BUILD-UP");
                previous = "BUILD-UP";
                continue;
            } else {
                label = "BREAKDOWN";
            }
        } else {
            label = previous == "BREAKDOWN" || previous == "BUILD-UP" ? "DROP" : "MAIN";
        }
        out.emplace_back(part.from, label);
        previous = label;
    }
    // V93: a song without a breakdown (a song, not a club track): its full parts are VERSE (the
    // quieter ones) and CHORUS (the louder ones) when their levels differ by kVerseChorusDb or more;
    // a verse-level part after the second chorus that leads straight into a chorus is the BRIDGE.
    // Measured only on the level, so it is a guess the user can correct (SECTIONS sheet).
    bool club = false;
    for (const auto& entry : out) {
        club = club || entry.second == "BREAKDOWN" || entry.second == "BUILD-UP" ||
                entry.second == "DROP";
    }
    if (vocabulary == Vocabulary::kAuto && !club && out.size() == parts.size()) {
        double lo = 1e9;
        double hi = -1e9;
        int mains = 0;
        for (size_t i = 0; i < out.size(); ++i) {
            if (out[i].second == "MAIN") {
                lo = std::min(lo, parts[i].energy);
                hi = std::max(hi, parts[i].energy);
                ++mains;
            }
        }
        if (mains >= 2 && hi - lo >= kVerseChorusDb) {
            const double middle = (lo + hi) / 2.0;
            for (size_t i = 0; i < out.size(); ++i) {
                if (out[i].second == "MAIN") {
                    out[i].second = parts[i].energy >= middle ? "CHORUS" : "VERSE";
                }
            }
            int choruses = 0;
            for (size_t i = 0; i < out.size(); ++i) {
                if (out[i].second == "CHORUS" && (i == 0 || out[i - 1].second != "CHORUS")) {
                    ++choruses;
                } else if (out[i].second == "VERSE" && choruses >= 2 && i + 1 < out.size() &&
                        out[i + 1].second == "CHORUS") {
                    out[i].second = "BRIDGE";
                }
            }
        }
    }
    return mergeNeighbours(out, vocabulary);
}

std::vector<std::pair<size_t, std::string>> mergeNeighbours(
        const std::vector<std::pair<size_t, std::string>>& parts, Vocabulary vocabulary) {
    // Before V96 neighbours with the same name were one section (16 bars of MAIN, not four of 4).
    // V96: only INTRO, OUTRO and AMBIENT are merged; two MAINs (or two VERSEs) next to each other
    // are two parts, as the finder found a change between them (on Marko's songs merging lost a
    // third of the changes rekordbox also marks)
    std::vector<std::pair<size_t, std::string>> merged;
    for (const auto& part : parts) {
        const bool same = !merged.empty() && merged.back().second == part.second;
        const bool mergeable = vocabulary == Vocabulary::kAuto || part.second == "INTRO" ||
                part.second == "OUTRO" || part.second == "AMBIENT";
        if (!same || !mergeable) {
            merged.push_back(part);
        }
    }
    return merged;
}

} // namespace djmantra::sections
