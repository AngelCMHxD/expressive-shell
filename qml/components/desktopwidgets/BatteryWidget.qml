import QtQuick
import QtQuick.Layouts
import "../../theme"

ColumnLayout {
    id: batCol
    required property var card
    anchors.fill: parent
    anchors.margins: 16
    spacing: 10

    readonly property bool hasBat: Boolean(card.bat.hasBattery)
    readonly property int pct: card.bat.percent !== undefined ? Number(card.bat.percent) : 100
    readonly property bool charging: Boolean(card.bat.charging)
    readonly property bool hasPpd: Boolean(card.pwr.available)
    readonly property string activeProfile: String(card.pwr.active || "balanced")

    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        Text {
            text: batCol.charging ? "󰂄" : "󰁹"
            color: batCol.charging ? Theme.primary : (batCol.pct <= card.warnPct ? Theme.error : Theme.primary)
            font.family: Theme.fontMono; font.pixelSize: 18
        }
        Text {
            Layout.fillWidth: true
            text: batCol.hasBat ? (batCol.pct + "%") : "AC Power"
            color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 16; font.weight: Font.Bold
        }
        Text {
            visible: batCol.hasBat
            text: batCol.charging ? "Charging" : "Discharging"
            color: Theme.fgSurfaceVariant; font.family: Theme.fontSans; font.pixelSize: 10
        }
    }

    Rectangle {
        visible: batCol.hasBat
        Layout.fillWidth: true
        Layout.preferredHeight: 8
        radius: 4
        color: Theme.surfaceContainerHighest
        clip: true
        Rectangle {
            width: card.barsRevealed ? (parent.width * Math.max(0.02, Math.min(1, batCol.pct / 100))) : 0
            height: parent.height
            radius: 4
            color: batCol.pct <= 10 ? Theme.error : Theme.primary
            Behavior on width { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
            Behavior on color { ColorAnimation { duration: Motion.fast } }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: 4
        enabled: !card.editMode
        visible: batCol.hasPpd

        Repeater {
            model: [
                { id: "power-saver", label: "Saver" },
                { id: "balanced",    label: "Bal" },
                { id: "performance", label: "Perf" }
            ]
            delegate: Rectangle {
                required property var modelData
                readonly property bool sel: batCol.activeProfile === modelData.id
                Layout.fillWidth: true; Layout.preferredHeight: 26; radius: 13
                color: sel ? Theme.primary : (ppM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh)
                scale: ppM.pressed ? 0.92 : 1.0
                Behavior on scale { SpringAnimation { spring: Motion.popSpring; damping: Motion.popDamping } }
                Behavior on color { ColorAnimation { duration: Motion.fast } }
                Text {
                    anchors.centerIn: parent; text: modelData.label
                    color: sel ? Theme.fgPrimary : Theme.fgSurface
                    font.family: Theme.fontSans; font.pixelSize: 10; font.weight: sel ? Font.DemiBold : Font.Medium
                }
                MouseArea {
                    id: ppM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: Core.dispatch("power.setProfile", { profile: modelData.id })
                }
            }
        }
    }
}
