#!/usr/bin/env python3
"""V96: scores tools/analysis/sections_bench's results (one JSON per song) against rekordbox 7's
phrases of Marko's test songs (testing/sections/rekordbox.json).

- boundaries: rekordbox's MAJOR changes (the phrase kind changes: Intro -> Verse, Verse -> Chorus,
  not Verse 1 -> Verse 2) against ours (every part start but the song's start); one to one, the
  closest first; hit within 1 beat and within 1 bar (rekordbox's tempo); precision, recall, F1.
  Also the signed offset of the hits within a bar (beats; + = ours late) and rekordbox's every
  phrase start as a second reference (recall only)
- labels: both mapped to Intro / Verse / Chorus / Bridge / Outro (ours: MAIN, VERSE -> Verse;
  DROP, CHORUS -> Chorus; BREAKDOWN, BUILD-UP, BRIDGE -> Bridge; theirs: Up, Down -> Bridge), the
  share of the song's time where they agree, over the time we name (PART A / B / C and AMBIENT are
  not a claim: "coverage" is the share we name)
- intros: songs whose rekordbox analysis starts with an Intro: our first non-INTRO start within
  1 bar of theirs
rekordbox's clock runs ~50 ms after ffmpeg's on these MP3s (tools/analysis/rbx_compare.py).
Usage: sections_score.py RESULTS_DIR [OUT.md]"""
import json, os, re, sys
from collections import Counter, defaultdict
import statistics

here = os.path.dirname(os.path.abspath(__file__))
ref = json.load(open(os.path.join(here, '..', '..', 'testing', 'sections', 'rekordbox.json')))
results = sys.argv[1]
OFFSET = 0.05

OURS = {'INTRO': 'Intro', 'OUTRO': 'Outro', 'MAIN': 'Verse', 'VERSE': 'Verse', 'DROP': 'Chorus',
        'CHORUS': 'Chorus', 'BREAKDOWN': 'Bridge', 'BUILD-UP': 'Bridge', 'BRIDGE': 'Bridge'}
THEIRS = {'Intro': 'Intro', 'Outro': 'Outro', 'Verse': 'Verse', 'Chorus': 'Chorus', 'Bridge': 'Bridge',
          'Up': 'Bridge', 'Down': 'Bridge'}


def base(kind):
    return re.sub(r'\s*\d+$', '', kind)


def match(ours, theirs, tol):
    pairs = sorted((abs(a - b), i, j) for i, a in enumerate(ours) for j, b in enumerate(theirs) if abs(a - b) <= tol)
    used_i, used_j, hits = set(), set(), []
    for d, i, j in pairs:
        if i in used_i or j in used_j:
            continue
        used_i.add(i)
        used_j.add(j)
        hits.append(ours[i] - theirs[j])
    return hits


def label_at(parts, t):
    name = parts[0][1]
    for s, n in parts:
        if s <= t + 1e-6:
            name = n
    return name


