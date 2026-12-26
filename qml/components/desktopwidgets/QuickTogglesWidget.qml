import QtQuick
import QtQuick.Layouts
import "../../theme"

GridLayout {
    required property var card
    anchors.fill: parent
    anchors.margins: 12
    columns: 2
    columnSpacing: 8
    rowSpacing: 8
    enabled: !card.editMode

    Repeater {
        model: ["wifi", "bt", "dnd", "theme"]
        delegate: Rectangle {
            id: qtTile
            required property string modelData
            readonly property bool isOn: {
                if (modelData === "wifi") return Boolean(card.net.wifiEnabled);
                if (modelData === "bt") return Boolean(card.bt.powered);
                if (modelData === "dnd") return Boolean(card.notif.dnd);
                return Theme.darkMode;
            }
            readonly property string tileIcon: {
                if (modelData === "wifi") return isOn ? "󰤨" : "󰤭";
                if (modelData === "bt") return isOn ? "󰂯" : "󰂲";
                if (modelData === "dnd") return isOn ? "󰂛" : "󰂚";
                return Theme.darkMode ? "󰖔" : "󰖨";
            }
            readonly property string tileLabel: {
                if (modelData === "wifi") return "Wi-Fi";
                if (modelData === "bt") return "Bluetooth";
                if (modelData === "dnd") return "DND";
                return "Theme";
            }
            readonly property string tileSub: {
                if (modelData === "wifi") return isOn ? (String(card.net.activeSsid || "").length > 0 ? String(card.net.activeSsid) : "On") : "Off";
                if (modelData === "bt") return isOn ? (String(card.bt.connectedName || "").length > 0 ? String(card.bt.connectedName) : "On") : "Off";
                if (modelData === "dnd") return isOn ? "Silenced" : "Off";
                return Theme.darkMode ? "Dark" : "Light";
            }

            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: qtM.pressed ? 12 : (isOn ? 16 : Math.round(height / 2))
            color: isOn ? Theme.primary : Theme.alpha(Theme.surfaceContainerHighest, 0.72)
            border.width: isOn ? 0 : 1
            border.color: Theme.alpha(Theme.outlineVariant, 0.35)
            scale: qtM.pressed ? 0.93 : 1.0

            Behavior on radius { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping; epsilon: 0.4 } }
            Behavior on scale { SpringAnimation { spring: Motion.popSpring; damping: Motion.popDamping; epsilon: 0.005 } }
            Behavior on color { ColorAnimation { duration: Motion.medium; easing.type: Easing.OutCubic } }

            Rectangle {
                anchors.fill: parent
                radius: qtTile.radius
                color: qtTile.isOn ? Theme.fgPrimary : Theme.fgSurface
                opacity: qtM.pressed ? 0.14 : (qtM.containsMouse ? 0.08 : 0.0)
                Behavior on opacity { NumberAnimation { duration: Motion.fast } }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 10
                spacing: 8

                Rectangle {
                    Layout.preferredWidth: 28
                    Layout.preferredHeight: 28
                    radius: 14
                    color: qtTile.isOn
                        ? Theme.alpha(Theme.fgPrimary, 0.18)
                        : Theme.alpha(Theme.fgSurface, 0.09)
                    Behavior on color { ColorAnimation { duration: Motion.medium; easing.type: Easing.OutCubic } }

                    Text {
                        anchors.centerIn: parent
                        text: qtTile.tileIcon
                        color: qtTile.isOn ? Theme.fgPrimary : Theme.fgSurface
                        font.family: Theme.fontMono
                        font.pixelSize: 14
                        Behavior on color { ColorAnimation { duration: Motion.medium; easing.type: Easing.OutCubic } }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: -1

                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: qtTile.tileLabel
                        color: qtTile.isOn ? Theme.fgPrimary : Theme.fgSurface
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                        Behavior on color { ColorAnimation { duration: Motion.medium; easing.type: Easing.OutCubic } }
                    }
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: qtTile.tileSub
                        color: qtTile.isOn
                            ? Theme.alpha(Theme.fgPrimary, 0.78)
                            : Theme.fgSurfaceVariant
                        font.family: Theme.fontSans
                        font.pixelSize: 10
                        font.weight: Font.Medium
                        Behavior on color { ColorAnimation { duration: Motion.medium; easing.type: Easing.OutCubic } }
                    }
                }
            }

            MouseArea {
                id: qtM
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (qtTile.modelData === "wifi") Core.dispatch("network.toggleWifi");
                    else if (qtTile.modelData === "bt") Core.dispatch("bluetooth.togglePower");
                    else if (qtTile.modelData === "dnd") Core.dispatch("notifications.toggleDnd");
                    else if (qtTile.modelData === "theme") Core.dispatch("config.set", { darkMode: !Theme.darkMode });
                }
            }
        }
    }
}
