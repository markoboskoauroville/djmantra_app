import "."
import ".." as Skin
import Mixxx 1.0 as Mixxx
import QtQuick 2.12
import QtQuick.Window 2.12

// A deck's overview waveform (round 18, Marko: "sections need to be clearly
// seen ... the waveform needs to be much bigger ... make vertical line between
// each section so I can clearly see how the timeline is approaching that
// section ... clearly see the changes in arrangements"):
//   - the waveform grows from the bottom and fills the height (the loud parts
//     reach the top), the bands layered: highs blue, mids green, bass red on
//     top, so a bass going out or coming in shows at once
//   - the sections as contrasting bands (blue / black), framed by a white line
//     at each change; the NEXT change is a thick yellow line
//   - the part already played dimmed, the play position a white line
// A tap jumps there; a drag scrubs freely through the whole song (Marko
// 14.10.2026: the zoom window that opened while dragging is gone, the Phrasing
// tab shows the zoomed waveform).
Rectangle {
    id: root

    property string group
    property color deckColor: Style.deck1
    // V93: the parts come from the one SECTIONS module (SectionBands.qml)
    readonly property var sections: bands.sections
    readonly property var sectionNames: bands.names
    // V93: the section chip at the right end was tapped: the deck's SECTIONS sheet
    signal editSections(string group)
    // the play position, 10 times a second (round 20: CPU ~75 % of a core:
    // the overviews' play line moved with every engine update, ~47 a second,
    // so the whole window was drawn again and again)
    property real shownPos: 0
    // V93: the song's width (the section chip takes the right end)
    readonly property real trackWidth: Math.max(0, width - chip.width)

    Timer {
        interval: 100
        repeat: true
        running: root.visible
        triggeredOnStart: true
        onTriggered: root.shownPos = Math.max(0, Math.min(1, position.value))
    }
    // the index of the next section change after the play position (-1: none)
    readonly property int next: {
        const p = root.shownPos;
        for (let i = 0; i < sections.length; ++i) {
            if (sections[i] > p + 0.0005)
                return i;
        }
        return -1;
    }

    radius: 4
    color: "#141414" // djay Pro's background
    clip: true

    Mixxx.ControlProxy { id: position; group: root.group; key: "playposition"; maxRate: 10 }
    Mixxx.ControlProxy { id: loaded; group: root.group; key: "track_loaded" }

    Mixxx.WaveformOverview {
        anchors.fill: parent
        anchors.rightMargin: chip.width
        player: Mixxx.PlayerManager.getPlayer(root.group)
        channels: Mixxx.WaveformOverview.Channels.LeftChannel
        // V9 (Marko 13.10.2026: "djay algorithm waveform shape is paramount"):
        // djay Pro's overview, mirrored, its colours (src/waveform/djaycolor.h)
        renderer: Mixxx.WaveformOverview.Renderer.Djay
        normalize: true
        // Settings -> WAVEFORM: DJAY (V80, the default), 3-BAND (V78) or ICON (V77)
        threeBand: Mixxx.DJMantra.setting("wave_style", "djay") === "3band"
        djayMix: Mixxx.DJMantra.setting("wave_style", "djay") === "djay"
        colorLow: "#ff3b30"
        colorMid: "#4cd964"
        colorHigh: "#8fc1ff"
    }

    SectionBands {
        // V93: each part in its colour, a strip along the top and its name (the next one in the accent)
        id: bands

        anchors.fill: parent
        anchors.rightMargin: chip.width
        group: root.group
        tint: 0.2
        strip: 3
        highlighted: root.next
        z: 1
    }

    Repeater {
        // the frames: a white line at each section change, the next one
        // thick and yellow
        model: loaded.value > 0 ? root.sections.length : 0

        Rectangle {
            required property int index
            readonly property bool upcoming: index === root.next

            x: root.sections[index] * root.trackWidth - width / 2
            width: upcoming ? 4 : 2
            height: root.height
            color: upcoming ? Style.accent : "#ffffff"
            z: 2
        }
    }

    Rectangle {
        // the part already played, dimmed
        visible: loaded.value > 0
        width: root.shownPos * root.trackWidth
        height: root.height
        color: "#99000000"
        z: 3
    }

    Rectangle {
        visible: loaded.value > 0
        x: root.shownPos * root.trackWidth - 1.5
        width: 3
        height: root.height
        color: "#ffffff"
        z: 4
    }

    Rectangle {
        // the deck's colour at the edge, so the two overviews read apart
        width: 3
        height: root.height
        color: root.deckColor
    }

    Mixxx.ControlProxy { id: duration; group: root.group; key: "duration" }

    // the deck's finger is scrubbing (AUTO PHASE waits for it)
    readonly property bool scrubbing: area.scrubbing

    MouseArea {
        id: area

        property bool scrubbing: false

        anchors.fill: parent
        anchors.rightMargin: chip.width
        enabled: loaded.value > 0
        preventStealing: true

        function clamp(p) {
            return Math.max(0, Math.min(1, p));
        }

        // Marko 14.10.2026: the Phrasing tab has the zoomed waveform already, so no zoom
        // window here any more: a touch puts the play position under the finger and a
        // drag scrubs freely through the whole song
        function scrubTo(x) {
            position.value = clamp(x / width);
        }

        onPressed: (mouse) => {
            scrubbing = true;
            scrubTo(mouse.x);
        }
        onPositionChanged: (mouse) => scrubTo(mouse.x)
        onReleased: (mouse) => {
            scrubTo(mouse.x);
            Mixxx.DJMantra.log("scrub " + root.group + " to " + (position.value * duration.value).toFixed(2) + " s");
            scrubbing = false;
        }
        onCanceled: scrubbing = false
    }

    Mixxx.ControlProxy { id: beatsLeft; group: root.group; key: "section_beats_left" }
    Mixxx.ControlProxy { id: perBar; group: root.group; key: "beats_per_bar" }
    Mixxx.ControlProxy { id: sectionFound; group: root.group; key: "section_found" }

    Rectangle {
        // V93: the part the deck is in, in its colour, and the bars to the next one (a section
        // meter); a tap opens the deck's SECTIONS sheet (jump, loop, correct)
        id: chip

        readonly property int current: loaded.value > 0
                ? (root.next > 0 ? root.next - 1 : (root.next === 0 ? -1 : root.sections.length - 1)) : -1
        readonly property string name: current >= 0 ? (root.sectionNames[current] || "") : ""
        // the bars to the next part, only when one lies ahead (else they count to the song's end)
        readonly property int bars: beatsLeft.value >= 0 && sectionFound.value > 0
                ? Math.ceil(beatsLeft.value / Math.max(1, perBar.value > 0 ? perBar.value : 4)) : -1

        objectName: "sectionChip" + (root.group === "[Channel2]" ? 2 : 1)
        anchors.right: parent.right
        width: Math.min(78, Math.max(56, root.width * 0.16))
        height: root.height
        z: 6
        color: chipArea.pressed ? Style.pressed : Style.tile
        border.color: chip.name !== "" ? Style.sectionColor(chip.name) : Style.line
        border.width: 1
        radius: 4

        Rectangle {
            width: 4
            height: parent.height
            color: chip.name !== "" ? Style.sectionColor(chip.name) : "transparent"
        }

        Text {
            anchors.fill: parent
            anchors.leftMargin: 7
            anchors.rightMargin: 3
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignLeft
            fontSizeMode: Text.Fit
            minimumPixelSize: 7
            font.pixelSize: Math.min(12, root.height * 0.45)
            font.bold: true
            color: Style.text
            wrapMode: Text.NoWrap
            text: loaded.value <= 0 ? "SECTIONS"
                : chip.name === "" ? (root.sections.length > 0 ? "SECTIONS" : "…")
                : chip.name + (chip.bars >= 0 ? " " + chip.bars : "")
        }

        MouseArea {
            id: chipArea

            anchors.fill: parent
            onClicked: {
                Mixxx.DJMantra.log("sections sheet " + root.group);
                root.editSections(root.group);
            }
        }
    }
}
