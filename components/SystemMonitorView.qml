import QtQuick
import QtQuick.Layouts
import "../theme"
import "../services"

ColumnLayout {
    id: root
    spacing: 10

    component StatBadge: Item {
        id: sBadge
        property string icon: ""
        property string text: ""
        property color color: Theme.primary
        property string tip: ""
        implicitWidth: sbRow.implicitWidth
        implicitHeight: sbRow.implicitHeight

        RowLayout {
            id: sbRow
            spacing: 4
            Text { text: sBadge.icon; color: sBadge.color; font.family: Theme.fontMono; font.pixelSize: 12 }
            Text {
                text: sBadge.text
                color: sBadge.color
                font.family: Theme.fontSans
                font.pixelSize: 11
                font.weight: Font.Medium
            }
        }

        HoverHandler { id: sbHover }

        Rectangle {
            visible: sbHover.hovered && sBadge.tip.length > 0
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.top
            anchors.bottomMargin: 6
            height: 22
            width: sbTipTxt.implicitWidth + 14
            radius: 8
            color: Theme.surfaceContainerHighest
            border.width: 1
            border.color: Theme.glassBorder
            z: 50

            Text {
                id: sbTipTxt
                anchors.centerIn: parent
                text: sBadge.tip
                color: Theme.fgSurface
                font.family: Theme.fontSans
                font.pixelSize: 10
                font.weight: Font.Medium
            }
        }
    }

    // Reusable M3 Expressive monitor card container
    component MonitorCard: Rectangle {
        default property alias cardContent: innerCol.data
        property string title: ""

        Layout.fillWidth: true
        radius: Theme.radiusMedium
        color: Theme.alpha(Theme.surfaceContainerLow, 0.72)
        border.width: 1
        border.color: Theme.glassBorder
        implicitHeight: innerCol.implicitHeight + 24

        ColumnLayout {
            id: innerCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 12
            spacing: 8

            Text {
                visible: title.length > 0
                text: title
                color: Theme.fgSurface
                font.family: Theme.fontSans
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }
        }
    }

    // Reusable smooth line-chart Canvas (supports 1 or 2 series)
    component SparkChart: Canvas {
        id: chart
        property var seriesA: []
        property var seriesB: []
        property color colorA: Theme.primary
        property color colorB: Theme.error
        property real maxValue: 100
        property bool autoScale: false
        property bool fillA: true
        property bool fillB: false

        Layout.fillWidth: true
        Layout.preferredHeight: 62

        onSeriesAChanged: requestPaint()
        onSeriesBChanged: requestPaint()
        onColorAChanged: requestPaint()
        onColorBChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()

        function drawSeries(ctx, data, col, maxVal, withFill) {
            if (!data || data.length < 2) return;
            const n = data.length;
            const w = width;
            const h = height;
            const padY = 4;
            const usableH = Math.max(1, h - padY * 2);

            function ptX(i) {
                return (i / Math.max(1, SystemMonitor.maxSamples - 1)) * w
                    + (SystemMonitor.maxSamples - n) / Math.max(1, SystemMonitor.maxSamples - 1) * w;
            }
            // Right-align samples so the newest sample is always at x = w
            function xAt(i) {
                const startIdx = SystemMonitor.maxSamples - n;
                return ((startIdx + i) / Math.max(1, SystemMonitor.maxSamples - 1)) * w;
            }
            function yAt(v) {
                const ratio = Math.max(0, Math.min(1, v / maxVal));
                return h - padY - ratio * usableH;
            }

            ctx.beginPath();
            ctx.moveTo(xAt(0), yAt(data[0]));
            for (let i = 1; i < n; i++) {
                const x0 = xAt(i - 1);
                const y0 = yAt(data[i - 1]);
                const x1 = xAt(i);
                const y1 = yAt(data[i]);
                const cx = (x0 + x1) / 2;
                ctx.bezierCurveTo(cx, y0, cx, y1, x1, y1);
            }

            if (withFill) {
                let minY = h;
                for (let i = 0; i < n; i++) {
                    const yy = yAt(data[i]);
                    if (yy < minY) minY = yy;
                }
                ctx.save();
                ctx.lineTo(xAt(n - 1), h);
                ctx.lineTo(xAt(0), h);
                ctx.closePath();
                const grad = ctx.createLinearGradient(0, Math.min(minY, h - 8), 0, h);
                grad.addColorStop(0, Qt.rgba(col.r, col.g, col.b, 0.28));
                grad.addColorStop(1, Qt.rgba(col.r, col.g, col.b, 0.0));
                ctx.fillStyle = grad;
                ctx.fill();
                ctx.restore();

                // Re-trace stroke path
                ctx.beginPath();
                ctx.moveTo(xAt(0), yAt(data[0]));
                for (let i = 1; i < n; i++) {
                    const x0 = xAt(i - 1);
                    const y0 = yAt(data[i - 1]);
                    const x1 = xAt(i);
                    const y1 = yAt(data[i]);
                    const cx = (x0 + x1) / 2;
                    ctx.bezierCurveTo(cx, y0, cx, y1, x1, y1);
                }
            }

            ctx.strokeStyle = col;
            ctx.lineWidth = 2.0;
            ctx.lineCap = "round";
            ctx.lineJoin = "round";
            ctx.stroke();
        }

        onPaint: {
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);

            let top = maxValue;
            if (autoScale) {
                let m = 10;
                for (let i = 0; i < seriesA.length; i++) if (seriesA[i] > m) m = seriesA[i];
                for (let i = 0; i < seriesB.length; i++) if (seriesB[i] > m) m = seriesB[i];
                top = m * 1.15;
            }

            if (seriesB && seriesB.length >= 2) {
                drawSeries(ctx, seriesB, colorB, top, fillB);
            }
            if (seriesA && seriesA.length >= 2) {
                drawSeries(ctx, seriesA, colorA, top, fillA);
            }
        }
    }

    // Reusable info row for System & Resources cards
    component InfoRow: Item {
        id: infoItem
        property string icon: ""
        property string label: ""
        property string value: ""
        property string tip: ""

        Layout.fillWidth: true
        implicitHeight: infoRowLayout.implicitHeight

        RowLayout {
            id: infoRowLayout
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: 7

            Text {
                text: infoItem.icon
                color: Theme.fgSurfaceVariant
                font.family: Theme.fontMono
                font.pixelSize: 12
                Layout.preferredWidth: 15
                horizontalAlignment: Text.AlignHCenter
            }

            Text {
                text: infoItem.label
                color: infoItem.value.length > 0 ? Theme.fgSurfaceVariant : Theme.fgSurface
                font.family: Theme.fontSans
                font.pixelSize: 11
                elide: Text.ElideRight
                Layout.fillWidth: true
            }

            Text {
                visible: infoItem.value.length > 0
                text: infoItem.value
                color: Theme.fgSurface
                font.family: Theme.fontSans
                font.pixelSize: 11
                font.weight: Font.Medium
            }
        }

        HoverHandler { id: infoHover }

        Rectangle {
            visible: infoHover.hovered && infoItem.tip.length > 0
            anchors.right: parent.right
            anchors.bottom: parent.top
            anchors.bottomMargin: 6
            height: 22
            width: infoTipTxt.implicitWidth + 14
            radius: 8
            color: Theme.surfaceContainerHighest
            border.width: 1
            border.color: Theme.glassBorder
            z: 50

            Text {
                id: infoTipTxt
                anchors.centerIn: parent
                text: infoItem.tip
                color: Theme.fgSurface
                font.family: Theme.fontSans
                font.pixelSize: 10
                font.weight: Font.Medium
            }
        }
    }

    // =========================================================================
    // Row 1: CPU + Memory
    // =========================================================================
    RowLayout {
        Layout.fillWidth: true
        spacing: 10

        MonitorCard {
            title: "CPU"
            Layout.fillWidth: true
            Layout.preferredWidth: 1

            SparkChart {
                seriesA: SystemMonitor.cpuHistory
                seriesB: SystemMonitor.hasCpuTemp ? SystemMonitor.tempHistory : []
                colorA: Theme.primary
                colorB: Theme.error
                maxValue: 105
                fillB: true
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 12

                StatBadge {
                    icon: "󰓅"
                    text: SystemMonitor.cpuPercent + "%"
                    color: Theme.primary
                    tip: "CPU Usage"
                }

                StatBadge {
                    visible: SystemMonitor.hasCpuTemp
                    icon: "󰈸"
                    text: SystemMonitor.cpuTempC + "°C"
                    color: Theme.error
                    tip: "CPU Package Temp"
                }
            }
        }

        MonitorCard {
            title: "Memory"
            Layout.fillWidth: true
            Layout.preferredWidth: 1

            SparkChart {
                seriesA: SystemMonitor.memHistory
                colorA: Theme.primary
                maxValue: 100
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 5
                Text { text: "󰍛"; color: Theme.primary; font.family: Theme.fontMono; font.pixelSize: 12 }
                Text {
                    text: SystemMonitor.memUsedGiB.toFixed(1) + " GiB · " + SystemMonitor.memPercent + "%"
                    color: Theme.primary
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    font.weight: Font.Medium
                }
            }
        }
    }

    // =========================================================================
    // Row 2: GPU (under CPU) + Network (half width)
    // =========================================================================
    RowLayout {
        Layout.fillWidth: true
        spacing: 10

        MonitorCard {
            title: "GPU"
            Layout.fillWidth: true
            Layout.preferredWidth: 1

            SparkChart {
                seriesA: SystemMonitor.gpuHistory
                seriesB: SystemMonitor.hasGpuTemp ? SystemMonitor.gpuTempHistory : []
                colorA: Theme.secondary
                colorB: Theme.error
                maxValue: 105
                fillB: true
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 12

                RowLayout {
                    spacing: 4
                    Text { text: "󰢮"; color: Theme.secondary; font.family: Theme.fontMono; font.pixelSize: 12 }
                    Text {
                        text: SystemMonitor.hasGpu ? (SystemMonitor.gpuPercent + "%") : "N/A"
                        color: Theme.secondary
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }
                }

                RowLayout {
                    visible: SystemMonitor.hasGpuTemp
                    spacing: 4
                    Text { text: "󰈸"; color: Theme.error; font.family: Theme.fontMono; font.pixelSize: 12 }
                    Text {
                        text: SystemMonitor.gpuTempC + "°C"
                        color: Theme.error
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }
                }
            }
        }

        MonitorCard {
            title: "Network"
            Layout.fillWidth: true
            Layout.preferredWidth: 1

            SparkChart {
                seriesA: SystemMonitor.rxHistory
                seriesB: SystemMonitor.txHistory
                colorA: Theme.tertiary
                colorB: Theme.primary
                autoScale: true
                fillB: true
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 10

                RowLayout {
                    spacing: 3
                    Text { text: "󰇚"; color: Theme.tertiary; font.family: Theme.fontMono; font.pixelSize: 11 }
                    Text {
                        text: SystemMonitor.formatRate(SystemMonitor.netRxKBps)
                        color: Theme.tertiary
                        font.family: Theme.fontSans
                        font.pixelSize: 10
                        font.weight: Font.Medium
                    }
                }

                RowLayout {
                    spacing: 3
                    Text { text: "󰕒"; color: Theme.primary; font.family: Theme.fontMono; font.pixelSize: 11 }
                    Text {
                        text: SystemMonitor.formatRate(SystemMonitor.netTxKBps)
                        color: Theme.primary
                        font.family: Theme.fontSans
                        font.pixelSize: 10
                        font.weight: Font.Medium
                    }
                }
            }
        }
    }

    // =========================================================================
    // Row 3: System + Resources
    // =========================================================================
    RowLayout {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignTop
        spacing: 10

        MonitorCard {
            title: "System"
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.fillHeight: true

            InfoRow { icon: "󰌢"; label: SystemMonitor.osName }
            InfoRow { icon: "󰌽"; label: SystemMonitor.kernelVersion }
            InfoRow { icon: "󰖲"; label: SystemMonitor.compositorName }
            InfoRow { icon: "󰅐"; label: SystemMonitor.uptimeText }
        }

        MonitorCard {
            title: "Resources"
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.fillHeight: true

            InfoRow { icon: "󰓅"; label: "CPU Load"; value: SystemMonitor.loadAvg; tip: "Load avg: 1m · 5m · 15m" }
            InfoRow {
                visible: SystemMonitor.hasGpu
                icon: "󰢮"
                label: "GPU Load"
                value: SystemMonitor.gpuPercent + "%" + (SystemMonitor.hasGpuTemp ? (" · " + SystemMonitor.gpuTempC + "°C") : "")
            }
            InfoRow { icon: "󰍛"; label: "RAM"; value: SystemMonitor.memUsedGiB.toFixed(1) + " / " + SystemMonitor.memTotalGiB.toFixed(1) + " GiB" }
            InfoRow { icon: "󰯍"; label: "Swap"; value: SystemMonitor.swapUsedGiB.toFixed(1) + " / " + SystemMonitor.swapTotalGiB.toFixed(1) + " GiB" }
            InfoRow { icon: "󰋊"; label: "/"; value: SystemMonitor.diskUsedGB.toFixed(1) + " / " + SystemMonitor.diskTotalGB.toFixed(1) + " GB (" + SystemMonitor.diskPercent + "%)" }
        }
    }

    // Full-width Hardware card (GPU then CPU so long processor names never truncate)
    MonitorCard {
        Layout.fillWidth: true

        InfoRow { visible: SystemMonitor.gpuModel.length > 0; icon: "󰢮"; label: SystemMonitor.gpuModel }
        InfoRow { icon: "󰓅"; label: SystemMonitor.cpuModel }
    }
}
