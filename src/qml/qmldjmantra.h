#pragma once

#include <QObject>
#include <QQmlEngine>
#include <QSet>
#include <QUrl>
#include <QVariantList>
#include <QVariantMap>

#include "analyzer/trackanalysisscheduler.h"
#include "preferences/usersettings.h"
#include "track/track_decl.h"

namespace djmantra {
class CqLink;
} // namespace djmantra

class QTimer;
class SoundManager;

namespace mixxx {
namespace qml {

/// DJ Mantra's helpers for its Qt Quick interface (Marko, 12.10.2026: the
/// whole interface drawn by the GPU). The room the system bars and the
/// camera hole take, Camelot keys and their match, and the song folders.
class QmlDJMantra : public QObject {
    Q_OBJECT
    QML_NAMED_ELEMENT(DJMantra)
    QML_SINGLETON
    /// Device independent pixels the visible bars or the camera hole take
    Q_PROPERTY(int insetLeft READ insetLeft NOTIFY insetsChanged)
    Q_PROPERTY(int insetTop READ insetTop NOTIFY insetsChanged)
    Q_PROPERTY(int insetRight READ insetRight NOTIFY insetsChanged)
    Q_PROPERTY(int insetBottom READ insetBottom NOTIFY insetsChanged)
    Q_PROPERTY(QString version READ version CONSTANT)
    /// The screen's rounded corner radius (dp): the app keeps out of it
    Q_PROPERTY(int cornerRadius READ cornerRadius NOTIFY insetsChanged)
    /// Songs still waiting for their BPM / key analysis (0: none)
    Q_PROPERTY(int analysisLeft READ analysisLeft NOTIFY analysisChanged)
    // the Allen & Heath CQ mixer over the network (qml/cqlink.h)
    Q_PROPERTY(QString cqStatus READ cqStatus NOTIFY cqChanged)
    Q_PROPERTY(bool cqConnected READ cqConnected NOTIFY cqChanged)
    Q_PROPERTY(bool cqDelayOn READ cqDelayOn NOTIFY cqChanged)
  public:
    explicit QmlDJMantra(UserSettingsPointer pConfig, QObject* pParent = nullptr);

    int insetLeft() const {
        return m_insets[0];
    }
    int insetTop() const {
        return m_insets[1];
    }
    int insetRight() const {
        return m_insets[2];
    }
    int insetBottom() const {
        return m_insets[3];
    }
    QString version() const;
    int analysisLeft() const {
        return m_analysisLeft;
    }
    int cornerRadius() const {
        return m_cornerRadius;
    }

    /// "8A" for the value of a key control, "" without a key
    Q_INVOKABLE QString camelot(double keyValue) const;
    /// The musical name of a Camelot code: "8A" -> "Am"
    Q_INVOKABLE QString musicalName(const QString& code) const;
    /// {text: "8A > 9A", why: "+1 energy up", color: "#3ad13a"}
    Q_INVOKABLE QVariantMap keyMatch(double fromKey, double toKey) const;
    /// KEY MATCH: the semitones that move a deck's key to the other deck's
    /// Camelot number on its own ring (camelot::matchShift)
    Q_INVOKABLE int keyMatchShift(double deckKey, double otherKey) const;
    /// "1:23" (negative: "-1:23")
    Q_INVOKABLE QString formatTime(double seconds) const;
    /// "17.3" for beat number 66 in 4/4
    Q_INVOKABLE QString barBeat(double beatNumber, double beatsPerBar) const;
    /// "-6.2" for 26 beats left in 4/4
    Q_INVOKABLE QString barsBeatsLeft(double beats, double beatsPerBar) const;

    /// V9: djay's colours: 255 / the song's loudest waveform level (0 = not ready)
    Q_INVOKABLE double waveformLevel(const QString& group) const;
    /// The waveform's display gain for the deck's track: its level fills the
    /// lane (rounds 13-14: loud songs were 5-15 % wide). 0 while the track is
    /// not analysed yet. `length` is unused (kept for the QML calls).
    Q_INVOKABLE double waveformGain(const QString& group, int length) const;
    /// Whether the deck is playing (a load onto it asks first)
    Q_INVOKABLE bool isPlaying(const QString& group) const;

