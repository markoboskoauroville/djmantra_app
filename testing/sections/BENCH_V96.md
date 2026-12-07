# Section finder bench, V96 (7.12.2026)

tools/analysis/sections_bench (the app's finder offline: rbxport grid, the Android waveform bands emulated) on Marko's test songs, run by the private repo djmantra-test-songs (workflow Sections bench, run 47799558902), scored by tools/analysis/sections_score.py against rekordbox 7's phrases (testing/sections/rekordbox.json). 'before' = V95; 'after' = V96. The emulated waveform is close to the phone's, not identical: on Mwaki and Toxic the bench gave the phone's sections, on Leave The World Behind it did not.

144 songs (rekordbox.json with audio and a tempo)

| variant | parts/song | within 1 beat P / R / F1 | within 1 bar P / R / F1 | every phrase R (bar) | median offset (beats) | label accuracy (named time) | named | intro end ±1 bar | outro start ±1 bar | club / song |
|---|---|---|---|---|---|---|---|---|---|---|
| before | 4.3 |  31.1 % /  14.4 % / 0.20 |  48.2 % /  22.3 % / 0.30 |  16.1 % | -0.00 |  42.9 % | 100.0 % | 28 / 144 | 17 / 100 | auto 144 |
|  offsets (beats: count) | -4: 7, -3: 19, -2: 16, -1: 22, +0: 153, +1: 42, +2: 17, +3: 12, +4: 8 |||||||||||
| downbeat_from_grid | 4.3 |  36.1 % /  16.9 % / 0.23 |  47.6 % /  22.3 % / 0.30 |  16.2 % | +0.00 |  42.7 % | 100.0 % | 29 / 144 | 16 / 100 | auto 144 |
|  offsets (beats: count) | -4: 9, -3: 11, -2: 15, -1: 13, +0: 190, +1: 34, +2: 10, +3: 9, +4: 6 |||||||||||
| vocabulary | 6.6 |  28.9 % /  20.8 % / 0.24 |  45.7 % /  32.8 % / 0.38 |  25.7 % | +0.00 |  45.5 % |  74.1 % | 28 / 144 | 17 / 100 | club 102 song 42 |
|  offsets (beats: count) | -4: 12, -3: 31, -2: 23, -1: 31, +0: 219, +1: 59, +2: 33, +3: 16, +4: 12 |||||||||||
| vocabulary_intro_outro | 7.1 |  27.9 % /  21.3 % / 0.24 |  45.2 % /  34.5 % / 0.39 |  27.3 % | +0.00 |  48.1 % |  75.5 % | 53 / 144 | 33 / 100 | club 102 song 42 |
|  offsets (beats: count) | -4: 13, -3: 33, -2: 28, -1: 32, +0: 224, +1: 63, +2: 32, +3: 20, +4: 14 |||||||||||
| after | 7.0 |  33.2 % /  25.0 % / 0.28 |  45.4 % /  34.1 % / 0.39 |  26.9 % | -0.00 |  48.0 % |  75.4 % | 56 / 144 | 30 / 100 | club 101 song 43 |
|  offsets (beats: count) | -4: 21, -3: 14, -2: 25, -1: 21, +0: 281, +1: 46, +2: 21, +3: 12, +4: 13 |||||||||||
| rbxport (V91 option) | 5.4 |  20.8 % /  12.2 % / 0.15 |  31.8 % /  18.6 % / 0.23 |  15.4 % | +0.00 |  42.4 % | 100.0 % | 11 / 144 | 11 / 100 | - 144 |
|  offsets (beats: count) | -4: 12, -3: 5, -2: 17, -1: 14, +0: 145, +1: 13, +2: 8, +3: 11, +4: 22 |||||||||||
