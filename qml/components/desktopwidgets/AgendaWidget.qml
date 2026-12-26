import QtQuick
import QtQuick.Layouts
import "../../theme"

ColumnLayout {
    id: agendaCol
    required property var card
    anchors.fill: parent
    anchors.margins: 16
    spacing: 8

    readonly property var events: card.todayEvents()

    RowLayout {
        Layout.fillWidth: true
        spacing: 6
        Text { text: "󰃭"; color: Theme.primary; font.family: Theme.fontMono; font.pixelSize: 14 }
        Text { text: "Today"; color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.DemiBold }
    }

    Text {
        visible: agendaCol.events.length === 0
        text: Boolean(card.cal.connected) ? "No events scheduled" : "Connect Google Calendar"
        color: Theme.fgSurfaceVariant
        font.family: Theme.fontSans
        font.pixelSize: 11
    }

    Repeater {
        model: agendaCol.events
        delegate: RowLayout {
            required property var modelData
            Layout.fillWidth: true
            spacing: 6
            Rectangle { Layout.preferredWidth: 3; Layout.preferredHeight: 22; radius: 1.5; color: modelData.color || Theme.primary }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text { Layout.fillWidth: true; elide: Text.ElideRight; text: String(modelData.summary || ""); color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.Medium }
                Text { Layout.fillWidth: true; elide: Text.ElideRight; text: String(modelData.all_day ? "All day" : (modelData.time || "")); color: Theme.fgSurfaceVariant; font.family: Theme.fontSans; font.pixelSize: 9 }
            }
        }
    }

    Item { Layout.fillHeight: true }
}