variants = None
tot = defaultdict(lambda: Counter())
offsets = defaultdict(list)
vocab = defaultdict(Counter)
songs = 0
for fn in sorted(os.listdir(results)):
    if not fn.endswith('.json'):
        continue
    name = fn[:-5]
    if name not in ref:
        continue
    r = json.load(open(os.path.join(results, fn)))
    if not r.get('bpm'):
        continue
    songs += 1
    rb = ref[name]
    beat = 60.0 / rb['bpm']
    ph = [(p['s'] - OFFSET, base(p['kind'])) for p in rb['phrases']]
    major = [s for k, (s, kind) in enumerate(ph) if k > 0 and kind != ph[k - 1][1]]
    every = [s for s, _ in ph[1:]]
    end = r['duration']
    theirs_parts = [(0.0, THEIRS.get(ph[0][1], ph[0][1]))] + [(s, THEIRS.get(k, k)) for s, k in ph[1:]]
    allv = dict(r['variants'])
    allv['rbxport (V91 option)'] = {'vocabulary': '-', 'sections': r.get('rbxport', [])}
    variants = list(allv)
    for v, res in allv.items():
        secs = res['sections']
        if not secs:
            continue
        vocab[v][res['vocabulary']] += 1
        ours = [s for s, _ in secs if s > 0.5]
        t = tot[v]
        t['ours'] += len(ours)
        t['major'] += len(major)
        t['every'] += len(every)
        for tolname, tol in (('beat', beat), ('bar', 4 * beat)):
            t['hit_' + tolname] += len(match(ours, major, tol))
            t['every_' + tolname] += len(match(ours, every, tol))
        offsets[v] += [h / beat for h in match(ours, major, 4 * beat)]
        ourparts = [(0.0 if k == 0 else s, n) for k, (s, n) in enumerate(secs)]
        step = 0.25
        x = 0.0
        while x < end:
            o = label_at(ourparts, x)
            th = label_at(theirs_parts, x)
            t['time'] += step
            if o in OURS:
                t['claimed'] += step
                t['agree'] += step if OURS[o] == th else 0
            x += step
        if ph[0][1] == 'Intro':
            intro_end = next((s for s, k in ph if k != 'Intro'), None)
            if intro_end is not None:
                t['intros'] += 1
                our_end = next((s for s, n in secs if n != 'INTRO'), 0.0)
                if secs[0][1] != 'INTRO':
                    our_end = 0.0
                t['intro_bar'] += abs(our_end - intro_end) <= 4 * beat
        if ph[-1][1] == 'Outro':
            outro = next(s for s, k in reversed(ph) if k != 'Outro')
            outro_start = next((s for s, k in ph if s > outro and k == 'Outro'), None)
            if outro_start is not None:
                t['outros'] += 1
                ours_outro = next((s for s, n in reversed(secs) if n == 'OUTRO'), None)
                t['outro_bar'] += ours_outro is not None and abs(ours_outro - outro_start) <= 4 * beat


def pct(a, b):
    return '%5.1f %%' % (100.0 * a / b) if b else '  -  '


def f1(h, o, m):
    p = h / o if o else 0
    r = h / m if m else 0
    return 2 * p * r / (p + r) if p + r else 0


lines = ['| variant | parts/song | within 1 beat P / R / F1 | within 1 bar P / R / F1 | every phrase R (bar) | '
         'median offset (beats) | label accuracy (named time) | named | intro end ±1 bar | outro start ±1 bar | club / song |',
         '|---|---|---|---|---|---|---|---|---|---|---|']
for v in variants or []:
    t = tot[v]
    o = offsets[v]
    lines.append('| %s | %.1f | %s / %s / %.2f | %s / %s / %.2f | %s | %s | %s | %s | %s | %s | %s |' % (
        v, t['ours'] / max(songs, 1),
        pct(t['hit_beat'], t['ours']), pct(t['hit_beat'], t['major']), f1(t['hit_beat'], t['ours'], t['major']),
        pct(t['hit_bar'], t['ours']), pct(t['hit_bar'], t['major']), f1(t['hit_bar'], t['ours'], t['major']),
        pct(t['every_bar'], t['every']),
        ('%+.2f' % statistics.median(o)) if o else '-',
        pct(t['agree'], t['claimed']), pct(t['claimed'], t['time']),
        '%d / %d' % (t['intro_bar'], t['intros']), '%d / %d' % (t['outro_bar'], t['outros']),
        ' '.join('%s %d' % kv for kv in sorted(vocab[v].items()))))
    hist = Counter(round(x) for x in o)
    lines.append('|  offsets (beats: count) | ' + ', '.join('%+d: %d' % (k, hist[k]) for k in sorted(hist)) + ' |||||||||||')
text = '%d songs (rekordbox.json with audio and a tempo)\n\n' % songs + '\n'.join(lines) + '\n'
print(text)
if len(sys.argv) > 2:
    open(sys.argv[2], 'w').write(text)
