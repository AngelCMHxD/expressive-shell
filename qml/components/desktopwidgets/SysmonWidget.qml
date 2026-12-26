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
        Text { text: "󰘚"; color: Theme.primary; font.family: Theme.fontMono; font.pixelSize: 14 }
        Text { text: "System"; color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.DemiBold }
    }

    RowLayout {
        Layout.fillWidth: true
        Text { text: "󰓅  CPU"; color: Theme.fgSurfaceVariant; font.family: Theme.fontSans; font.pixelSize: 11; Layout.fillWidth: true }
        Text {
            text: Math.round(Number(card.sm.cpuPercent || 0)) + "%" + (card.sm.hasCpuTemp ? (" · " + card.sm.cpuTempC + "°C") : "")
            color: Theme.primary; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.DemiBold
        }
    }

    RowLayout {
        visible: Boolean(card.sm.hasGpu)
        Layout.fillWidth: true
        Text { text: "󰢮  GPU"; color: Theme.fgSurfaceVariant; font.family: Theme.fontSans; font.pixelSize: 11; Layout.fillWidth: true }
        Text {
            text: Math.round(Number(card.sm.gpuPercent || 0)) + "%" + (card.sm.hasGpuTemp ? (" · " + card.sm.gpuTempC + "°C") : "")
            color: Theme.secondary; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.DemiBold
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Text { text: "󰍛  RAM"; color: Theme.fgSurfaceVariant; font.family: Theme.fontSans; font.pixelSize: 11; Layout.fillWidth: true }
        Text {
            text: Number(card.sm.memUsedGiB || 0).toFixed(1) + " / " + Number(card.sm.memTotalGiB || 0).toFixed(1) + " GiB"
            color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.Medium
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Text { text: "󰇚  Net"; color: Theme.fgSurfaceVariant; font.family: Theme.fontSans; font.pixelSize: 11; Layout.fillWidth: true }
        Text {
            text: card.formatRate(card.sm.netRxKBps) + " · ↑ " + card.formatRate(card.sm.netTxKBps)
            color: Theme.tertiary; font.family: Theme.fontSans; font.pixelSize: 10; font.weight: Font.Medium
        }
    }
}
