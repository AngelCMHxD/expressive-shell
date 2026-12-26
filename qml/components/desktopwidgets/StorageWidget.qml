import QtQuick
import QtQuick.Layouts
import "../../theme"

ColumnLayout {
    required property var card
    anchors.fill: parent
    anchors.margins: 16
    spacing: 8

    RowLayout {
        Layout.fillWidth: true
        spacing: 6
        Text { text: "󰋊"; color: Theme.primary; font.family: Theme.fontMono; font.pixelSize: 14 }
        Text { text: "Storage & RAM"; color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.DemiBold }
    }

    ColumnLayout {
        Layout.fillWidth: true; spacing: 3
        RowLayout {
            Layout.fillWidth: true
            Text { text: "Root /"; color: Theme.fgSurfaceVariant; font.family: Theme.fontSans; font.pixelSize: 10; Layout.fillWidth: true }
            Text { text: Number(card.sm.diskUsedGB || 0).toFixed(0) + " / " + Number(card.sm.diskTotalGB || 0).toFixed(0) + " GB (" + Math.round(Number(card.sm.diskPercent || 0)) + "%)"; color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 10; font.weight: Font.Medium }
        }
        Rectangle {
            Layout.fillWidth: true; Layout.preferredHeight: 6; radius: 3; color: Theme.surfaceContainerHighest; clip: true
            Rectangle {
                width: card.barsRevealed ? (parent.width * Math.min(1, Number(card.sm.diskPercent || 0) / 100)) : 0; height: parent.height; radius: 3; color: Theme.primary
                Behavior on width { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
            }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true; spacing: 3
        RowLayout {
            Layout.fillWidth: true
            Text { text: "Memory"; color: Theme.fgSurfaceVariant; font.family: Theme.fontSans; font.pixelSize: 10; Layout.fillWidth: true }
            Text { text: Number(card.sm.memUsedGiB || 0).toFixed(1) + " / " + Number(card.sm.memTotalGiB || 0).toFixed(1) + " GiB (" + Math.round(Number(card.sm.memPercent || 0)) + "%)"; color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 10; font.weight: Font.Medium }
        }
        Rectangle {
            Layout.fillWidth: true; Layout.preferredHeight: 6; radius: 3; color: Theme.surfaceContainerHighest; clip: true
            Rectangle {
                width: card.barsRevealed ? (parent.width * Math.min(1, Number(card.sm.memPercent || 0) / 100)) : 0; height: parent.height; radius: 3; color: Theme.tertiary
                Behavior on width { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
            }
        }
    }

    Text {
        Layout.fillWidth: true
        elide: Text.ElideRight
        text: String(card.sm.uptimeText || "")
        color: Theme.fgSurfaceVariant
        font.family: Theme.fontSans
        font.pixelSize: 10
    }
}
