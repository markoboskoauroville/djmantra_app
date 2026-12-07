#include "engine/controls/sectiondetector.h"

#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutex>
#include <QSaveFile>
#include <QStandardPaths>
#include <algorithm>
#include <array>
#include <cmath>

#include "analyzer/sectionnames.h"

namespace djmantra {

namespace {
constexpr int kPhraseBars = 4;
// Keeps quiet bands from looking like huge changes
constexpr double kFloor = 4.0;
// V96: a bar is four on the floor when its beats' low peaks are within this of each other (dB)
constexpr double kEvenDb = 4.0;
// V96: where the intro's end and the outro's start are looked for (bars)
constexpr size_t kIntroSearchBars = 9;
constexpr size_t kOutroSearchBars = 12;
constexpr size_t kOutroSkipBars = 4;
} // namespace

QList<int> sectionBars(const QList<std::array<double, 3>>& energies,
        int firstPhraseBar,
        double threshold) {
    const int bars = static_cast<int>(energies.size());
    QList<SectionScore> candidates;
    const auto mean = [&](int from, int to, int band) {
        double sum = 0;
        for (int b = from; b < to; ++b) {
            sum += energies[b][band];
        }
        return sum / std::max(1, to - from);
    };
    int first = firstPhraseBar % kPhraseBars;
    if (first < 0) {
        first += kPhraseBars;
    }
    for (int bar = first; bar < bars; bar += kPhraseBars) {
        if (bar < kPhraseBars || bar + kPhraseBars > bars) {
            continue;
        }
        double score = 0;
        for (int band = 0; band < 3; ++band) {
            const double before = mean(bar - kPhraseBars, bar, band);
            const double after = mean(bar, bar + kPhraseBars, band);
            score = std::max(score, std::fabs(std::log((after + kFloor) / (before + kFloor))));
        }
        if (score > threshold) {
            candidates.append({bar, score});
        }
    }
    // Of neighbours one phrase apart, the stronger change
    QList<int> result;
    for (int i = 0; i < candidates.size(); ++i) {
        const auto& c = candidates[i];
        const bool weakerThanPrevious = i > 0 &&
                candidates[i - 1].bar == c.bar - kPhraseBars &&
                candidates[i - 1].score > c.score;
        const bool weakerThanNext = i + 1 < candidates.size() &&
                candidates[i + 1].bar == c.bar + kPhraseBars &&
                candidates[i + 1].score >= c.score;
        if (!weakerThanPrevious && !weakerThanNext) {
            result.append(c.bar);
        }
    }
    return result;
}

namespace {

using Bands = std::array<double, 3>;

// Mean of points [from, to) (indices clamped; at least one point)
Bands spanMean(const std::vector<Bands>& points, double from, double to) {
    const int size = static_cast<int>(points.size());
    const int a = std::clamp(static_cast<int>(std::round(from)), 0, size - 1);
    const int b = std::clamp(static_cast<int>(std::round(to)), a + 1, size);
    Bands sum{0, 0, 0};
    for (int i = a; i < b; ++i) {
        for (int c = 0; c < 3; ++c) {
            sum[c] += points[i][c];
        }
    }
    for (int c = 0; c < 3; ++c) {
        sum[c] /= (b - a);
    }
    return sum;
}

double medianOf(std::vector<double> v) {
    if (v.empty()) {
        return 0;
    }
    std::sort(v.begin(), v.end());
    const size_t n = v.size();
    return n % 2 ? v[n / 2] : 0.5 * (v[n / 2 - 1] + v[n / 2]);
}

// numpy.percentile (linear)
double percentileOf(std::vector<double> v, double p) {
    if (v.empty()) {
        return 0;
    }
    std::sort(v.begin(), v.end());
    const double pos = (v.size() - 1) * p / 100.0;
    const size_t lo = static_cast<size_t>(std::floor(pos));
    const size_t hi = std::min(v.size() - 1, lo + 1);
    return v[lo] + (v[hi] - v[lo]) * (pos - lo);
}

// Foote's checkerboard kernel (Gaussian tapered) along the diagonal, >= 0,
// normalised to a peak of 1
std::vector<double> checkerNovelty(const std::vector<std::vector<double>>& ssm, int half) {
    const int n = static_cast<int>(ssm.size());
    std::vector<double> g(2 * half);
    for (int i = 0; i < 2 * half; ++i) {
        const double x = -1.5 + 3.0 * i / (2 * half - 1);
        g[i] = std::exp(-0.5 * x * x);
    }
    std::vector<double> nov(n, 0);
    double peak = 0;
    for (int i = 0; i < n; ++i) {
        double sum = 0;
        for (int r = 0; r < 2 * half; ++r) {
            const int row = std::clamp(i - half + r, 0, n - 1);
            for (int k = 0; k < 2 * half; ++k) {
                const int col = std::clamp(i - half + k, 0, n - 1);
                const double sign = (r < half) == (k < half) ? 1.0 : -1.0;
                sum += g[r] * g[k] * sign * ssm[row][col];
            }
        }
        nov[i] = std::max(0.0, sum);
        peak = std::max(peak, nov[i]);
    }
    for (auto& v : nov) {
        v /= peak + 1e-9;
    }
    return nov;
}

} // namespace

QList<int> sectionBeatsV2(const std::vector<std::array<double, 3>>& points,
        const std::vector<double>& beats,
        int beatsPerBar) {
    QList<int> result;
    if (beatsPerBar < 1) {
        beatsPerBar = 4;
    }
    if (points.empty() || beats.size() < static_cast<size_t>(16 * beatsPerBar)) {
        return result;
    }
    const auto logBands = [](const Bands& b) {
        return Bands{std::log1p(b[0]), std::log1p(b[1]), std::log1p(b[2])};
    };
    // 1. The downbeat: the beat phase with the largest bar-to-bar band change
    int downbeat = 0;
    double bestChange = -1;
    for (int p = 0; p < beatsPerBar; ++p) {
        double change = 0;
        Bands previous{};
        bool first = true;
        for (size_t i = p; i + beatsPerBar < beats.size(); i += beatsPerBar) {
            const Bands now = logBands(spanMean(points, beats[i], beats[i + beatsPerBar]));
            if (!first) {
                for (int c = 0; c < 3; ++c) {
                    change += std::fabs(now[c] - previous[c]);
                }
            }
            previous = now;
            first = false;
        }
        if (change > bestChange) {
            bestChange = change;
            downbeat = p;
        }
    }
    std::vector<int> barBeat; // the beat index each bar starts on
    for (size_t i = downbeat; i + beatsPerBar < beats.size(); i += beatsPerBar) {
        barBeat.push_back(static_cast<int>(i));
    }
    const int nb = static_cast<int>(barBeat.size());
    if (nb < 16) {
        return result;
    }
    // 2. Per bar: the bands (0..230 per band's peak), their quarters, the kick
    std::vector<Bands> b3(nb);
    std::vector<std::array<double, 12>> quarters(nb);
    std::vector<double> pulse(nb);
    Bands peak{1e-9, 1e-9, 1e-9};
    for (int k = 0; k < nb; ++k) {
        const double from = beats[barBeat[k]];
        const double to = beats[barBeat[k] + beatsPerBar];
        b3[k] = spanMean(points, from, to);
        double pulseSum = 0;
        for (int q = 0; q < 4; ++q) {
            const double qa = from + (to - from) * q / 4;
            const double qb = from + (to - from) * (q + 1) / 4;
            const Bands m = logBands(spanMean(points, qa, qb));
            for (int c = 0; c < 3; ++c) {
                quarters[k][q * 3 + c] = m[c];
            }
            // the low band's peak at the head of this quarter over its median
            const int a = std::clamp(static_cast<int>(qa), 0, static_cast<int>(points.size()) - 1);
            const int b = std::clamp(static_cast<int>(qb), a + 1, static_cast<int>(points.size()));
            std::vector<double> seg;
            for (int i = a; i < b; ++i) {
                seg.push_back(points[i][0]);
            }
            const int headSize = std::max(1, static_cast<int>(seg.size()) / 4);
            const double head = *std::max_element(seg.begin(), seg.begin() + headSize);
            const double top = *std::max_element(seg.begin(), seg.end());
            pulseSum += (head - medianOf(seg)) / (top + 1e-9);
        }
        pulse[k] = pulseSum / 4;
        for (int c = 0; c < 3; ++c) {
            peak[c] = std::max(peak[c], b3[k][c]);
        }
    }
    for (auto& b : b3) {
        for (int c = 0; c < 3; ++c) {
            b[c] = 230 * b[c] / peak[c];
        }
    }
    std::vector<double> kickRaw(nb);
    for (int k = 0; k < nb; ++k) {
        kickRaw[k] = pulse[k] * b3[k][0];
    }
    const double p90 = percentileOf(kickRaw, 90) + 1e-9;
    std::vector<bool> on(nb);
    bool state = kickRaw[0] / p90 > 0.5;
    for (int k = 0; k < nb; ++k) {
        const double v = std::clamp(kickRaw[k] / p90, 0.0, 1.5);
        if (state && v < 0.45) { // tuned (0.35 / 0.6 before)
            state = false;
        } else if (!state && v > 0.7) {
            state = true;
        }
        on[k] = state;
    }
    for (int i = 0; i < nb;) { // a 1-bar state is a fill
        int j = i;
        while (j < nb && on[j] == on[i]) {
            ++j;
        }
        if (j - i < 2 && i > 0) {
            for (int k = i; k < j; ++k) {
                on[k] = on[i - 1];
            }
        }
        i = j;
    }
    std::vector<double> kickChange(nb, 0), bandChange(nb, 0), change(nb, 0);
    for (int k = 1; k < nb; ++k) {
        kickChange[k] = on[k] != on[k - 1] ? 1 : 0;
        for (int c = 0; c < 3; ++c) {
            change[k] += std::fabs(std::log1p(b3[k][c]) - std::log1p(b3[k - 1][c]));
        }
    }
    for (int k = 4; k < nb - 4; ++k) {
        for (int c = 0; c < 3; ++c) {
            double before = 0;
            double after = 0;
            for (int i = 0; i < 4; ++i) {
                before += b3[k - 4 + i][c] / 4;
                after += b3[k + i][c] / 4;
            }
            bandChange[k] = std::max(bandChange[k],
                    std::fabs(std::log((after + kFloor) / (before + kFloor))));
        }
    }
    // 3. The phrase "1": the 8-bar offset where the kick and the bands change most
    int phase = 0;
    double bestVote = -1;
    for (int o = 0; o < 8; ++o) {
        double sum = 0;
        int count = 0;
        for (int k = o; k < nb; k += 8) {
            sum += change[k];
            ++count;
        }
        // tuned on Marko's 150 songs (testing/sections): the kick in the
        // vote cost 7 % exact sections; the bands only
        const double vote = count ? sum / count : 0;
        if (vote > bestVote) {
            bestVote = vote;
            phase = o;
        }
    }
    // 4. Novelty: the bars' self-similarity (bands + rhythm), z-scored, cosine
    constexpr int kDims = 15;
    std::vector<std::array<double, kDims>> f(nb);
    for (int k = 0; k < nb; ++k) {
        for (int c = 0; c < 3; ++c) {
            f[k][c] = 3 * std::log1p(b3[k][c]);
        }
        for (int i = 0; i < 12; ++i) {
            f[k][3 + i] = quarters[k][i];
        }
    }
    for (int d = 0; d < kDims; ++d) {
        double mean = 0;
        for (int k = 0; k < nb; ++k) {
            mean += f[k][d] / nb;
        }
        double var = 0;
        for (int k = 0; k < nb; ++k) {
            var += (f[k][d] - mean) * (f[k][d] - mean) / nb;
        }
        const double sd = std::sqrt(var) + 1e-6;
        for (int k = 0; k < nb; ++k) {
            f[k][d] = (f[k][d] - mean) / sd;
        }
    }
    for (auto& row : f) {
        double norm = 0;
        for (double v : row) {
            norm += v * v;
        }
        norm = std::sqrt(norm) + 1e-9;
        for (double& v : row) {
            v /= norm;
        }
    }
    std::vector<std::vector<double>> ssm(nb, std::vector<double>(nb));
    for (int i = 0; i < nb; ++i) {
        for (int j = 0; j < nb; ++j) {
            double dot = 0;
            for (int d = 0; d < kDims; ++d) {
                dot += f[i][d] * f[j][d];
            }
            ssm[i][j] = dot;
        }
    }
    const auto nov4 = checkerNovelty(ssm, 4);
    const auto nov8 = checkerNovelty(ssm, 8);
    // 5. The score per bar, weighted to the phrase grid
    std::vector<double> nov(nb), bc(nb), score(nb);
    for (int k = 0; k < nb; ++k) {
        nov[k] = 0.5 * nov4[k] + 0.5 * nov8[k];
        bc[k] = std::max(0.0, bandChange[k] - 0.3);
        const int rel = ((k - phase) % 8 + 8) % 8;
        const double grid = rel == 0 ? 1.0 : rel == 4 ? 0.75 : 0.35;
        score[k] = (nov[k] + 0.6 * kickChange[k] + 0.8 * bc[k]) * grid;
    }
    const double median = medianOf(score);
    std::vector<double> deviation(nb);
    for (int k = 0; k < nb; ++k) {
        deviation[k] = std::fabs(score[k] - median);
    }
    const double threshold = median + 1.5 * medianOf(deviation) + 0.15;
    std::vector<int> order(nb);
    for (int k = 0; k < nb; ++k) {
        order[k] = k;
    }
    std::stable_sort(order.begin(), order.end(), [&](int a, int b) { return score[a] > score[b]; });
    std::vector<int> peaks;
    for (int k : order) {
        if (score[k] < threshold || k < 4 || k > nb - 4) {
            continue;
        }
        if (std::all_of(peaks.begin(), peaks.end(), [k](int p) { return std::abs(k - p) >= 8; })) {
            peaks.push_back(k);
        }
    }
    for (int k = 4; k < nb; ++k) {
        const int rel = ((k - phase) % 8 + 8) % 8;
        if (kickChange[k] > 0 && (rel == 0 || rel == 4) &&
                std::all_of(peaks.begin(), peaks.end(), [k](int p) { return std::abs(k - p) >= 4; })) {
            peaks.push_back(k);
        }
    }
    std::sort(peaks.begin(), peaks.end());
    for (int k : peaks) {
        const bool kick = kickChange[std::max(0, k - 1)] > 0 || kickChange[k] > 0 ||
                (k + 1 < nb && kickChange[k + 1] > 0);
        if (kick || nov[k] >= 0.5 || bc[k] >= 0.35) {
            result.append(barBeat[k]);
        }
    }
    return result;
}

namespace {

// The learned model (testing/sections/learn/learn.py, 12.10.2026)
constexpr int kV3Features = 20;
constexpr double kV3W[kV3Features] = {-0.209382, 0.453735, 0.252804, -0.19666, 0.210246, 0.123065,
        -0.125752, 0.169679, -0.0496278, 0.0465346, -0.119272, -0.0208984, -0.0993343, 0.228287,
        0.211971, -0.0247236, -0.0761221, -0.04336, -0.336709, 0.20421};
constexpr double kV3B = -0.17862991077174878;
constexpr double kV3Mu[kV3Features] = {0.280492, 0.208267, 0.162295, 0.173146, 0.191839, 0.275827,
        0.267643, 0.168424, 0.250137, 0.240638, 0.170458, 0.219792, 0.229267, 0.349417, 0.252799,
        0.128049, 0.0658737, 0.0143942, 0.0143942, 4.58622};
constexpr double kV3Sd[kV3Features] = {0.258823, 0.205962, 0.18109, 0.195467, 0.280045, 0.298463,
        0.354939, 0.281898, 0.292713, 0.332933, 0.27281, 0.264326, 0.316374, 0.358401, 0.434617,
        0.334144, 0.248061, 0.119109, 0.119109, 0.716047};
constexpr double kV3Threshold = 0.5;
constexpr int kV3Gap = 3;
// DJ Mantra (Marko, 13.10.2026): a section only at a big change of energy. The v3
// phrase starts are thinned: the start with the smallest energy change between its
// neighbouring sections (each at most kMajorBars bars) goes, again and again, until
// every one left changes a band by at least kMajorChange (log; the low band x1.5).
// ~8 per song, as many as rekordbox's changes of phrase kind (intro, verse, chorus ...).
constexpr double kMajorChange = 0.5; // level 3
constexpr double kMajorChangeByLevel[5] = {0.8, 0.65, kMajorChange, 0.4, 0.3};
constexpr double kV3ThresholdByLevel[5] = {0.75, 0.62, kV3Threshold, 0.46, 0.43};
// phrases: the model's 4 / 8 / 16-bar prior alone must not make a phrase (a steady
// song at level 5 had one every 4 bars): some change of energy is needed
constexpr double kPhraseMinChange = 0.05;
constexpr int kMajorBars = 8;
constexpr double kMajorWeight[3] = {1.5, 1.0, 1.0};

int levelIndex(int sensitivity) {
    return std::clamp(sensitivity, 1, 5) - 1;
}

double energyChange(const std::vector<Bands>& b3, const std::vector<int>& starts, size_t i) {
    const int nb = static_cast<int>(b3.size());
    const int lo = i > 0 ? starts[i - 1] : 0;
    const int hi = i + 1 < starts.size() ? starts[i + 1] : nb;
    const int k = starts[i];
    const int from = std::max(lo, k - kMajorBars);
    const int to = std::min(hi, k + kMajorBars);
    double best = 0;
    for (int c = 0; c < 3; ++c) {
        double before = 0;
        double after = 0;
        for (int j = from; j < k; ++j) {
            before += b3[j][c] / (k - from);
        }
        for (int j = k; j < to; ++j) {
            after += b3[j][c] / (to - k);
        }
        best = std::max(best,
                kMajorWeight[c] * std::fabs(std::log((after + kFloor) / (before + kFloor))));
    }
    return best;
}

std::vector<int> majorOnly(const std::vector<Bands>& b3,
        std::vector<int> starts,
        double minChange) {
    const int nb = static_cast<int>(b3.size());
    starts.erase(std::remove_if(starts.begin(), starts.end(),
                         [nb](int k) { return k <= 0 || k >= nb; }),
            starts.end());
    const auto score = [&](size_t i) {
        return energyChange(b3, starts, i);
    };
    while (!starts.empty()) {
        size_t weakest = 0;
        double weakestScore = score(0);
        for (size_t i = 1; i < starts.size(); ++i) {
            const double v = score(i);
            if (v < weakestScore) {
                weakestScore = v;
                weakest = i;
            }
        }
        if (weakestScore >= minChange) {
            break;
        }
        starts.erase(starts.begin() + weakest);
    }
    return starts;
}

} // namespace

QString sectionAlgorithmName(SectionAlgorithm algorithm) {
    switch (algorithm) {
    case SectionAlgorithm::kEnergy:
        return QStringLiteral("energy changes");
    case SectionAlgorithm::kPhrases:
        return QStringLiteral("phrases");
    case SectionAlgorithm::kEnergyOnly:
        return QStringLiteral("energy only");
    case SectionAlgorithm::kClassic:
        return QStringLiteral("classic 8-bar");
    case SectionAlgorithm::kRbxport:
        return QStringLiteral("rbxport, named");
    }
    return QString();
}

QList<int> sectionBeatsV3(const std::vector<std::array<double, 3>>& points,
        const std::vector<double>& beats,
        int beatsPerBar,
        const SectionOptions& options,
        QList<double>* strengths) {
    QList<int> result;
    if (beatsPerBar < 1) {
        beatsPerBar = 4;
    }
    if (points.empty() || beats.size() < static_cast<size_t>(16 * beatsPerBar)) {
        return result;
    }
    const auto logBands = [](const Bands& b) {
        return Bands{std::log1p(b[0]), std::log1p(b[1]), std::log1p(b[2])};
    };
    // The downbeat: as v2 (V96: or the one the grid was anchored on, options.downbeat)
    int downbeat = 0;
    double bestChange = -1;
    for (int p = 0; p < beatsPerBar && options.downbeat < 0; ++p) {
        double change = 0;
        Bands previous{};
        bool first = true;
        for (size_t i = p; i + beatsPerBar < beats.size(); i += beatsPerBar) {
            const Bands now = logBands(spanMean(points, beats[i], beats[i + beatsPerBar]));
            if (!first) {
                for (int c = 0; c < 3; ++c) {
                    change += std::fabs(now[c] - previous[c]);
                }
            }
            previous = now;
            first = false;
        }
        if (change > bestChange) {
            bestChange = change;
            downbeat = p;
        }
    }
    if (options.downbeat >= 0) {
        downbeat = options.downbeat % beatsPerBar;
    }
    std::vector<int> barBeat;
    for (size_t i = downbeat; i + beatsPerBar < beats.size(); i += beatsPerBar) {
        barBeat.push_back(static_cast<int>(i));
    }
    const int nb = static_cast<int>(barBeat.size());
    if (nb < 16) {
        return result;
    }
    // Per bar: the bands (0..230 per band's peak) and their quarters
    std::vector<Bands> b3(nb);
    std::vector<std::array<double, 12>> quarters(nb);
    Bands peak{1e-9, 1e-9, 1e-9};
    for (int k = 0; k < nb; ++k) {
        const double from = beats[barBeat[k]];
        const double to = beats[barBeat[k] + beatsPerBar];
        b3[k] = spanMean(points, from, to);
        for (int q = 0; q < 4; ++q) {
            const Bands m = logBands(spanMean(points,
                    from + (to - from) * q / 4,
                    from + (to - from) * (q + 1) / 4));
            for (int c = 0; c < 3; ++c) {
                quarters[k][q * 3 + c] = m[c];
            }
        }
        for (int c = 0; c < 3; ++c) {
            peak[c] = std::max(peak[c], b3[k][c]);
        }
    }
    for (auto& b : b3) {
        for (int c = 0; c < 3; ++c) {
            b[c] = 230 * b[c] / peak[c];
        }
    }
    // The bars' self-similarity (bands + rhythm), z-scored, cosine
    constexpr int kDims = 15;
    std::vector<std::array<double, kDims>> f(nb);
    for (int k = 0; k < nb; ++k) {
        for (int c = 0; c < 3; ++c) {
            f[k][c] = 3 * std::log1p(b3[k][c]);
        }
        for (int i = 0; i < 12; ++i) {
            f[k][3 + i] = quarters[k][i];
        }
    }
    for (int d = 0; d < kDims; ++d) {
        double mean = 0;
        for (int k = 0; k < nb; ++k) {
            mean += f[k][d] / nb;
        }
        double var = 0;
        for (int k = 0; k < nb; ++k) {
            var += (f[k][d] - mean) * (f[k][d] - mean) / nb;
        }
        const double sd = std::sqrt(var) + 1e-6;
        for (int k = 0; k < nb; ++k) {
            f[k][d] = (f[k][d] - mean) / sd;
        }
    }
    for (auto& row : f) {
        double norm = 0;
        for (double v : row) {
            norm += v * v;
        }
        norm = std::sqrt(norm) + 1e-9;
        for (double& v : row) {
            v /= norm;
        }
    }
    std::vector<std::vector<double>> ssm(nb, std::vector<double>(nb));
    for (int i = 0; i < nb; ++i) {
        for (int j = 0; j < nb; ++j) {
            double dot = 0;
            for (int d = 0; d < kDims; ++d) {
                dot += f[i][d] * f[j][d];
            }
            ssm[i][j] = dot;
        }
    }
    const auto nov1 = checkerNovelty(ssm, 1);
    const auto nov2 = checkerNovelty(ssm, 2);
    const auto nov4 = checkerNovelty(ssm, 4);
    const auto nov8 = checkerNovelty(ssm, 8);
    // Band changes over w bars: |log((after + 4) / (before + 4))| per band
    const auto change = [&](int w, int k, int c) {
        if (k < w || k > nb - w) {
            return 0.0;
        }
        double before = 0;
        double after = 0;
        for (int i = 0; i < w; ++i) {
            before += b3[k - w + i][c] / w;
            after += b3[k + i][c] / w;
        }
        return std::fabs(std::log((after + kFloor) / (before + kFloor)));
    };
    std::vector<double> prob(nb);
    for (int k = 0; k < nb; ++k) {
        double x[kV3Features];
        x[0] = nov1[k];
        x[1] = nov2[k];
        x[2] = nov4[k];
        x[3] = nov8[k];
        double c4max = 0;
        for (int c = 0; c < 3; ++c) {
            x[4 + c] = change(1, k, c);
            x[7 + c] = change(2, k, c);
            x[10 + c] = change(4, k, c);
            c4max = std::max(c4max, x[10 + c]);
        }
        x[13] = c4max;
        x[14] = k % 4 == 0 ? 1 : 0;
        x[15] = k % 8 == 0 ? 1 : 0;
        x[16] = k % 16 == 0 ? 1 : 0;
        x[17] = k < 2 ? 1 : 0;
        x[18] = k > nb - 3 ? 1 : 0;
        x[19] = (std::log1p(b3[k][0]) + std::log1p(b3[k][1]) + std::log1p(b3[k][2])) / 3;
        double z = kV3B;
        for (int i = 0; i < kV3Features; ++i) {
            z += kV3W[i] * (x[i] - kV3Mu[i]) / kV3Sd[i];
        }
        prob[k] = 1 / (1 + std::exp(-z));
    }
    std::vector<int> order(nb);
    for (int k = 0; k < nb; ++k) {
        order[k] = k;
    }
    std::stable_sort(order.begin(), order.end(), [&](int a, int b) { return prob[a] > prob[b]; });
    const int level = levelIndex(options.sensitivity);
    const double threshold = options.algorithm == SectionAlgorithm::kPhrases
            ? kV3ThresholdByLevel[level]
            : kV3Threshold;
    std::vector<int> peaks;
    for (int k : order) {
        if (prob[k] < threshold) {
            break;
        }
        if (std::all_of(peaks.begin(), peaks.end(), [k](int p) { return std::abs(k - p) >= kV3Gap; })) {
            peaks.push_back(k);
        }
    }
    std::sort(peaks.begin(), peaks.end());
    if (options.algorithm == SectionAlgorithm::kEnergyOnly) {
        peaks.clear();
        for (int k = 4; k < nb; k += 4) {
            peaks.push_back(k);
        }
    }
    if (options.algorithm != SectionAlgorithm::kPhrases) {
        peaks = majorOnly(b3, peaks, kMajorChangeByLevel[level]);
    } else {
        peaks.erase(std::remove_if(peaks.begin(), peaks.end(), [nb](int k) { return k <= 0 || k >= nb; }),
                peaks.end());
        std::vector<int> kept;
        for (size_t i = 0; i < peaks.size(); ++i) {
            if (energyChange(b3, peaks, i) >= kPhraseMinChange) {
                kept.push_back(peaks[i]);
            }
        }
        peaks = kept;
    }
    for (size_t i = 0; i < peaks.size(); ++i) {
        result.append(barBeat[peaks[i]]);
        if (strengths) {
            strengths->append(energyChange(b3, peaks, i));
        }
    }
    return result;
}

SectionAnalysis analyseSections(const std::vector<std::array<double, 3>>& points,
        const std::vector<double>& beats,
        int beatsPerBar,
        const SectionOptions& options,
        sections::Vocabulary known) {
    SectionAnalysis out;
    out.vocabulary = known;
    if (beatsPerBar < 1) {
        beatsPerBar = 4;
    }
    SectionOptions v3 = options;
    if (v3.algorithm == SectionAlgorithm::kRbxport) {
        v3.algorithm = SectionAlgorithm::kEnergy; // no named sections for this song: the default before
    }
    const QList<int> found = options.algorithm == SectionAlgorithm::kClassic
            ? sectionBeatsV2(points, beats, beatsPerBar)
            : sectionBeatsV3(points, beats, beatsPerBar, v3, &out.strengths);
    if (found.isEmpty()) {
        return out;
    }
    // V91: the names of Marko's page (src/analyzer/sectionnames.h), from the waveform: per bar of
    // the sections' downbeats the level, the low band at the beats (the kick) and the highs, in dB
    const size_t phase = options.downbeat >= 0
            ? static_cast<size_t>(options.downbeat % beatsPerBar)
            : static_cast<size_t>(found.first()) % beatsPerBar;
    std::vector<sections::Bar> bars;
    std::vector<size_t> barBeat;
    const auto db = [](double v) { return 20.0 * std::log10(v + 1.0); };
    const long count = static_cast<long>(points.size());
    const auto lowMax = [&](long from, long to) {
        double best = 0;
        for (long k = std::max(0L, from); k <= std::min(count - 1, to); ++k) {
            best = std::max(best, points[k][0]);
        }
        return best;
    };
    const auto lowMin = [&](long from, long to) {
        double best = 1e9;
        for (long k = std::max(0L, from); k <= std::min(count - 1, to); ++k) {
            best = std::min(best, points[k][0]);
        }
        return best > 1e8 ? 0.0 : best;
    };
    const auto lowAt = [&](double point) {
        const long centre = std::lround(point);
        return lowMax(centre - 2, centre + 2);
    };
    for (size_t b = phase; b + beatsPerBar < beats.size(); b += beatsPerBar) {
        const size_t from = static_cast<size_t>(std::max(0.0, beats[b]));
        const size_t to = std::min(points.size(), static_cast<size_t>(beats[b + beatsPerBar]));
        double sum = 0, low = 0, mid = 0, high = 0, kick = 0;
        for (size_t k = from; k < to; ++k) {
            sum += (points[k][0] + points[k][1] + points[k][2]) / 3.0;
            low += points[k][0];
            mid += points[k][1];
            high += points[k][2];
        }
        const double n = static_cast<double>(std::max<size_t>(1, to - from));
        // V96: the low band's peak at each beat (and how it rises into it, and between the beats):
        // four on the floor = the four beats alike
        double weakest = 1e9;
        double strongestBeat = -1e9, weakestBeat = 1e9, onBeat = 0, offBeat = 0;
        for (int k = 0; k < beatsPerBar; ++k) {
            kick += lowAt(beats[b + k]);
            const long at = std::lround(beats[b + k]);
            const double peak = lowMax(at - 2, at + 8);
            const double before = lowMin(at - 12, at - 2);
            weakest = std::min(weakest, db(peak) - db(before));
            strongestBeat = std::max(strongestBeat, db(peak));
            weakestBeat = std::min(weakestBeat, db(peak));
            onBeat += db(peak) / beatsPerBar;
            if (b + k + 1 < beats.size()) {
                const long half = std::lround((beats[b + k] + beats[b + k + 1]) / 2);
                offBeat += db(lowMax(half - 2, half + 8)) / beatsPerBar;
            }
        }
        sections::Bar bar;
        bar.energy = db(sum / n);
        bar.kick = db(kick / beatsPerBar);
        bar.high = db(high / n);
        bar.low = db(low / n);
        bar.mid = db(mid / n);
        bar.even = weakestBeat - strongestBeat;
        bar.steady = bar.even > -kEvenDb ? 1.0 : 0.0; // four on the floor
        bar.rise = weakest;
        bar.off = offBeat - onBeat;
        bars.push_back(bar);
        barBeat.push_back(b);
    }
    std::vector<size_t> startBars;
    for (int index : found) {
        if (index >= static_cast<int>(phase)) {
            startBars.push_back((static_cast<size_t>(index) - phase) / beatsPerBar);
        }
    }
    out.bars = bars;
    out.barBeat = barBeat;
    out.foundBars = startBars;
    if (options.vocabularies && out.vocabulary == sections::Vocabulary::kAuto) {
        out.vocabulary = sections::decideVocabulary(bars);
    }
    if (!options.vocabularies) {
        out.vocabulary = sections::Vocabulary::kAuto;
    }
    // V96: the intro and the outro. The intro ends at the biggest step up of the low + mid bands in
    // the first 8 bars; the outro starts at the biggest step down in bars n-12 .. n-4 (the last bars
    // are the fade). Measured on 144 of Marko's songs against rekordbox: intro end within a bar 56
    // (before 28), outro start 30 of 100 (before 17). A finder's change within a bar of it stays.
    size_t introEnd = 0;
    size_t outroStart = 0;
    if (options.introOutro && bars.size() >= 16) {
        const auto bandsAt = [&](size_t bar) {
            return bars[bar].low + bars[bar].mid;
        };
        double best = 0;
        for (size_t bar = 1; bar < std::min<size_t>(kIntroSearchBars, bars.size() - 1); ++bar) {
            const double step = bandsAt(bar) - bandsAt(bar - 1);
            if (step > best) {
                best = step;
                introEnd = bar;
            }
        }
        best = 0;
        const size_t n = bars.size();
        for (size_t bar = n > kOutroSearchBars ? n - kOutroSearchBars : 1; bar + kOutroSkipBars <= n; ++bar) {
            const double step = bandsAt(bar - 1) - bandsAt(bar);
            if (step > best) {
                best = step;
                outroStart = bar;
            }
        }
        for (size_t bar : {introEnd, outroStart}) {
            if (bar > 0 && std::all_of(startBars.begin(), startBars.end(), [bar](size_t s) {
                    return (s > bar ? s - bar : bar - s) > 1;
                })) {
                startBars.push_back(bar);
            }
        }
        std::sort(startBars.begin(), startBars.end());
    }
    auto named = sections::name(bars, startBars, out.vocabulary);
    if (introEnd > 0 || outroStart > 0) {
        for (auto& [bar, name] : named) {
            if (introEnd > 0 && bar + 1 < introEnd) {
                name = "INTRO";
            }
            if (outroStart > 0 && bar + 1 >= outroStart) {
                name = "OUTRO";
            }
        }
        named = sections::mergeNeighbours(named, out.vocabulary);
    }
    for (const auto& [bar, name] : named) {
        if (bar < barBeat.size()) {
            out.beats.append(bar == 0 ? -1 : static_cast<int>(barBeat[bar])); // -1: the song's start
            out.names.append(QString::fromStdString(name));
        }
    }
    return out;
}

#ifndef DJMANTRA_SECTIONS_BENCH
QList<mixxx::audio::FramePos> detectSections(const Waveform& waveform,
        const mixxx::BeatsPointer& pBeats,
        mixxx::audio::FramePos one,
        int beatsPerBar,
        mixxx::audio::FramePos trackEnd,
        const SectionOptions& options,
        QList<double>* strengths,
        QStringList* names,
        sections::Vocabulary* vocabulary) {
    Q_UNUSED(one); // v2 finds the downbeat and the phrase "1" itself
    QList<mixxx::audio::FramePos> result;
    const int size = waveform.getDataSize();
    const double ratio = waveform.getAudioVisualRatio();
    if (!pBeats || !trackEnd.isValid() || size <= 1 || ratio <= 0 ||
            waveform.getCompletion() < size) {
        return result;
    }
    // The waveform's points, both channels (even and odd) as one
    std::vector<std::array<double, 3>> points(size / 2);
    for (int k = 0; k < size / 2; ++k) {
        points[k] = {(waveform.getLow(2 * k) + waveform.getLow(2 * k + 1)) / 2.0,
                (waveform.getMid(2 * k) + waveform.getMid(2 * k + 1)) / 2.0,
                (waveform.getHigh(2 * k) + waveform.getHigh(2 * k + 1)) / 2.0};
    }
    // Every beat of the grid, in frames and in points
    std::vector<mixxx::audio::FramePos> beatFrames;
    std::vector<double> beats;
    auto beat = pBeats->firstBeat();
    int guard = 0;
    while (beat.isValid() && beat < trackEnd && guard++ < 100000) {
        beatFrames.push_back(beat);
        beats.push_back(beat.value() / ratio);
        const auto next = pBeats->findNextBeat(beat + 1);
        if (!next.isValid() || next <= beat) {
            break;
        }
        beat = next;
    }
    SectionOptions used = options;
    if (used.downbeat == kDownbeatFromGrid) {
        // V96: the "1" is the grid's anchor (rbxport anchors its constant grid on the first
        // downbeat); the finder's own vote put sections 2 beats off on Marko's songs
        used.downbeat = -1;
        if (pBeats->hasConstantTempo() && !beatFrames.empty() && beatsPerBar > 0) {
            const auto marker = pBeats->getLastMarkerPosition();
            size_t closest = 0;
            for (size_t i = 1; i < beatFrames.size(); ++i) {
                if (std::fabs(beatFrames[i].value() - marker.value()) <
                        std::fabs(beatFrames[closest].value() - marker.value())) {
                    closest = i;
                }
            }
            used.downbeat = static_cast<int>(closest % beatsPerBar);
        }
    }
    const SectionAnalysis analysis = analyseSections(points,
            beats,
            beatsPerBar,
            used,
            vocabulary ? *vocabulary : sections::Vocabulary::kAuto);
    if (vocabulary) {
        *vocabulary = analysis.vocabulary;
    }
    if (strengths) {
        *strengths = analysis.strengths;
    }
    for (int i = 0; i < analysis.beats.size(); ++i) {
        const int index = analysis.beats[i];
        result.append(index < 0 ? mixxx::audio::kStartFramePos : beatFrames[index]);
        if (names) {
            names->append(analysis.names[i]);
        }
    }
    return result;
}
#endif

namespace {

QMutex s_sectionsMutex;
QHash<QString, QList<double>> s_sections;

} // namespace

void publishSections(const QString& group, const QList<double>& fractions) {
    const QMutexLocker locker(&s_sectionsMutex);
    s_sections.insert(group, fractions);
}

QList<double> publishedSections(const QString& group) {
    const QMutexLocker locker(&s_sectionsMutex);
    return s_sections.value(group);
}

namespace {

QHash<QString, QStringList> s_sectionNames;

QString namedSectionsFile(const QString& trackLocation, const QString& suffix = QStringLiteral(".json")) {
    const QString hash = QString::fromLatin1(
            QCryptographicHash::hash(trackLocation.toUtf8(), QCryptographicHash::Md5).toHex());
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) +
            QStringLiteral("/sections/") + hash + suffix;
}

QString editedSuffix() {
    return QStringLiteral(".edit.json");
}

void writeSections(const QString& path, const QString& trackLocation, const QList<NamedSection>& sections) {
    QDir().mkpath(QFileInfo(path).absolutePath());
    QJsonArray list;
    for (const auto& section : sections) {
        list.append(QJsonArray{section.secs, section.name, section.bars});
    }
    QSaveFile file(path);
    if (file.open(QIODevice::WriteOnly)) {
        file.write(QJsonDocument(QJsonObject{{QStringLiteral("location"), trackLocation},
                                         {QStringLiteral("sections"), list}})
                           .toJson(QJsonDocument::Compact));
        file.commit();
    }
}

QList<NamedSection> readSections(const QString& path, const QString& trackLocation) {
    QList<NamedSection> sections;
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        return sections;
    }
    const QJsonObject object = QJsonDocument::fromJson(file.readAll()).object();
    if (object.value(QStringLiteral("location")).toString() != trackLocation) {
        return sections;
    }
    for (const auto& item : object.value(QStringLiteral("sections")).toArray()) {
        const QJsonArray entry = item.toArray();
        sections.append({entry.at(0).toDouble(), entry.at(1).toString(), entry.at(2).toInt()});
    }
    return sections;
}

} // namespace

