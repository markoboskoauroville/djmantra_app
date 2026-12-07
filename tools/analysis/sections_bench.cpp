// V96: the app's section finder run offline on a decoded song, as on the phone: rbxport's grid (the
// app's default: one tempo anchored on the first downbeat), the waveform's three bands as the
// Android build makes them (Bessel-4 filters at 200 / 2500 Hz, 441 points a second, the peak of each
// point, the highs ^0.632, 0..255; the filters here are biquad cascades, close to Mixxx's fidlib
// ones), then djmantra::analyseSections in several variants. Prints JSON.
// Reads 32-bit float stereo samples (ffmpeg -f f32le -ac 2). Build: tools/analysis/sections_bench.sh
// Usage: sections_bench samples.f32 rate
#include <QString>
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <vector>

#include "analyzer/rbxanalysis.h"
#include "analyzer/sectionnames.h"
#include "engine/controls/sectiondetector.h"

namespace {

struct Biquad {
    double b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0;
    double x1 = 0, x2 = 0, y1 = 0, y2 = 0;
    double run(double x) {
        const double y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
        x2 = x1;
        x1 = x;
        y2 = y1;
        y1 = y;
        return y;
    }
};

// RBJ cookbook low / high pass (the bilinear transform of one analog 2nd-order section)
Biquad section(bool high, double f0, double q, double rate) {
    const double w = 2 * M_PI * f0 / rate;
    const double alpha = std::sin(w) / (2 * q);
    const double c = std::cos(w);
    const double a0 = 1 + alpha;
    Biquad b;
    if (high) {
        b.b0 = (1 + c) / 2 / a0;
        b.b1 = -(1 + c) / a0;
        b.b2 = (1 + c) / 2 / a0;
    } else {
        b.b0 = (1 - c) / 2 / a0;
        b.b1 = (1 - c) / a0;
        b.b2 = (1 - c) / 2 / a0;
    }
    b.a1 = -2 * c / a0;
    b.a2 = (1 - alpha) / a0;
    return b;
}

// 4th-order Bessel (-3 dB at fc): two sections, Q 0.5219 / 0.8055 at fc x 1.4192 / 1.5912 (low
// pass) or fc / 1.4192 / fc / 1.5912 (high pass)
struct Bessel4 {
    Biquad s[2];
    Bessel4(bool high, double fc, double rate) {
        const double q[2] = {0.5219, 0.8055};
        const double k[2] = {1.4192, 1.5912};
        for (int i = 0; i < 2; ++i) {
            s[i] = section(high, high ? fc / k[i] : fc * k[i], q[i], rate);
        }
    }
    double run(double x) {
        return s[1].run(s[0].run(x));
    }
};

void printVariant(const char* label,
        const djmantra::SectionAnalysis& a,
        const std::vector<double>& beatSecs,
        bool comma) {
    std::printf("\"%s\":{\"vocabulary\":\"%s\",\"sections\":[", label, djmantra::sections::vocabularyName(a.vocabulary));
    for (int i = 0; i < a.beats.size(); ++i) {
        const double secs = a.beats[i] < 0 ? 0.0 : beatSecs[a.beats[i]];
        std::printf("%s[%.3f,\"%s\"]", i ? "," : "", secs, a.names[i].toStdString().c_str());
    }
    std::printf("]}%s", comma ? "," : "");
}

} // namespace

