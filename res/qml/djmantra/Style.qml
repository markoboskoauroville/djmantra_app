pragma Singleton
import QtQuick 2.12

// DJ Mantra in the style of Marko's horoscope app (astro_dos, modern/Vg.kt,
// Theme.NIGHT): deep navy, navy cards, one yellow accent, element colours
QtObject {
    readonly property color background: "#0B1026"
    readonly property color surface: "#151C3D"   // cards, bars
    readonly property color tile: "#1F2850"      // buttons, raised cards
    readonly property color pressed: "#2C3870"
    readonly property color text: "#EEF0FF"      // ink
    readonly property color subText: "#9AA3C7"
    readonly property color line: "#6B76A8"
    readonly property color accent: "#FFD54A"    // the one accent: selected, primary
    readonly property color inkOnAccent: "#1A1A1A"
    // the element colours: fire, earth, air, water
    readonly property color fire: "#FF6B5E"
    readonly property color earth: "#6CCB72"
    readonly property color air: "#F2D35B"
    readonly property color water: "#5AA2F0"
    // NEURAL MIX (V65): its own colour on the concentric EQ knobs, the EQ keeps the elements'
    readonly property color neural: "#B48CFF"
    // both decks yellow (Marko, round 19: "I prefer yellow color for both
    // players: their times and also beat LEDs and buttons"); the marked states
    // (beat 1 lit, a beat waiting to launch / jump) are white instead
    readonly property color deck1: accent
    readonly property color deck2: accent
    readonly property color marked: "#FFFFFF"
    readonly property color orange: fire        // CUE
    readonly property color red: fire
    // V93 SECTIONS: one colour per kind of song part, the app's own (the element colours and
    // their neighbours on this navy), used by every view that shows sections (SectionBands.qml)
    readonly property var sectionTypes: ["INTRO", "VERSE", "CHORUS", "BRIDGE", "BUILD-UP", "DROP",
                                         "BREAKDOWN", "MAIN", "OUTRO", "AMBIENT"]
    readonly property var sectionColors: ({
        "INTRO": "#5AA2F0",      // water
        "VERSE": "#6CCB72",      // earth
        "CHORUS": "#FF8FB8",
        "BRIDGE": "#B48CFF",     // neural
        "BUILD-UP": "#FFA94D",
        "DROP": "#FF6B5E",       // fire
        "BREAKDOWN": "#46C9C0",
        "MAIN": "#8F9BD6",
        "OUTRO": "#4A6FC4",
        "AMBIENT": "#7FD8FF",
        // V96: a song's parts when verse / chorus would be a guess (alike parts share a letter)
        "PART A": "#C9B27A",
        "PART B": "#9AB0C9",
        "PART C": "#C99AB8"
    })
    function sectionColor(name) {
        const c = sectionColors[name];
        return c !== undefined ? c : "#6B76A8";
    }
    readonly property int gap: 6
    readonly property int radius: 10
}