void saveEditedSections(const QString& trackLocation, const QList<NamedSection>& sections) {
    writeSections(namedSectionsFile(trackLocation, editedSuffix()), trackLocation, sections);
}

QList<NamedSection> loadEditedSections(const QString& trackLocation) {
    return readSections(namedSectionsFile(trackLocation, editedSuffix()), trackLocation);
}

bool hasEditedSections(const QString& trackLocation) {
    return QFileInfo::exists(namedSectionsFile(trackLocation, editedSuffix()));
}

void clearEditedSections(const QString& trackLocation) {
    QFile::remove(namedSectionsFile(trackLocation, editedSuffix()));
}

sections::Vocabulary loadVocabulary(const QString& trackLocation) {
    QFile file(namedSectionsFile(trackLocation, QStringLiteral(".vocabulary")));
    if (!file.open(QIODevice::ReadOnly)) {
        return sections::Vocabulary::kAuto;
    }
    const QByteArray word = file.readAll().trimmed();
    if (word == "club") {
        return sections::Vocabulary::kClub;
    }
    if (word == "song") {
        return sections::Vocabulary::kSong;
    }
    return sections::Vocabulary::kAuto;
}

void saveVocabulary(const QString& trackLocation, sections::Vocabulary vocabulary) {
    if (vocabulary == sections::Vocabulary::kAuto) {
        return;
    }
    const QString path = namedSectionsFile(trackLocation, QStringLiteral(".vocabulary"));
    QDir().mkpath(QFileInfo(path).absolutePath());
    QSaveFile file(path);
    if (file.open(QIODevice::WriteOnly)) {
        file.write(sections::vocabularyName(vocabulary));
        file.commit();
    }
}

