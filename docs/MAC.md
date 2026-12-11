# DJ Mantra for Mac (Swift, `mac/`)

**One app (Marko, 11.12.2026): "From now on it is one app, one app, not separate app."** DJ Mantra is ONE app in this repository:
Android (Mixxx engine, `src/`, `res/`, releases vN Latest) and the Mac (Swift, `mac/`, releases mac-vN, `.github/workflows/mac.yml`).
The Mixxx build for macOS (macos.yml) was removed the same day; the Mac is the Swift app. The repositories DJ_MANTRA_SWIFT /
_PRIVATE (v1, 11.12.2026) are archived; their code moved here. Every Android feature is to reach the Mac (list in HANDOVER.md).


**Started 11.12.2026.** Marko: "my DJ app, convert it to Swift ... apply the skin which looks like 6, number 6, and then it will
have the same features but from my own code." Chosen with him the same day: BOTH (1) the existing DJ Mantra (Mixxx engine, repo
djmantra_app) compiled for M Macs by its new workflow `.github/workflows/macos.yml` (release mac-vN with a DMG), and (2) this
app, written new in Swift, growing version by version until it matches and replaces (1). Skin: our own design in the djay Pro 6
layout idea (waveforms stacked on top, deck A | mixer | deck B, library below, dark glass); never Algoriddim's logo or artwork.

Context: djay Pro is App Store only; the free hardware edition (djay Pro LE, controller unlock) exists only as an old Intel
build. Reverse engineering djay was refused (their licence); this app is the answer.

## Repositories (v1 only, archived; from v2 this repository)
- `DJ_MANTRA_SWIFT` (public): build only, written by `tools/publish_public.sh` (whitelist). Releases vN, Latest, `app.zip`.
- `DJ_MANTRA_SWIFT_PRIVATE` (this): everything.
Compiled only by GitHub (`public/build.yml` = MANTRA_MANIFEST workflows/mac-swift.yml). Install:
`gh release download --repo markoboskoauroville/DJ_MANTRA_SWIFT --pattern app.zip -D <dir>`, `ditto -x -k` into /Applications,
`codesign --force -s "Mantra Apps" "/Applications/DJ Mantra.app"`. The app updates itself at start (Updater.swift, tag v).

## v1 (11.12.2026)
- Engine (AVAudioEngine): per deck player -> AVAudioUnitTimePitch (tempo, key lock) -> AVAudioUnitEQ (low shelf 120 Hz,
  mid 1 kHz, high shelf 6 kHz, low-pass and high-pass for the one-knob filter) -> channel mixer -> main mixer. Played from the
  file (scheduleSegment); a seek = stop + new schedule. Crossfader: both full in the middle, outer half fades.
- Analysis in one streamed pass: waveform 150 points/s (peak + bass share = colour), tempo by onset autocorrelation 70-180
  folded to 85-175, first beat by phase search; kept in ~/Library/Application Support/DJ Mantra/analysis.json.
- CUE the CDJ way (stopped = set, snapped to the beat; playing = back and stop), PLAY, SYNC (tempo, half/double, beat phase
  when both play), KEY lock, pitch ±8/16/50, jog ring nudge, touched top scrub, SHIFT top fast seek.
- Library: one music folder (default ~/Music, menu Choose Music Folder… ⌘O), search, double click loads onto the free deck.
- Hercules DJControl Mix Ultra over CoreMIDI with DJ Mantra's own numbers (res/controllers in djmantra_app); LEDs for
  play/cue/sync. Keys: Q/W cue/play A, O/P cue/play B.

## Next (towards DJ Mantra's features)
Headphone cue (second output), hot cues and loops on the pads, SECTIONS, AutoMix, recording, TIDAL, beat grid editing.

## v2 (11.12.2026)
Marko: djay 6 library and file picker; djay's deck colours; the turntable opens a file picker; click = A, next click = B (a
switch: djay's double click = the free deck); SECTIONS like djay 6's TrackSense; a skin like the Mix Ultra; switch Android / Mac
skin; drag and drop from the library to the decks.
- SECTIONS ported line for line (`mac/app/Sections.swift` from src/engine/controls/sectiondetector.cpp v3 "energy changes"
  level 3 and src/analyzer/sectionnames.cpp V96): same constants and learned model. Input measured as on Android: 441 points/s,
  bands 200 / 2500 Hz (4th order), peaks 0..255. Grid from our tempo + first beat (constant).
- Library (djay 6: waveform previews with sections, Playlist Bookmarks, Match, filters): sidebar Collection / Folders (Finder-like,
  places incl. /Volumes) / History / Match (tempo within 6 %, half and double) / Pinned folders; preview column with section
  colours; sort by column; BPM min-max; Analyse all (background, stop); context menu Load on A / B, Show in Finder.
- Loading: click A then B (default, "next: A/B" shown), or double click = free deck; drag a row (or a Finder file) onto a deck
  or its waveform; click the turntable = file picker; BROWSE press = free deck; LOAD buttons = that deck.
