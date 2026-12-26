import QtQuick
import QtQuick.Layouts
import "../../theme"

ColumnLayout {
    id: digCol
    required property var card
    anchors.fill: parent
    anchors.margins: 16
    spacing: 6

    property string digTimeShort: ""
    property string digDateLine: ""

    function refreshDigClock() {
        const d = new Date();
        const use24 = Boolean(Core.config && Core.config.use24hClock);
        const days = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
        const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
        let h = d.getHours();
        const m = String(d.getMinutes()).padStart(2, "0");
        if (use24) digTimeShort = String(h).padStart(2, "0") + ":" + m;
        else {
            const ampm = h >= 12 ? "PM" : "AM";
            h = h % 12;
            if (h === 0) h = 12;
            digTimeShort = h + ":" + m + " " + ampm;
        }
        digDateLine = days[d.getDay()] + " · " + months[d.getMonth()] + " " + d.getDate();
    }

    Timer {
        interval: 1000
        running: card.visible
        repeat: true
        triggeredOnStart: true
        onTriggered: digCol.refreshDigClock()
    }

    Item { Layout.fillHeight: true }

    Text {
        Layout.alignment: Qt.AlignHCenter
        text: digCol.digTimeShort
        color: Theme.primary
        font.family: Theme.fontSans
        font.pixelSize: 38
        font.weight: Font.Bold
        Behavior on color { ColorAnimation { duration: Motion.medium } }
    }

    Rectangle {
        Layout.alignment: Qt.AlignHCenter
        Layout.preferredHeight: 24
        Layout.preferredWidth: digDateTxt.implicitWidth + 20
        radius: 12
        color: Theme.primaryContainer
        Text {
            id: digDateTxt
            anchors.centerIn: parent
            text: digCol.digDateLine
            color: Theme.fgPrimaryContainer
            font.family: Theme.fontSans
            font.pixelSize: 11
            font.weight: Font.Medium
        }
    }

    Item { Layout.fillHeight: true }
}