void saveNamedSections(const QString& trackLocation, const QList<NamedSection>& sections) {
    const QString path = namedSectionsFile(trackLocation);
    QDir().mkpath(QFileInfo(path).absolutePath());
    QJsonArray list;
    for (const auto& section : sections) {
        list.append(QJsonArray{section.secs, section.name, section.bars});
    }
    QSaveFile file(path);
    if (file.open(QIODevice::WriteOnly)) {
        file.write(QJsonDocument(QJsonObject{{QStringLiteral("location"), trackLocation},
                                         {QStringLiteral("sections"), list}})
                           .toJson(QJsonDocument::Compact));
        file.commit();
    }
}

QList<NamedSection> loadNamedSections(const QString& trackLocation) {
    QList<NamedSection> sections;
    QFile file(namedSectionsFile(trackLocation));
    if (!file.open(QIODevice::ReadOnly)) {
        return sections;
    }
    const QJsonObject object = QJsonDocument::fromJson(file.readAll()).object();
    if (object.value(QStringLiteral("location")).toString() != trackLocation) {
        return sections;
    }
    for (const auto& item : object.value(QStringLiteral("sections")).toArray()) {
        const QJsonArray entry = item.toArray();
        sections.append({entry.at(0).toDouble(), entry.at(1).toString(), entry.at(2).toInt()});
    }
    return sections;
}

bool hasNamedSections(const QString& trackLocation) {
    return QFileInfo::exists(namedSectionsFile(trackLocation));
}

void publishSectionNames(const QString& group, const QStringList& names) {
    const QMutexLocker locker(&s_sectionsMutex);
    s_sectionNames.insert(group, names);
}

QStringList publishedSectionNames(const QString& group) {
    const QMutexLocker locker(&s_sectionsMutex);
    return s_sectionNames.value(group);
}

} // namespace djmantra