    /// The deck a new song goes to (Marko, 12.10.2026, as djay's "load to free
    /// deck"): the one not playing; neither plays: 1, 2, 1, 2 ...; both play:
    /// the one quieter in the mix (the load then asks first)
    Q_INVOKABLE QString freeDeck() const;
    /// A song was loaded onto `group` (for the 1, 2, 1, 2 order)
    Q_INVOKABLE void noteLoaded(const QString& group);

    /// The folders songs are looked for in first (Music, Download, ...)
    Q_INVOKABLE QVariantList musicRoots() const;
    /// Folders and songs in `folder`: [{name, path, isFolder}], folders first
    Q_INVOKABLE QVariantList listFolder(const QString& folder) const;
    /// A song's {artist, title, bpm, key (Camelot), cover (image URL or "")}:
    /// from the library, the file added to it (tags read) when new
    Q_INVOKABLE QVariantMap songInfo(const QString& path) const;
    /// BPM and key in advance (Marko, round 19: "automating BPM scanning of the
    /// songs shown in a playlist ... in advance ... also the key"): the songs
    /// without them are analysed in the background, one at a time, at low
    /// priority, without their waveform; the results go into the library.
    Q_INVOKABLE void analyzeAhead(const QStringList& paths);
    /// The CQ (Settings -> CQ MIXER): connect to its address (remembered), the
    /// DELAY on / off (the app's input -> the delay's FX send, the FX unmuted), and
    /// the delay's tap tempo from the on-air deck's BPM
    Q_INVOKABLE void cqConnect(const QString& host);
    Q_INVOKABLE void cqDisconnect();
    Q_INVOKABLE void cqSetDelay(bool on);
    Q_INVOKABLE void cqTapNow();
    QString cqStatus() const;
    bool cqConnected() const;
    bool cqDelayOn() const {
        return m_cqDelayOn;
    }
    /// Settings -> beats: the songs on the stopped decks analysed again with the
    /// options now chosen; returns how many
    Q_INVOKABLE int analyzeDecksAgain();
    /// Stops the folder's analysis (the folder was left)
    Q_INVOKABLE void stopAnalysis();
    // TIDAL playlists both ways (Marko 14.10.2026), official API v2 (TidalBridge.java): each
    // call runs in the background and answers with tidalResult(action, result)
    Q_INVOKABLE bool tidalLoggedIn() const;
    /// The TIDAL account's name ("" when not known)
    Q_INVOKABLE QString tidalUserName() const;
    Q_INVOKABLE void tidalLogin();
    Q_INVOKABLE void tidalLogout();
    Q_INVOKABLE void tidalPlaylists();
    // a TIDAL playlist into the app: its songs found among the phone's files, the rest into
    // the TIDAL download queue
    Q_INVOKABLE void tidalImport(const QString& id, const QString& name);
    // one of the app's playlists to TIDAL (a new TIDAL playlist of the same name)
    Q_INVOKABLE void tidalPush(const QString& name);
    // every app playlist to TIDAL, one after another (an existing TIDAL playlist of the same name
    // gets only the songs it lacks): tidalResult("push", ...) each, then ("sync", "<n>")
    Q_INVOKABLE void tidalSyncAll();
    // the TIDAL key file (Marko 14.10.2026: "we need to have file picker for tidal data"): the
    // text files in djmantra_app/Keys, Download and Documents; one picked sets the app's TIDAL
    // Client ID (only that is read; the secret is never read into the app)
    Q_INVOKABLE QVariantList tidalKeyFiles() const;
    Q_INVOKABLE QString tidalUseKeyFile(const QString& path);
    // V87: login with a TIDAL refresh token from a file (Settings); answers tidalResult("login", ...)
    Q_INVOKABLE bool tidalUseTokenFile(const QString& path);
    // V87: a BeatStats chart -> TIDAL playlist -> the app's playlist; tidalResult("chart", ...)
    Q_INVOKABLE void tidalChart(const QString& name, const QString& songsJson);
    Q_INVOKABLE QString tidalClientId() const;
    // ROOM CORRECTION (Marko 14.10.2026, as IK Multimedia ARC): 31 third-octave bands (dB) on the
    // main output only (the speakers, not the recording): DJ Mantra Room EQ in
    // [OutputEffectRack_[Master]]; kept in the settings (room_eq, room_eq_on).
    Q_INVOKABLE void useRoomEq();
    Q_INVOKABLE void setRoomEqOn(bool on);
    Q_INVOKABLE void setRoomBand(int band, double db);
    Q_INVOKABLE QVariantList roomBands() const;
    // the test signal as a WAV the mixer plays (a sampler): its path
    Q_INVOKABLE QString roomEqSignal(const QString& kind, double seconds);
    // records the chosen input while the test signal plays and analyses it (RoomEqBridge):
    // roomEqResult("measure", "thirds(31)|columns(61)|peak dBFS" or "error: ...")
    Q_INVOKABLE void roomEqMeasure(const QString& kind, double seconds, int inputId);
    // the inputs: [{id, name}] (0 = the phone's microphone; USB / headset microphones)
    Q_INVOKABLE QVariantList roomEqInputs() const;
    // the live microphone analyzer under the curve (61 columns, 1/6 octave, dB)
    Q_INVOKABLE void roomEqLive(bool on, int inputId = 0);
    Q_INVOKABLE QString roomEqLiveColumns() const;
    // the rooms (Marko 14.10.2026): one JSON file per room in Documents/DJ Mantra/Room_Corrections
    // (<name>.json: its places' measurements, target, strength and correction); all as an array
    Q_INVOKABLE QString roomsLoad() const;
    // writes one room (its "name" names the file); returns the file's path
    Q_INVOKABLE QString roomSave(const QString& json);
    Q_INVOKABLE void roomDelete(const QString& name);
    // SUNO PLAYLISTS (Marko 14.10.2026): Suno song links pasted (any text: every suno.com link
    // in it) into playlist `name`; the links are remembered (djmantra_app/Suno/links.json), each
    // song saved as djmantra_app/Suno/<title>.mp3 (SunoBridge.java) and put in the playlist.
    // sunoResult("song", "<title>") per song, ("error", text), ("done", "added|failed")
    Q_INVOKABLE int sunoAdd(const QString& name, const QString& text);
    // the remembered links: [{url, playlist, title, file}]
    Q_INVOKABLE QVariantList sunoLinks() const;
    // GET: the song's Suno page in the app's browser, logged in to Suno, its Download saved as
    // djmantra_app/Suno/<title>.mp3 (SunoActivity.java)
    Q_INVOKABLE void sunoGet(const QString& url, const QString& title);
    // the remembered songs without a file: matched by title in djmantra_app/Suno and Download
    // (Suno's downloads), put in their playlists; returns how many were found
    Q_INVOKABLE int sunoScan();
    // BEATSTATS (Marko 14.10.2026): beatstats.com in a WebView (BeatStatsActivity), READ CHART
    // there reads the chart's rows from the page (no AI) with each song's ISRC and stores them in
    // Documents/DJ Mantra/BeatStats/charts.json, read here
    Q_INVOKABLE void openBeatStats();
    Q_INVOKABLE QVariantList beatStatsCharts() const;
    // DOWNLOAD QUEUES (Marko 14.10.2026): one text file per service in
    // Documents/DJ Mantra/Download_Queue/ (Spotify.txt, TIDAL.txt, YouTube_Music.txt), a line per song:
    // "artist | title | link" (the exact recording by ISRC when known, else a search link)
    Q_INVOKABLE QString searchLink(const QString& service,
            const QString& artist,
            const QString& title,
            const QString& isrc = QString(),
            const QString& tidalId = QString()) const;
    // V86: around many addToDownloadQueue calls (+ ALL): true quiets the "Saved" message, false
    // (the last) says once which queue files were written
    Q_INVOKABLE void queueBatch(bool start);
    // V86: the manual (res/qml/djmantra/manual): read a text file; export "md" / "pdf" to
    // Documents/DJ Mantra/Manual, returns the file written
    Q_INVOKABLE QString readTextFile(const QUrl& url) const;
    Q_INVOKABLE QString exportManual(const QString& format, const QUrl& folder);
    Q_INVOKABLE bool addToDownloadQueue(const QString& service,
            const QString& artist,
            const QString& title,
            const QString& isrc = QString(),
            const QString& tidalId = QString());
    Q_INVOKABLE QVariantList downloadQueue(const QString& service) const;
    Q_INVOKABLE bool removeFromDownloadQueue(const QString& service, int index);
    Q_INVOKABLE QString downloadQueueFile(const QString& service) const;
    // PLAYLISTS (Marko 14.10.2026): the app's own playlists (playlists.json in the app's data;
    // M3U / M3U8 files in Music/Playlists are taken in once, e.g. djay's exported ones).
    // A playlist is listed as a folder "playlist:<name>" (listFolder gives its songs).
    Q_INVOKABLE QVariantList playlistRoots();
    Q_INVOKABLE bool addToPlaylist(const QString& name, const QString& path);
    Q_INVOKABLE bool removeFromPlaylist(const QString& name, const QString& path);
    Q_INVOKABLE double playlistLength(const QString& name) const;
    // PIONEER USB (V92, Marko 18.10.2026: "add pioneer export so i can export my playlists to usb
    // stick compatible with pioneer players"): a rekordbox Device Library (export.pdb, the
    // analysis files, the audio in Contents) that CDJ / XDJ players read, see
    // library/djmantra/pioneerusb.h. pioneerTargets(): where it can go, [{path, label, usb}]: each
    // USB stick / SD card the app may write to, then Documents/DJ Mantra/Pioneer USB (to copy
    // onto a stick by hand). pioneerExport(): the playlists (all if `playlists` is empty) to
    // `target`, in the background; pioneerResult("progress", "3/20 Title"), then ("done", text)
    // or ("error", text). False if an export runs already or there is nothing to export.
    Q_INVOKABLE QVariantList pioneerTargets() const;
    Q_INVOKABLE bool pioneerExport(const QStringList& playlists, const QString& target);
    // the phone's battery in % (-1: unknown, e.g. on the desktop)
    Q_INVOKABLE int batteryPercent() const;
    // AUTO GAIN (Settings, on by default): every song's peak to -1 dBFS (the ReplayGain stage)
    Q_INVOKABLE void setAutoGain(bool on);
    // the controller's link, one or the other (Settings): "usb" or "bluetooth"
    Q_INVOKABLE void setControllerLink(const QString& link);
    // FIND SONG (Marko 14.10.2026): audio files anywhere on the phone (Android's media index)
    // whose title / artist / album / file name has every word of `query`: name, path,
    // isFolder false, title, artist, duration (s); at most 300
    Q_INVOKABLE QVariantList findSongs(const QString& query) const;
    // Recording the mix (Marko 14.10.2026: "djay has a recording function ... build so
    // we can compare"): lossless FLAC (or WAV) of the master output into
    // djmantra_app/Recordings, by Mixxx's RecordingManager ([Recording] controls).
    // Returns the new file's path ("" if a recording runs already).
    Q_INVOKABLE QString startRecording(const QString& format, const QString& name);
    Q_INVOKABLE void stopRecording();
    Q_INVOKABLE QString recordingPath() const;
    /// The decks' FILTER knob = the Pioneer DJM filter (loads it into the quick effect slots)
    Q_INVOKABLE void useDjmFilter();

