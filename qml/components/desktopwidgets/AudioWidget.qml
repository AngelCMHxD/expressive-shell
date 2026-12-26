import QtQuick
import QtQuick.Layouts
import "../../theme"

ColumnLayout {
    id: audCol
    required property var card
    anchors.fill: parent
    anchors.margins: 16
    spacing: 10
    enabled: !card.editMode

    readonly property real vol: card.aud.volume !== undefined ? Number(card.aud.volume) : 0
    readonly property bool muted: Boolean(card.aud.muted)
    readonly property bool micMuted: Boolean(card.aud.micMuted)

    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        Text { text: audCol.muted ? "󰝟" : "󰕾"; color: audCol.muted ? Theme.error : Theme.primary; font.family: Theme.fontMono; font.pixelSize: 16 }
        Text { Layout.fillWidth: true; text: "Volume"; color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.DemiBold }
        Text { text: Math.round(audCol.vol * 100) + "%"; color: Theme.primary; font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.Bold }
    }

    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 14
        radius: 7
        color: Theme.surfaceContainerHighest
        clip: true
        Rectangle {
            width: card.barsRevealed ? (parent.width * Math.max(0.02, Math.min(1, audCol.vol))) : 0
            height: parent.height
            radius: 7
            color: audCol.muted ? Theme.outlineVariant : Theme.primary
            Behavior on width { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
            Behavior on color { ColorAnimation { duration: Motion.fast } }
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            function applyVol(mx) { Core.dispatch("audio.setVolume", { volume: Math.max(0, Math.min(1, mx / width)) }); }
            onPressed: mouse => applyVol(mouse.x)
            onPositionChanged: mouse => { if (pressed) applyVol(mouse.x); }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        Rectangle {
            Layout.fillWidth: true; Layout.preferredHeight: 30; radius: 15
            color: audCol.muted ? Theme.error : Theme.surfaceContainerHigh
            Text { anchors.centerIn: parent; text: audCol.muted ? "Unmute" : "Mute"; color: audCol.muted ? Theme.fgError : Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.Medium }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Core.dispatch("audio.toggleMute") }
        }
        Rectangle {
            Layout.fillWidth: true; Layout.preferredHeight: 30; radius: 15
            color: audCol.micMuted ? Theme.error : Theme.surfaceContainerHigh
            Text { anchors.centerIn: parent; text: audCol.micMuted ? "Mic Off" : "Mic On"; color: audCol.micMuted ? Theme.fgError : Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.Medium }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Core.dispatch("audio.toggleMicMute") }
        }
    }
}
