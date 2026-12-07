import "."
import Mixxx 1.0 as Mixxx
import QtQuick 2.12

// V93 SECTIONS: a deck's song parts as coloured, named bands over a whole-song strip. ONE module for
// every view that shows sections (one-module-everywhere): the deck overviews (Overview.qml), the
// big scrolling waveforms of the Phrasing tab (BigWaveform.qml, inside the moving lane) and the
// SECTIONS sheet (SectionSheet.qml). It fills its parent, which spans the WHOLE song (x = fraction
// of the song), and reads the deck's sections itself (section_count tells when they change).
// Each part: a light tint of its colour, a solid strip of it along one edge, its name at its start.
Item {
    id: root

    property string group
    // the parts' starts (fractions 0..1 of the song) and names, read from the deck
    property var sections: []
    property var names: []
    property real tint: 0.16       // how much colour lies over the waveform
    property real strip: 4         // the solid strip, px
    property bool stripAtBottom: false
    property bool labels: true
    property int labelSize: 9
    property int highlighted: -1   // this part's name in the accent (the next / the chosen one)
    property int framed: -1        // this part framed in white (the chosen one in the sheet)

    readonly property bool loaded: loadedProxy.value > 0

    function reload() {
        root.sections = Mixxx.DJMantra.sections(root.group);
        root.names = Mixxx.DJMantra.sectionNames(root.group);
    }
    function startOf(i) { return root.sections[i] || 0; }
    function endOf(i) { return i + 1 < root.sections.length ? root.sections[i + 1] : 1; }
    // the part at a fraction of the song (-1: none)
    function indexAt(fraction) {
        let found = -1;
        for (let i = 0; i < root.sections.length; ++i) {
            if (root.sections[i] <= fraction + 0.0005)
                found = i;
        }
        return found;
    }

    Mixxx.ControlProxy { id: loadedProxy; group: root.group; key: "track_loaded" }
    Mixxx.ControlProxy {
        group: root.group
        key: "section_count"
        onValueChanged: root.reload()
        Component.onCompleted: root.reload()
    }

    Repeater {
        model: root.loaded ? root.sections.length : 0

        Item {
            id: band

            required property int index
            readonly property real start: root.startOf(index)
            readonly property real end: root.endOf(index)
            readonly property string name: root.names[index] || ""
            readonly property color color: Style.sectionColor(name)

            x: start * root.width
            width: Math.max(0, (end - start) * root.width)
            height: root.height

            Rectangle {
                anchors.fill: parent
                color: band.color
                opacity: root.tint
            }

            Rectangle {
                width: parent.width
                height: root.strip
                y: root.stripAtBottom ? parent.height - height : 0
                color: band.color
            }

            Rectangle {
                // the parts apart: a thin dark line at each start
                width: 1
                height: parent.height
                color: "#cc000000"
            }

            Rectangle {
                visible: band.index === root.framed
                anchors.fill: parent
                color: "transparent"
                border.color: "#ffffff"
                border.width: 2
            }

            Text {
                visible: root.labels && band.name !== "" && band.width > implicitWidth + 6
                x: 3
                y: root.stripAtBottom ? parent.height - height - root.strip - 1 : root.strip + 1
                text: band.name
                color: band.index === root.highlighted ? Style.accent : band.color
                font.pixelSize: root.labelSize
                font.bold: true
                style: Text.Outline
                styleColor: "#e6000000"
            }
        }
    }
}