    /// Hides the status and navigation bars again
    Q_INVOKABLE void hideBars();
    /// Shows them (a tap on the app's empty space); the next touch hides them
    Q_INVOKABLE void showBars();
    /// {cpu, gpu}: the app's CPU use in % of all the cores (since the last
    /// call) and the GPU's load in % from the driver; -1 when not known
    Q_INVOKABLE QVariantMap usage();
    /// The audio router (Marko, 12.10.2026): the phone's outputs now,
    /// [{key, label}] ("" = the phone's default route, follows plugging)
    Q_INVOKABLE QVariantList audioOutputs() const;
    /// Goes up whenever an output is plugged in or out
    Q_INVOKABLE int audioOutputsVersion() const;
    /// {master, masterPair, headphones, headphonesPair}: the outputs the two
    /// destinations go to ("none": headphones off) and their stereo pairs
    /// (0 = channels 1-2, 1 = 3-4 ...)
    Q_INVOKABLE QVariantMap audioRoute() const;
    /// MASTER and HEADPHONES to these outputs and stereo pairs (a 4-channel
    /// interface: master 1-2, headphones 3-4, or the other way); headphones
    /// "none" or the same output and pair: no separate headphones. "" on
    /// success, else the error
    Q_INVOKABLE QString setAudioRoute(const QString& master,
            int masterPair,
            const QString& headphones,
            int headphonesPair);
    /// A [DJMantra] setting (auto cue on / off ...), remembered
    Q_INVOKABLE QVariant setting(const QString& name, const QVariant& fallback) const;
    Q_INVOKABLE void setSetting(const QString& name, const QVariant& value);
    /// Whether the system bars are on screen now
    Q_INVOKABLE bool barsVisible() const;