- Skins: Mac (djay 6 layout, deck A blue, deck B red: from memory of djay, not confirmed in Algoriddim's documents) and Android
  (DJ Mantra's Style.qml navy + yellow, laid out like the Mix Ultra: pitch at the edges, big jogs, 8 section pads, BROWSE).
- Controller pads (hot cue mode, channel 7 / 8 notes 0-7) jump to the parts.

## THE PLAN (written 11.12.2026 so any session can continue after a break in credits or internet)

Marko, 11.12.2026, with a screenshot of djay Pro 6 (Two Decks view, the Phrase Meter open): "this image is ground truth for our
UI. User interface should be identical. Of course, with what features we don't have, we don't put that buttons. We are not
streaming from services ... but looks must be as similar as possible." Also: "Never separate my Android app ... one app."
Rule kept: the layout and feel follow the screenshot; the name stays DJ Mantra, never Algoriddim's logo, artwork or wording
where ours exists (SECTIONS, not TrackSense; our icons from SF Symbols).

### The reference screen, top to bottom (the MAC skin must look like this)
1. Toolbar, one thin row: left: menu (≡), RECORD (red ●), pre-trigger arrow, FX, Neural Mix (N), pads grid; right: view
   toggles (pads / waveform / loop), the layout menu "Two Decks", window buttons. Only what we have is shown.
2. Deck headers, left and right of a centre panel: artwork square, title (bold, white), "artist · NN BPM" (grey); on the right
   deck the times: elapsed 03:15.45 big, total 04:25 small; the key "11A" with ‹ KEY › (key shift).
3. Under each header: the whole-track waveform (overview), thin, full deck width, cue triangles above it, and under it the
   SECTIONS strip: coloured bands with the part names (Intro, Verse, Chorus, Outro) in small type.
4. Centre top: the PHRASE METER (opens over the centre): for each deck a ruler of beat ticks coloured by the part (verse green,
   chorus pink-red, intro blue), the play line in the middle; under it the beats to the next part ("-16") big, the part's name
   big in its colour, and ‹ PHRASE › (previous / next part). Two halves, deck A left, deck B right, a thin divider.
5. Deck body, left deck mirrored on the right: a column with SYNC (button), BPM "89.0", pitch "+0.9 %", a small horizontal
   pitch slider, − / +; then the PADS area: a tool row (Q quantize ▾, pre-trigger ▾, loop, FX, pencil = edit), a 2 × 4 grid of
   pads, each a part of the song: its name (Intro, Chorus, Verse ...) and a play triangle in the part's colour; under the
   grid: the magic button (auto cue points) and "Bank A ▾".
6. Centre: two round "platters" (rings in the deck's part colour) showing the part and the countdown ("Verse -16",
   "Chorus -8"); between them the centre waveform (Neural Mix view) with the LOW knobs and level meters at its sides.
7. Transport row, per deck: the big PLAY button (green outline), "Set ↷ ▾" (MIX IN), LOOP ‹ 4 ›, PHRASE ⏪ ⏩ ▾; the
   crossfader in the middle.
8. Library: a narrow icon column of sources (ours: Collection, Folders, Pinned, History, Match; no streaming icons), the
   "Playlists" panel (All Music, Queue, playlists, + and search), the table: artwork, Title, Artist, Genre, Time, BPM, Key,
   Label (only columns we can fill: Genre and Label from the tags, Key once we detect it); header "Name  N Songs · M min",
   filter, "Search in Playlist". A thin bottom bar (add, bookmark, settings; right: queue and list).
Colours: near-black panels (#141518 … #1C1D21), white text, grey second lines; parts: Intro blue, Verse green, Chorus
pink-red, Outro blue-violet; play green; SYNC grey with white text.

### Order of work (each step = one Mac version, built by GitHub, installed, looked at with a screenshot)
- v3: the MAC skin rebuilt to the reference (items 1-8 above, without the centre Neural Mix view); Phrase Meter; section pads
  with play triangles (click = jump; pre-trigger in v5); PHRASE ‹ › jump; LOOP ‹ 4 › (beat loops 1/4 … 32); Set = MIX IN
  (cue at the part start); artwork, genre and label from the tags; library "Playlists" panel (our sources) and its header.
- v4: headphone cue (PFL) on a second output (choose the device; the Mix Ultra's own sound card when it is the USB one),
  pre-listen in the library (click the preview), quantize Q.
- v5: pre-triggering (play, jump, loop at the end of the current part), Phrase Sync (PHRASE: both reach their next part
  together), Pre-Align (click a part of the next track: it starts with the next part of the playing one).
- v6: AutoMix (Android AutoMix.qml / AutoMixPage.qml: phrase-aligned transitions, the queue), AutoCue (AutoCue.qml).
- v7: key detection (Camelot 11A, Android camelot.cpp / KeyTools.qml), key shift ‹ KEY ›, harmonic Match.
- v8: FX (Effects.qml: echo, reverb, filter FX on one knob), Neural Mix (stems: vocals, drums, bass, the N button).
- v9: Recorder (Recorder.qml: the mix to a file), Room EQ (RoomEqPage.qml), the Android skin brought to the same features.
- v10: playlists of our own (create, add, order), Queue, the Pioneer USB export (Android src/library/djmantra/pioneerusb),
  rbxport beat grid (src/analyzer/rbxanalysis.cpp) and its phrase starts, BeatStats, TIDAL (only when Marko asks).
- Always: every Android feature reaches the Mac; a test of each on the Mac (screenshot) before it is called done.

### Where things stand (update this line every version)
- 11.12.2026: v2 pushed (SECTIONS, djay 6 library, load modes, drag and drop, two skins); v3 = the reference skin, next.
