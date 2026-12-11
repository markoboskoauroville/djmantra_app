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
