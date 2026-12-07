import "."
import Mixxx 1.0 as Mixxx
import QtQuick 2.12

// V93 SECTIONS sheet (Marko 7.12.2026: the song's parts found on the phone, shown in colour, jump,
// loop and correct them). Opened from the section chip at the end of a deck's overview.
// Simple first: the song with its parts and the three deck actions on top (PREVIOUS PART, LOOP
// PART, NEXT PART); below, the chosen part (tap a part in the song) and everything that can be
// changed about it: its kind, where it starts (a beat or a bar), split, delete, and back to the
// detected parts. Every change is kept for this song at once (sectiondetector.h saveEditedSections).
Rectangle {
    id: root

    property string group: "[Channel1]"
    signal done()

    readonly property int deck: group === "[Channel2]" ? 2 : 1
    readonly property var player: Mixxx.PlayerManager.getPlayer(group)
    readonly property var fractions: bands.sections
    readonly property var names: bands.names
    readonly property int count: fractions.length
    property int chosen: -1
    property bool edited: false
    property real shownPos: 0

    // the part the deck is in now
    readonly property int current: bands.indexAt(shownPos)
    // after PREVIOUS PART / NEXT PART the chosen part follows the deck to where it jumped
    property bool follow: false
    onCurrentChanged: {
        if (root.follow && root.current >= 0) {
            root.chosen = root.current;
            root.follow = false;
        }
    }

    function secsOf(i) { return (fractions[i] || 0) * duration.value; }
    function fmt(s) { return Mixxx.DJMantra.formatTime(Math.max(0, s)); }
    function refresh() {
        root.edited = Mixxx.DJMantra.sectionsEdited(root.group);
        if (root.chosen >= root.count)
            root.chosen = root.count - 1;
        if (root.chosen < 0 && root.count > 0)
            root.chosen = Math.max(0, bands.indexAt(position.value)); // the part the deck is in
    }
    // the parts as seconds and names, to change and save
    function lists() {
        const secs = [];
        const kinds = [];
        for (let i = 0; i < root.count; ++i) {
            secs.push(root.secsOf(i));
            kinds.push(root.names[i] || "MAIN");
        }
        if (secs.length > 0)
            secs[0] = 0; // the first part starts with the song
        return {secs: secs, names: kinds};
    }
    function save(l, what) {
        Mixxx.DJMantra.log("sections " + root.group + " " + what + ": "
                + l.secs.map((s, i) => s.toFixed(1) + " " + l.names[i]).join(", "));
        if (!Mixxx.DJMantra.saveSections(root.group, l.secs, l.names))
            Toasts.show(qsTr("SECTIONS: NO SONG ON THIS DECK"));
    }
    function rename(kind) {
        if (root.chosen < 0)
            return;
        const l = lists();
        l.names[root.chosen] = kind;
        save(l, "rename " + root.chosen + " " + kind);
    }
    function move(beats) {
        const i = root.chosen;
        if (i <= 0)
            return; // the first part starts with the song
        const l = lists();
        const low = l.secs[i - 1] + 0.05;
        const high = i + 1 < l.secs.length ? l.secs[i + 1] - 0.05 : duration.value - 0.05;
        const s = Mixxx.DJMantra.sectionSnap(root.group, l.secs[i], beats);
        if (s <= low || s >= high) {
            Toasts.show(qsTr("SECTIONS: NO ROOM TO MOVE THIS WAY"));
            return;
        }
        l.secs[i] = s;
        save(l, "move " + i + " by " + beats + " beats");
    }
    function split() {
        const at = Mixxx.DJMantra.sectionSnap(root.group, position.value * duration.value, 0);
        const l = lists();
        let i = 0;
        while (i + 1 < l.secs.length && l.secs[i + 1] <= at)
            ++i;
        if (l.secs.length === 0 || Math.abs(at - l.secs[i]) < 0.05
                || (i + 1 < l.secs.length && Math.abs(at - l.secs[i + 1]) < 0.05)) {
            Toasts.show(qsTr("SECTIONS: A PART STARTS HERE ALREADY"));
            return;
        }
        l.secs.splice(i + 1, 0, at);
        l.names.splice(i + 1, 0, l.names[i]);
        root.chosen = i + 1;
        save(l, "split at " + at.toFixed(2));
    }
    function remove() {
        const i = root.chosen;
        if (i < 0 || root.count <= 1)
            return;
        const l = lists();
        if (i === 0) {
            // the next part starts with the song
            l.secs.splice(1, 1);
            l.names.splice(0, 1);
        } else {
            l.secs.splice(i, 1);
            l.names.splice(i, 1);
        }
        root.chosen = Math.max(0, i - 1);
        save(l, "delete " + i);
    }
    function goTo(i) {
        if (i < 0 || i >= root.count)
            return;
        position.value = root.fractions[i];
        Mixxx.DJMantra.log("sections " + root.group + " go to part " + i + " at " + root.secsOf(i).toFixed(1) + " s");
    }
    function press(proxy) {
        proxy.value = 1;
        proxy.value = 0;
    }
    function loopCurrent() {
        if (loopEnabled.value > 0) {
            press(reloop);
            Mixxx.DJMantra.log("sections " + root.group + " loop off");
            return;
        }
        const i = root.current;
        if (i < 0 || samples.value <= 0)
            return;
        const start = Math.round(bands.startOf(i) * samples.value / 2) * 2;
        const end = Math.round(bands.endOf(i) * samples.value / 2) * 2;
        loopEnd.value = -1;
        loopStart.value = start;
        loopEnd.value = end;
        press(reloop);
        Mixxx.DJMantra.log("sections " + root.group + " loop part " + i + " " + (root.names[i] || "")
                + " " + (start / samples.value * duration.value).toFixed(1) + "-"
                + (end / samples.value * duration.value).toFixed(1) + " s");
    }

    color: Style.background
    onCountChanged: refresh()
    Component.onCompleted: refresh()

    Mixxx.ControlProxy { id: position; group: root.group; key: "playposition"; maxRate: 10 }
    Mixxx.ControlProxy { id: duration; group: root.group; key: "duration" }
    Mixxx.ControlProxy { id: samples; group: root.group; key: "track_samples" }
    Mixxx.ControlProxy { id: loaded; group: root.group; key: "track_loaded" }
    Mixxx.ControlProxy { id: jumpNext; group: root.group; key: "section_jump" }
    Mixxx.ControlProxy { id: jumpPrev; group: root.group; key: "section_jump_prev" }
    Mixxx.ControlProxy { id: loopStart; group: root.group; key: "loop_start_position" }
    Mixxx.ControlProxy { id: loopEnd; group: root.group; key: "loop_end_position" }
    Mixxx.ControlProxy { id: loopEnabled; group: root.group; key: "loop_enabled" }
    Mixxx.ControlProxy { id: reloop; group: root.group; key: "reloop_toggle" }
    Mixxx.ControlProxy {
        group: root.group
        key: "section_count"
        onValueChanged: root.refresh()
    }

    Timer {
        interval: 100
        repeat: true
        running: root.visible
        triggeredOnStart: true
        onTriggered: root.shownPos = Math.max(0, Math.min(1, position.value))
    }

    MouseArea {
        // nothing under the sheet is touched through it
        anchors.fill: parent
    }

    Flickable {
        anchors.fill: parent
        anchors.margins: 12
        contentHeight: body.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: body

            width: parent.width
            spacing: 10

            Item {
                width: parent.width
                height: 44

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.right: close.left
                    anchors.rightMargin: 8

                    Text {
                        text: qsTr("SECTIONS · DECK %1").arg(root.deck)
                        color: Style.accent
                        font.pixelSize: 18
                        font.bold: true
                    }
                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: root.player && loaded.value > 0
                              ? root.player.title + (root.player.artist ? " – " + root.player.artist : "")
                              : qsTr("No song on this deck")
                        color: Style.subText
                        font.pixelSize: 12
                    }
                }

                CloseButton {
                    id: close

                    objectName: "sectionsClose"
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: root.done()
                }
            }

            Rectangle {
                // the song, its parts in colour; a tap chooses a part
                id: song

                objectName: "sectionsSong"
                width: parent.width
                height: 112
                radius: 6
                color: "#141414"
                clip: true

                Mixxx.WaveformOverview {
                    anchors.fill: parent
                    player: root.player
                    channels: Mixxx.WaveformOverview.Channels.LeftChannel
                    renderer: Mixxx.WaveformOverview.Renderer.Djay
                    normalize: true
                    threeBand: Mixxx.DJMantra.setting("wave_style", "djay") === "3band"
                    djayMix: Mixxx.DJMantra.setting("wave_style", "djay") === "djay"
                    colorLow: "#ff3b30"
                    colorMid: "#4cd964"
                    colorHigh: "#8fc1ff"
                }

                SectionBands {
                    id: bands

                    anchors.fill: parent
                    group: root.group
                    tint: 0.24
                    strip: 7
                    labelSize: 12
                    highlighted: root.current
                    framed: root.chosen
                }

                Rectangle {
                    visible: loaded.value > 0
                    x: root.shownPos * song.width - 1.5
                    width: 3
                    height: song.height
                    color: "#ffffff"
                }

                MouseArea {
                    anchors.fill: parent
                    onClicked: (mouse) => {
                        root.chosen = bands.indexAt(mouse.x / song.width);
                        Mixxx.DJMantra.log("sections " + root.group + " chose part " + root.chosen);
                    }
                }
            }

            Text {
                width: parent.width
                visible: loaded.value > 0 && root.count === 0
                wrapMode: Text.WordWrap
                text: qsTr("The parts are being found (the song's waveform and beats are analysed first).")
                color: Style.subText
                font.pixelSize: 13
            }

            Row {
                // the deck: to the part before, loop the part it is in, to the next part
                id: actions

                spacing: 6

                DButton {
                    objectName: "sectionPrev" + root.deck
                    width: (body.width - 12) / 3
                    height: 48
                    mode: ""
                    text: qsTr("PREVIOUS PART")
                    fontSize: 12
                    onClicked: {
                        Mixxx.DJMantra.log("sections " + root.group + " previous part");
                        root.follow = true;
                        root.press(jumpPrev);
                    }
                }
                DButton {
                    objectName: "sectionLoop" + root.deck
                    width: (body.width - 12) / 3
                    height: 48
                    mode: ""
                    text: loopEnabled.value > 0 ? qsTr("LOOP ON") : qsTr("LOOP PART")
                    fontSize: 12
                    lit: loopEnabled.value > 0
                    onClicked: root.loopCurrent()
                }
                DButton {
                    objectName: "sectionNext" + root.deck
                    width: (body.width - 12) / 3
                    height: 48
                    mode: ""
                    text: qsTr("NEXT PART")
                    fontSize: 12
                    onClicked: {
                        Mixxx.DJMantra.log("sections " + root.group + " next part");
                        root.follow = true;
                        root.press(jumpNext);
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: 1
                color: Style.line
                opacity: 0.5
            }

            Text {
                // the chosen part
                width: parent.width
                visible: root.chosen >= 0 && root.count > 0
                wrapMode: Text.WordWrap
                textFormat: Text.StyledText
                text: {
                    const i = root.chosen;
                    if (i < 0 || i >= root.count)
                        return "";
                    const kind = root.names[i] || "—";
                    const end = i + 1 < root.count ? root.secsOf(i + 1) : duration.value;
                    return qsTr("PART %1 OF %2: <b><font color=\"%3\">%4</font></b>  %5 – %6")
                            .arg(i + 1).arg(root.count).arg(Style.sectionColor(kind)).arg(kind)
                            .arg(root.fmt(root.secsOf(i))).arg(root.fmt(end));
                }
                color: Style.text
                font.pixelSize: 15
            }

            Text {
                visible: root.chosen >= 0 && root.count > 0
                text: qsTr("WHAT IT IS")
                color: Style.subText
                font.pixelSize: 11
                font.bold: true
            }

            Flow {
                // its kind: one tap renames it
                width: parent.width
                spacing: 6
                visible: root.chosen >= 0 && root.count > 0

                Repeater {
                    model: Style.sectionTypes

                    delegate: DButton {
                        required property string modelData

                        objectName: "sectionKind_" + modelData
                        width: (body.width - 4 * 6) / 5
                        height: 40
                        mode: ""
                        text: modelData
                        fontSize: 10
                        lit: root.chosen >= 0 && root.names[root.chosen] === modelData
                        litColor: Style.sectionColor(modelData)
                        onClicked: root.rename(modelData)

                        Rectangle {
                            anchors.bottom: parent.bottom
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: parent.width - 12
                            height: 3
                            radius: 1
                            color: Style.sectionColor(modelData)
                        }
                    }
                }
            }

            Text {
                visible: root.chosen > 0
                text: qsTr("WHERE IT STARTS")
                color: Style.subText
                font.pixelSize: 11
                font.bold: true
            }

            Row {
                // the start of the chosen part (not the first: it starts with the song)
                spacing: 6
                visible: root.chosen > 0

                Repeater {
                    model: [
                        {label: qsTr("-1 BAR"), beats: -4},
                        {label: qsTr("-1 BEAT"), beats: -1},
                        {label: qsTr("+1 BEAT"), beats: 1},
                        {label: qsTr("+1 BAR"), beats: 4}
                    ]

                    delegate: DButton {
                        required property var modelData

                        objectName: "sectionMove" + modelData.beats
                        width: (body.width - 18) / 4
                        height: 44
                        mode: ""
                        text: modelData.label
                        fontSize: 12
                        onClicked: root.move(modelData.beats)
                    }
                }
            }

            Row {
                spacing: 6
                visible: root.count > 0

                DButton {
                    objectName: "sectionSplit" + root.deck
                    width: (body.width - 12) / 3
                    height: 44
                    mode: ""
                    text: qsTr("NEW PART AT PLAY LINE")
                    wrap: true
                    fontSize: 11
                    onClicked: root.split()
                }
                DButton {
                    objectName: "sectionDelete" + root.deck
                    width: (body.width - 12) / 3
                    height: 44
                    mode: ""
                    text: qsTr("DELETE PART")
                    wrap: true
                    fontSize: 11
                    onClicked: root.remove()
                }
                DButton {
                    objectName: "sectionGo" + root.deck
                    width: (body.width - 12) / 3
                    height: 44
                    mode: ""
                    text: qsTr("GO TO PART")
                    wrap: true
                    fontSize: 11
                    onClicked: root.goTo(root.chosen)
                }
            }

            Item {
                width: parent.width
                height: 44
                visible: loaded.value > 0

                Text {
                    anchors.left: parent.left
                    anchors.right: reset.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    wrapMode: Text.WordWrap
                    text: root.edited ? qsTr("Your corrections, kept for this song.")
                                      : qsTr("Found by the app. Any change is kept for this song.")
                    color: Style.subText
                    font.pixelSize: 12
                }

                DButton {
                    id: reset

                    objectName: "sectionReset" + root.deck
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.edited
                    width: 150
                    height: 40
                    mode: ""
                    text: qsTr("BACK TO DETECTED")
                    fontSize: 11
                    onClicked: {
                        root.chosen = -1;
                        Mixxx.DJMantra.resetSections(root.group);
                    }
                }
            }
        }
    }
}