    /// The detected section starts of the deck's track, fractions 0..1 of the
    /// track (empty until the detection ran; section_count tells when)
    Q_INVOKABLE QVariantList sections(const QString& group) const;
    /// V91: the names of those sections (INTRO, BREAKDOWN, BUILD-UP, DROP, MAIN, OUTRO), or empty
    Q_INVOKABLE QStringList sectionNames(const QString& group) const;
    /// V93 SECTIONS sheet: the user's own sections for the deck's song (seconds, names), kept per
    /// song (sectiondetector.h saveEditedSections) and shown at once; false without a song
    Q_INVOKABLE bool saveSections(const QString& group, const QVariantList& secs, const QStringList& names);
    /// Back to the detected sections (the user's own are deleted)
    Q_INVOKABLE void resetSections(const QString& group);
    /// Whether the deck's song has the user's own sections
    Q_INVOKABLE bool sectionsEdited(const QString& group) const;
    /// `secs` on the deck's beat grid: the closest beat, then `beats` beats on (negative: back);
    /// `secs` itself without a grid
    Q_INVOKABLE double sectionSnap(const QString& group, double secs, int beats) const;
    /// Writes a line to the app's log (the phone tests read it)
    Q_INVOKABLE void log(const QString& text) const;
    // Sets any control (effect unit routing from FxBar.qml); false if it does not exist.
    Q_INVOKABLE bool setControl(const QString& group, const QString& key, double value) const;