int main(int argc, char** argv) {
    if (argc < 3) {
        std::fprintf(stderr, "usage: sections_bench samples.f32 rate\n");
        return 2;
    }
    FILE* f = std::fopen(argv[1], "rb");
    if (!f) {
        return 1;
    }
    const int rate = std::atoi(argv[2]);
    std::vector<float> stereo;
    float buffer[65536];
    size_t n;
    while ((n = std::fread(buffer, sizeof(float), 65536, f)) > 0) {
        stereo.insert(stereo.end(), buffer, buffer + n);
    }
    std::fclose(f);
    const size_t frames = stereo.size() / 2;
    std::vector<float> mono(frames);
    for (size_t i = 0; i < frames; ++i) {
        mono[i] = 0.5f * (stereo[2 * i] + stereo[2 * i + 1]);
    }
    const auto r = djmantra::rbx::analyse(mono.data(), mono.size(), rate);
    if (r.bpm <= 0 || r.beats.empty()) {
        std::printf("{\"bpm\":0}\n");
        return 0;
    }
    // The app's grid: Beats::fromConstTempo(first downbeat, bpm), from the anchor to the end
    const double anchor = r.beats[std::min<size_t>(r.firstDownbeat, r.beats.size() - 1)];
    const double period = 60.0 / r.bpm;
    const double duration = static_cast<double>(frames) / rate;
    // The waveform's points (AnalyzerWaveform, Android: djay bands)
    const double ratio = rate / 441.0;
    std::vector<std::array<double, 3>> points;
    {
        Bessel4 low[2] = {Bessel4(false, 200, rate), Bessel4(false, 200, rate)};
        Bessel4 midHp[2] = {Bessel4(true, 200, rate), Bessel4(true, 200, rate)};
        Bessel4 midLp[2] = {Bessel4(false, 2500, rate), Bessel4(false, 2500, rate)};
        Bessel4 high[2] = {Bessel4(true, 2500, rate), Bessel4(true, 2500, rate)};
        double peak[2][3] = {};
        double position = 0;
        for (size_t i = 0; i < frames; ++i) {
            for (int c = 0; c < 2; ++c) {
                const double x = stereo[2 * i + c];
                peak[c][0] = std::max(peak[c][0], std::fabs(low[c].run(x)));
                peak[c][1] = std::max(peak[c][1], std::fabs(midLp[c].run(midHp[c].run(x))));
                peak[c][2] = std::max(peak[c][2], std::fabs(high[c].run(x)));
            }
            position += 1;
            if (std::fmod(position, ratio) < 1) {
                std::array<double, 3> p{};
                for (int c = 0; c < 2; ++c) {
                    p[0] += std::min(255.0, 255.0 * peak[c][0] + 0.5) / 2;
                    p[1] += std::min(255.0, 255.0 * peak[c][1] + 0.5) / 2;
                    p[2] += std::min(255.0, 255.0 * (peak[c][2] > 0 ? std::pow(peak[c][2], 0.632) : 0.0) + 0.5) / 2;
                    peak[c][0] = peak[c][1] = peak[c][2] = 0;
                }
                // the stored bytes are whole numbers
                for (auto& v : p) {
                    v = std::floor(v);
                }
                points.push_back(p);
            }
        }
    }
    std::vector<double> beatSecs;
    std::vector<double> beats;
    for (double t = anchor; t < duration; t += period) {
        beatSecs.push_back(t);
        beats.push_back(t * 441.0);
    }
    std::printf("{\"bpm\":%.4f,\"anchor\":%.4f,\"duration\":%.3f,", r.bpm, anchor, duration);
    djmantra::SectionOptions before;
    before.downbeat = -1;
    before.vocabularies = false;
    before.introOutro = false;
    djmantra::SectionOptions onGrid = before;
    onGrid.downbeat = 0;
    djmantra::SectionOptions words = before;
    words.vocabularies = true;
    djmantra::SectionOptions intros = words;
    intros.introOutro = true;
    djmantra::SectionOptions after = intros;
    after.downbeat = 0;
    const auto grid = djmantra::analyseSections(points, beats, 4, onGrid);
    // the bars the names are made from (downbeat from the grid), for tuning offline
    std::printf("\"bars\":{\"start\":[");
    for (size_t i = 0; i < grid.barBeat.size(); ++i) {
        std::printf("%s%.3f", i ? "," : "", beatSecs[grid.barBeat[i]]);
    }
    const auto column = [&](const char* label, auto get) {
        std::printf("],\"%s\":[", label);
        for (size_t i = 0; i < grid.bars.size(); ++i) {
            std::printf("%s%.2f", i ? "," : "", get(grid.bars[i]));
        }
    };
    column("energy", [](const djmantra::sections::Bar& b) { return b.energy; });
    column("kick", [](const djmantra::sections::Bar& b) { return b.kick; });
    column("high", [](const djmantra::sections::Bar& b) { return b.high; });
    column("low", [](const djmantra::sections::Bar& b) { return b.low; });
    column("mid", [](const djmantra::sections::Bar& b) { return b.mid; });
    column("steady", [](const djmantra::sections::Bar& b) { return b.steady; });
    column("rise", [](const djmantra::sections::Bar& b) { return b.rise; });
    column("even", [](const djmantra::sections::Bar& b) { return b.even; });
    column("off", [](const djmantra::sections::Bar& b) { return b.off; });
    std::printf("],\"found\":[");
    for (size_t i = 0; i < grid.foundBars.size(); ++i) {
        std::printf("%s%zu", i ? "," : "", grid.foundBars[i]);
    }
    std::printf("]},");
    std::printf("\"variants\":{");
    printVariant("before", djmantra::analyseSections(points, beats, 4, before), beatSecs, true);
    printVariant("downbeat_from_grid", grid, beatSecs, true);
    printVariant("vocabulary", djmantra::analyseSections(points, beats, 4, words), beatSecs, true);
    printVariant("vocabulary_intro_outro", djmantra::analyseSections(points, beats, 4, intros), beatSecs, true);
    printVariant("after", djmantra::analyseSections(points, beats, 4, after), beatSecs, false);
    std::printf("},\"rbxport\":[");
    for (size_t i = 0; i < r.sections.size(); ++i) {
        std::printf("%s[%.3f,\"%s\"]", i ? "," : "", r.sections[i].secs, r.sections[i].name.c_str());
    }
    std::printf("]}\n");
    return 0;
}