    static QmlDJMantra* create(QQmlEngine* pQmlEngine, QJSEngine* pJsEngine);
    static inline void registerSoundManager(std::shared_ptr<SoundManager> pSoundManager) {
        s_pSoundManager = std::move(pSoundManager);
    }
    /// Also makes (or, with nullptr, removes) the [DJMantra] controls the
    /// controller mapping drives: browse_move, browse_press, browse_back,
    /// load (deck number), page (1-4); each a pulse back to 0
    static void registerUserSettings(UserSettingsPointer pConfig);

  signals:
    void insetsChanged();
    /// One more song analysed (the list reads its BPM / key again)
    void analysisChanged();
    void cqChanged();
    /// A [DJMantra] setting was changed (Settings): the views that draw with it follow at once
    void settingChanged(const QString& name, const QString& value);
    void tidalResult(const QString& action, const QString& result);
    void roomEqResult(const QString& action, const QString& result);
    void sunoResult(const QString& action, const QString& result);
    void pioneerResult(const QString& action, const QString& result);

  protected:
    bool eventFilter(QObject* pObject, QEvent* pEvent) override;

  private:
#if defined(Q_OS_ANDROID)
    QPair<int, int> importTidalTracks(const QString& name, const QString& json);
#endif
    void cqFollowTempo();
    double onAirBpm() const;
    void scheduleAnalysis(const QList<AnalyzerScheduledTrack>& tracks);
    void followInsets();
    /// A song without a genre: MusicBrainz is asked (Android, GenreLookup.java)
    void lookUpGenre(const QString& group, TrackPointer pTrack);

    static inline UserSettingsPointer s_pUserSettings = nullptr;
    static inline std::shared_ptr<SoundManager> s_pSoundManager;
    const UserSettingsPointer m_pConfig;
    int m_insets[4] = {0, 0, 0, 0};
    int m_cornerRadius = 0;
    QString m_lastLoaded;
    QSet<QString> m_genreAsked; // per file, once a run
    // usage(): the CPU ticks and the time at the last call
    qint64 m_lastCpuTicks = -1;
    qint64 m_lastCpuAtMs = 0;
    QString m_gpuSource; // the GPU load file that works on this phone
    bool m_gpuProbed = false;
    djmantra::CqLink* m_pCq = nullptr;
    bool m_cqDelayOn = false;
    bool m_pioneerRunning = false;
    double m_cqTappedBpm = 0;
    double m_cqPendingBpm = 0;
    int m_cqStableTicks = 0;
    long long m_lastGpuBusyUs = -1; // qml/gputime.h, at the last usage()
    qint64 m_lastGpuAtMs = 0;
    TrackAnalysisScheduler::Pointer m_pAnalysis = TrackAnalysisScheduler::NullPointer();
    int m_analysisLeft = 0;
};

} // namespace qml
} // namespace mixxx
