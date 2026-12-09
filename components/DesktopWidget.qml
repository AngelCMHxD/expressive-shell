import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import "../theme"
import "../services"

// M3 Expressive Desktop Widgets on the wallpaper layer
// - Normal mode: tight per-widget PanelWindows (never blocks wallpaper clicks)
// - Edit mode (ShellState.editingDesktopWidgets): fullscreen editor with snap grid & toolbar
Scope {
    id: root
    required property var modelData

    component WidgetBody: ClippingRectangle {
        id: card
        required property var widgetData
        property bool editMode: false
        property bool selected: false

        readonly property string wUid: widgetData.uid || ""
        readonly property string wType: widgetData.type || "clock"

        width: wType === "mediacard" ? 340
            : (wType === "notifications" ? 284
                : ((wType === "media" || wType === "calendar") ? 268
                    : (wType === "clock_analog" ? 208 : 244)))
        height: wType === "clock" ? 286
            : (wType === "calendar" ? 266
                : (wType === "notifications" ? 216
                    : (wType === "clock_analog" ? 208
                        : (wType === "agenda" ? 186
                            : (wType === "mediacard" ? 174
                                : (wType === "sysmon" ? 148
                                    : ((wType === "storage" || wType === "quicktoggles") ? 144
                                        : (wType === "battery" ? 112
                                            : (wType === "clock_digital" ? 124 : 136)))))))))
        radius: Theme.radiusExtraLarge
        color: Theme.glassSurface
        border.width: editMode ? (selected ? 2 : 1.2) : 1
        border.color: editMode ? (selected ? Theme.primary : Theme.alpha(Theme.primary, 0.45)) : Theme.glassBorder
        contentUnderBorder: false
        Behavior on color { ColorAnimation { duration: Theme.themeAnimMs } }
        Behavior on border.color { ColorAnimation { duration: Motion.fast } }

        TapHandler {
            enabled: !card.editMode
            acceptedButtons: Qt.RightButton
            onTapped: ShellState.editingDesktopWidgets = true
        }

        // 1. CLOCK & QUICK ACTIONS
        ColumnLayout {
            visible: card.wType === "clock"
            anchors.fill: parent
            anchors.margins: 18
            spacing: 10

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: SystemStatus.weekdayFull
                color: Theme.fgSurfaceVariant
                font.family: Theme.fontSans
                font.pixelSize: 12
                font.weight: Font.Medium
            }

            Item {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: 132
                Layout.preferredHeight: 132

                Canvas {
                    anchors.fill: parent
                    property color fillColor: Theme.primaryContainer
                    Behavior on fillColor { ColorAnimation { duration: Theme.themeAnimMs } }
                    onFillColorChanged: requestPaint()
                    onWidthChanged: requestPaint()
                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.clearRect(0, 0, width, height);
                        const cx = width / 2;
                        const cy = height / 2;
                        const baseR = Math.min(width, height) * 0.43;
                        const amp = baseR * 0.095;
                        const lobes = 10;
                        const steps = 180;
                        ctx.beginPath();
                        for (let i = 0; i <= steps; i++) {
                            const t = (i / steps) * Math.PI * 2;
                            const r = baseR + amp * Math.cos(lobes * t);
                            const x = cx + r * Math.cos(t);
                            const y = cy + r * Math.sin(t);
                            if (i === 0) ctx.moveTo(x, y);
                            else ctx.lineTo(x, y);
                        }
                        ctx.closePath();
                        ctx.fillStyle = fillColor;
                        ctx.fill();
                    }
                }

                Column {
                    anchors.centerIn: parent
                    spacing: -2
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: SystemStatus.dayNumber
                        color: Theme.fgPrimaryContainer
                        font.family: Theme.fontSans
                        font.pixelSize: 42
                        font.weight: Font.Bold
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: SystemStatus.timeShort
                        color: Theme.alpha(Theme.fgPrimaryContainer, 0.85)
                        font.family: Theme.fontSans
                        font.pixelSize: 13
                        font.weight: Font.Medium
                    }
                }
            }

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: SystemStatus.monthDay + "  ·  " + Umbriel.windows.length + " open"
                color: Theme.fgSurface
                font.family: Theme.fontSans
                font.pixelSize: 12
                font.weight: Font.Medium
            }

            Item { Layout.fillHeight: true }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 10
                enabled: !card.editMode

                Rectangle {
                    Layout.preferredWidth: 38; Layout.preferredHeight: 38
                    radius: darkMouse.pressed ? 12 : 19
                    color: darkMouse.containsMouse ? Theme.primaryContainer : Theme.surfaceContainerHigh
                    scale: darkMouse.pressed ? 0.9 : 1.0
                    Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                    Behavior on radius { NumberAnimation { duration: Motion.fast } }
                    Text { anchors.centerIn: parent; text: ShellState.darkMode ? "󰖨" : "󰖔"; color: Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 16 }
                    MouseArea { id: darkMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ShellState.darkMode = !ShellState.darkMode }
                }

                Rectangle {
                    Layout.preferredWidth: 38; Layout.preferredHeight: 38
                    radius: dockBtnMouse.pressed ? 12 : 19
                    color: dockBtnMouse.containsMouse ? Theme.primaryContainer : Theme.surfaceContainerHigh
                    scale: dockBtnMouse.pressed ? 0.9 : 1.0
                    Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                    Behavior on radius { NumberAnimation { duration: Motion.fast } }
                    Text { anchors.centerIn: parent; text: "󰘔"; color: Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 16 }
                    MouseArea { id: dockBtnMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ShellState.cycleDockMode() }
                }

                Rectangle {
                    Layout.preferredWidth: 38; Layout.preferredHeight: 38
                    radius: ovMouse.pressed ? 12 : 19
                    color: ovMouse.containsMouse ? Theme.primaryContainer : Theme.surfaceContainerHigh
                    scale: ovMouse.pressed ? 0.9 : 1.0
                    Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                    Behavior on radius { NumberAnimation { duration: Motion.fast } }
                    Text { anchors.centerIn: parent; text: "󰕰"; color: Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 16 }
                    MouseArea { id: ovMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Umbriel.toggleOverview() }
                }
            }
        }

        // 2. SYSTEM MONITOR
        ColumnLayout {
            visible: card.wType === "sysmon"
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
                    text: SystemMonitor.cpuPercent + "%" + (SystemMonitor.hasCpuTemp ? (" · " + SystemMonitor.cpuTempC + "°C") : "")
                    color: Theme.primary; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.DemiBold
                }
            }

            RowLayout {
                visible: SystemMonitor.hasGpu
                Layout.fillWidth: true
                Text { text: "󰢮  GPU"; color: Theme.fgSurfaceVariant; font.family: Theme.fontSans; font.pixelSize: 11; Layout.fillWidth: true }
                Text {
                    text: SystemMonitor.gpuPercent + "%" + (SystemMonitor.hasGpuTemp ? (" · " + SystemMonitor.gpuTempC + "°C") : "")
                    color: Theme.secondary; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.DemiBold
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Text { text: "󰍛  RAM"; color: Theme.fgSurfaceVariant; font.family: Theme.fontSans; font.pixelSize: 11; Layout.fillWidth: true }
                Text {
                    text: SystemMonitor.memUsedGiB.toFixed(1) + " / " + SystemMonitor.memTotalGiB.toFixed(1) + " GiB"
                    color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.Medium
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Text { text: "󰇚  Net"; color: Theme.fgSurfaceVariant; font.family: Theme.fontSans; font.pixelSize: 11; Layout.fillWidth: true }
                Text {
                    text: SystemMonitor.formatRate(SystemMonitor.netRxKBps) + " · ↑ " + SystemMonitor.formatRate(SystemMonitor.netTxKBps)
                    color: Theme.tertiary; font.family: Theme.fontSans; font.pixelSize: 10; font.weight: Font.Medium
                }
            }
        }

        // 3. NOW PLAYING
        ColumnLayout {
            visible: card.wType === "media"
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                ClippingRectangle {
                    Layout.preferredWidth: 46
                    Layout.preferredHeight: 46
                    radius: 12
                    color: Theme.primaryContainer

                    Image {
                        anchors.fill: parent
                        source: Media.artUrl
                        fillMode: Image.PreserveAspectCrop
                        visible: Media.artUrl.length > 0
                        smooth: true
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: Media.artUrl.length === 0
                        text: "󰎆"
                        color: Theme.fgPrimaryContainer
                        font.family: Theme.fontMono
                        font.pixelSize: 20
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: Media.hasPlayer ? Media.title : "Nothing playing"
                        color: Theme.fgSurface
                        font.family: Theme.fontSans
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                    }
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        visible: Media.hasPlayer && Media.artist.length > 0
                        text: Media.artist
                        color: Theme.fgSurfaceVariant
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                    }
                }
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 14
                enabled: !card.editMode

                Rectangle {
                    Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 16
                    color: wPrevM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                    scale: wPrevM.pressed ? 0.9 : (wPrevM.containsMouse ? 1.06 : 1.0)
                    Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    Text { anchors.centerIn: parent; text: "󰒮"; color: Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 16 }
                    MouseArea { id: wPrevM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Media.previous() }
                }

                Rectangle {
                    Layout.preferredWidth: 40; Layout.preferredHeight: 36
                    radius: Media.isPlaying ? 12 : 18
                    color: Theme.primary
                    scale: wNextPlayM.pressed ? 0.9 : (wNextPlayM.containsMouse ? 1.06 : 1.0)
                    Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                    Behavior on radius { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    Text { anchors.centerIn: parent; text: Media.isPlaying ? "󰏤" : "󰐊"; color: Theme.fgPrimary; font.family: Theme.fontMono; font.pixelSize: 18 }
                    MouseArea { id: wNextPlayM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Media.togglePlay() }
                }

                Rectangle {
                    Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 16
                    color: wNextM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                    scale: wNextM.pressed ? 0.9 : (wNextM.containsMouse ? 1.06 : 1.0)
                    Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    Text { anchors.centerIn: parent; text: "󰒭"; color: Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 16 }
                    MouseArea { id: wNextM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Media.next() }
                }
            }
        }

        // 4. AGENDA
        ColumnLayout {
            visible: card.wType === "agenda"
            anchors.fill: parent
            anchors.margins: 16
            spacing: 8

            readonly property var todayEvents: {
                const now = new Date();
                return CalendarEvents.eventsForDate(now.getFullYear(), now.getMonth(), now.getDate()).slice(0, 3);
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Text { text: "󰃭"; color: Theme.primary; font.family: Theme.fontMono; font.pixelSize: 14 }
                Text { text: "Today"; color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.DemiBold }
            }

            Text {
                visible: parent.todayEvents.length === 0
                text: CalendarEvents.status === "ok" ? "No events scheduled" : "Connect Google Calendar"
                color: Theme.fgSurfaceVariant
                font.family: Theme.fontSans
                font.pixelSize: 11
            }

            Repeater {
                model: parent.todayEvents
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 6
                    Rectangle { width: 3; height: 22; radius: 1.5; color: modelData.color || Theme.primary }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.title; color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.Medium }
                        Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.time; color: Theme.fgSurfaceVariant; font.family: Theme.fontSans; font.pixelSize: 9 }
                    }
                }
            }

            Item { Layout.fillHeight: true }
        }

        // 5. BATTERY & POWER
        ColumnLayout {
            visible: card.wType === "battery"
            anchors.fill: parent
            anchors.margins: 16
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    text: SystemStatus.batteryCharging ? "󰂄" : "󰁹"
                    color: SystemStatus.batteryCharging ? Theme.primary : (SystemStatus.batteryPercent <= ShellState.batteryWarnThreshold ? Theme.error : Theme.primary)
                    font.family: Theme.fontMono; font.pixelSize: 18
                }
                Text {
                    Layout.fillWidth: true
                    text: SystemStatus.hasBattery ? (SystemStatus.batteryPercent + "%") : "AC Power"
                    color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 16; font.weight: Font.Bold
                }
                Text {
                    visible: SystemStatus.hasBattery
                    text: SystemStatus.batteryCharging ? "Charging" : "Discharging"
                    color: Theme.fgSurfaceVariant; font.family: Theme.fontSans; font.pixelSize: 10
                }
            }

            Rectangle {
                visible: SystemStatus.hasBattery
                Layout.fillWidth: true
                Layout.preferredHeight: 8
                radius: 4
                color: Theme.surfaceContainerHighest
                Rectangle {
                    width: parent.width * Math.max(0.02, Math.min(1, SystemStatus.batteryPercent / 100))
                    height: parent.height
                    radius: 4
                    color: SystemStatus.batteryPercent <= ShellState.batteryCriticalThreshold ? Theme.error : Theme.primary
                    Behavior on width { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 4
                enabled: !card.editMode
                visible: SystemStatus.hasPowerProfiles

                Repeater {
                    model: [
                        { id: "power-saver", label: "Saver" },
                        { id: "balanced",    label: "Bal" },
                        { id: "performance", label: "Perf" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool sel: SystemStatus.powerProfile === modelData.id
                        Layout.fillWidth: true; Layout.preferredHeight: 26; radius: 13
                        color: sel ? Theme.primary : (ppM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh)
                        scale: ppM.pressed ? 0.92 : 1.0
                        Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                        Behavior on color { ColorAnimation { duration: Motion.fast } }
                        Text {
                            anchors.centerIn: parent; text: modelData.label
                            color: sel ? Theme.fgPrimary : Theme.fgSurface
                            font.family: Theme.fontSans; font.pixelSize: 10; font.weight: sel ? Font.DemiBold : Font.Medium
                        }
                        MouseArea { id: ppM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: SystemStatus.setPowerProfile(modelData.id) }
                    }
                }
            }
        }

        // 6. QUICK TOGGLES (2x2)
        GridLayout {
            visible: card.wType === "quicktoggles"
            anchors.fill: parent
            anchors.margins: 14
            columns: 2
            columnSpacing: 8
            rowSpacing: 8
            enabled: !card.editMode

            Repeater {
                model: [
                    { key: "wifi",  icon: "󰤨", label: "Wi-Fi", on: SystemStatus.wifiEnabled },
                    { key: "bt",    icon: "󰂯", label: "Bluetooth", on: SystemStatus.btPowered },
                    { key: "dnd",   icon: "󰂚", label: "DND", on: ShellState.dnd },
                    { key: "theme", icon: ShellState.darkMode ? "󰖔" : "󰖨", label: ShellState.darkMode ? "Dark" : "Light", on: ShellState.darkMode }
                ]
                delegate: Rectangle {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: 14
                    color: modelData.on ? Theme.primaryContainer : (qtM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh)
                    scale: qtM.pressed ? 0.94 : (qtM.containsMouse ? 1.02 : 1.0)
                    Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 8; spacing: 6
                        Text { text: modelData.icon; color: modelData.on ? Theme.fgPrimaryContainer : Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 15 }
                        Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.label; color: modelData.on ? Theme.fgPrimaryContainer : Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.Medium }
                    }
                    MouseArea {
                        id: qtM
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (modelData.key === "wifi") SystemStatus.toggleWifi();
                            else if (modelData.key === "bt") SystemStatus.toggleBt();
                            else if (modelData.key === "dnd") ShellState.dnd = !ShellState.dnd;
                            else if (modelData.key === "theme") ShellState.darkMode = !ShellState.darkMode;
                        }
                    }
                }
            }
        }

        // 7. STORAGE & RAM
        ColumnLayout {
            visible: card.wType === "storage"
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
                    Text { text: SystemMonitor.diskUsedGB.toFixed(0) + " / " + SystemMonitor.diskTotalGB.toFixed(0) + " GB (" + SystemMonitor.diskPercent + "%)"; color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 10; font.weight: Font.Medium }
                }
                Rectangle {
                    Layout.fillWidth: true; Layout.preferredHeight: 6; radius: 3; color: Theme.surfaceContainerHighest
                    Rectangle {
                        width: parent.width * Math.min(1, SystemMonitor.diskPercent / 100); height: parent.height; radius: 3; color: Theme.primary
                        Behavior on width { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true; spacing: 3
                RowLayout {
                    Layout.fillWidth: true
                    Text { text: "Memory"; color: Theme.fgSurfaceVariant; font.family: Theme.fontSans; font.pixelSize: 10; Layout.fillWidth: true }
                    Text { text: SystemMonitor.memUsedGiB.toFixed(1) + " / " + SystemMonitor.memTotalGiB.toFixed(1) + " GiB (" + SystemMonitor.memPercent + "%)"; color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 10; font.weight: Font.Medium }
                }
                Rectangle {
                    Layout.fillWidth: true; Layout.preferredHeight: 6; radius: 3; color: Theme.surfaceContainerHighest
                    Rectangle {
                        width: parent.width * Math.min(1, SystemMonitor.memPercent / 100); height: parent.height; radius: 3; color: Theme.tertiary
                        Behavior on width { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                    }
                }
            }

            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: SystemMonitor.uptimeText
                color: Theme.fgSurfaceVariant
                font.family: Theme.fontSans
                font.pixelSize: 10
            }
        }

        // 8. AUDIO
        ColumnLayout {
            visible: card.wType === "audio"
            anchors.fill: parent
            anchors.margins: 16
            spacing: 10
            enabled: !card.editMode

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text { text: SystemStatus.muted ? "󰝟" : "󰕾"; color: SystemStatus.muted ? Theme.error : Theme.primary; font.family: Theme.fontMono; font.pixelSize: 16 }
                Text { Layout.fillWidth: true; text: "Volume"; color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.DemiBold }
                Text { text: Math.round(SystemStatus.volume * 100) + "%"; color: Theme.primary; font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.Bold }
            }

            Rectangle {
                id: volTrack
                Layout.fillWidth: true
                Layout.preferredHeight: 14
                radius: 7
                color: Theme.surfaceContainerHighest
                Rectangle {
                    width: parent.width * Math.max(0.02, Math.min(1, SystemStatus.volume))
                    height: parent.height
                    radius: 7
                    color: SystemStatus.muted ? Theme.outlineVariant : Theme.primary
                    Behavior on width { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    function applyVol(mx) { SystemStatus.setVolume(Math.max(0, Math.min(1, mx / width))); }
                    onPressed: mouse => applyVol(mouse.x)
                    onPositionChanged: mouse => { if (pressed) applyVol(mouse.x); }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Rectangle {
                    Layout.fillWidth: true; Layout.preferredHeight: 30; radius: 15
                    color: SystemStatus.muted ? Theme.error : Theme.surfaceContainerHigh
                    Text { anchors.centerIn: parent; text: SystemStatus.muted ? "Unmute" : "Mute"; color: SystemStatus.muted ? Theme.fgError : Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.Medium }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: SystemStatus.toggleMute() }
                }
                Rectangle {
                    Layout.fillWidth: true; Layout.preferredHeight: 30; radius: 15
                    color: SystemStatus.micMuted ? Theme.error : Theme.surfaceContainerHigh
                    Text { anchors.centerIn: parent; text: SystemStatus.micMuted ? "Mic Off" : "Mic On"; color: SystemStatus.micMuted ? Theme.fgError : Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.Medium }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: SystemStatus.toggleMicMute() }
                }
            }
        }

        // 9. STYLIZED MEDIA CARD (matches MediaShade full-bleed album art + squiggly wave)
        Item {
            visible: card.wType === "mediacard"
            anchors.fill: parent

            Image {
                anchors.fill: parent
                source: Media.artUrl
                fillMode: Image.PreserveAspectCrop
                visible: Media.artUrl.length > 0
                smooth: true
            }

            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Media.artUrl.length > 0 ? Qt.rgba(0.06, 0.05, 0.12, 0.42) : Theme.alpha(Theme.primaryContainer, 0.55) }
                    GradientStop { position: 0.55; color: Media.artUrl.length > 0 ? Qt.rgba(0.05, 0.04, 0.10, 0.62) : Theme.alpha(Theme.surfaceContainerHigh, 0.85) }
                    GradientStop { position: 1.0; color: Media.artUrl.length > 0 ? Qt.rgba(0.04, 0.03, 0.08, 0.84) : Theme.alpha(Theme.surfaceContainer, 0.96) }
                }
            }

            // Play/Pause sparkle ripple wave across the card
            Canvas {
                id: mcRipple
                anchors.fill: parent
                visible: mcRippleAnim.running

                property real originX: width * 0.85
                property real originY: height * 0.55
                property real progress: 0.0
                property var sparkles: []

                function trigger(ox, oy) {
                    originX = ox;
                    originY = oy;
                    const pts = [];
                    for (let i = 0; i < 48; i++) {
                        pts.push({
                            angle: Math.random() * Math.PI * 2,
                            distFrac: 0.08 + Math.random() * 0.92,
                            size: 0.7 + Math.random() * 0.9,
                            phase: Math.random() * Math.PI * 2
                        });
                    }
                    sparkles = pts;
                    mcRippleAnim.restart();
                }

                NumberAnimation {
                    id: mcRippleAnim
                    target: mcRipple
                    property: "progress"
                    from: 0.0; to: 1.0; duration: 1450
                    easing.type: Easing.OutQuad
                    onFinished: mcRipple.progress = 0.0
                }

                onProgressChanged: { if (visible) requestPaint(); }

                onPaint: {
                    const ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);
                    if (progress <= 0 || progress >= 1) return;
                    const maxR = Math.hypot(width, height) * 1.22;
                    const r = Math.max(20, maxR * progress);
                    const fadeIn = Math.min(1.0, progress / 0.14);
                    const fadeOut = Math.pow(1.0 - progress, 1.15);
                    const alpha = fadeIn * fadeOut;

                    const c = Theme.primary;
                    const lr = Math.min(1, c.r * 0.45 + 0.55);
                    const lg = Math.min(1, c.g * 0.45 + 0.55);
                    const lb = Math.min(1, c.b * 0.45 + 0.55);

                    const grad = ctx.createRadialGradient(originX, originY, 0, originX, originY, r);
                    grad.addColorStop(0.0, Qt.rgba(lr, lg, lb, 0.12 * alpha));
                    grad.addColorStop(0.32, Qt.rgba(lr, lg, lb, 0.24 * alpha));
                    grad.addColorStop(0.62, Qt.rgba(lr, lg, lb, 0.34 * alpha));
                    grad.addColorStop(0.82, Qt.rgba(1, 1, 1, 0.22 * alpha));
                    grad.addColorStop(1.0, "rgba(255, 255, 255, 0)");

                    ctx.fillStyle = grad;
                    ctx.beginPath();
                    ctx.arc(originX, originY, r, 0, Math.PI * 2);
                    ctx.fill();

                    const bandHalf = Math.max(48, maxR * 0.34);
                    const waveCenter = r * 0.68;
                    for (let i = 0; i < sparkles.length; i++) {
                        const s = sparkles[i];
                        const d = s.distFrac * maxR;
                        const delta = Math.abs(d - waveCenter);
                        if (delta > bandHalf) continue;
                        const env = (1.0 - delta / bandHalf) * alpha;
                        const twinkle = 0.5 + 0.5 * Math.sin(progress * 14.0 + s.phase);
                        const a = Math.min(0.45, env * twinkle * 0.48);
                        if (a <= 0.015) continue;
                        ctx.fillStyle = Qt.rgba(1, 1, 1, a);
                        ctx.beginPath();
                        ctx.arc(originX + Math.cos(s.angle) * d, originY + Math.sin(s.angle) * d, s.size, 0, Math.PI * 2);
                        ctx.fill();
                    }
                }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 0

                // Top row: Player app icon
                RowLayout {
                    Layout.fillWidth: true
                    Item {
                        Layout.preferredWidth: 22
                        Layout.preferredHeight: 22
                        Image {
                            id: mcAppIcon
                            anchors.fill: parent
                            visible: Media.playerIconSource.length > 0 && status === Image.Ready
                            source: Media.playerIconSource
                            sourceSize.width: 44
                            sourceSize.height: 44
                            smooth: true
                            mipmap: true
                        }
                        Text {
                            anchors.centerIn: parent
                            visible: !mcAppIcon.visible
                            text: "󰎆"
                            color: "#FFFFFF"
                            font.family: Theme.fontMono
                            font.pixelSize: 16
                        }
                    }
                    Item { Layout.fillWidth: true }
                }

                Item { Layout.fillHeight: true }

                // Middle row: Track title & artist + morphing Play/Pause squircle-pill
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: Media.hasPlayer ? Media.title : "Nothing playing"
                            color: "#FFFFFF"
                            font.family: Theme.fontSans
                            font.pixelSize: 14
                            font.weight: Font.Bold
                        }
                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            visible: Media.hasPlayer && Media.artist.length > 0
                            text: Media.artist
                            color: Qt.rgba(1, 1, 1, 0.82)
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }
                    }

                    Rectangle {
                        enabled: !card.editMode
                        Layout.preferredWidth: 44
                        Layout.preferredHeight: 40
                        radius: Media.isPlaying ? 12 : 20
                        color: Theme.primary
                        scale: mcPlayM.pressed ? 0.90 : (mcPlayM.containsMouse ? 1.05 : 1.0)
                        Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                        Behavior on radius { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }

                        Text {
                            anchors.centerIn: parent
                            text: Media.isPlaying ? "󰏤" : "󰐊"
                            color: Theme.fgPrimary
                            font.family: Theme.fontMono
                            font.pixelSize: 19
                        }

                        MouseArea {
                            id: mcPlayM
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: mouse => {
                                const pt = mapToItem(mcRipple, mouse.x, mouse.y);
                                mcRipple.trigger(pt.x, pt.y);
                                Media.togglePlay();
                            }
                        }
                    }
                }

                Item { Layout.preferredHeight: 10 }

                // Bottom row: Prev + Squiggly Progress Wave + Next
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    enabled: !card.editMode

                    Rectangle {
                        Layout.preferredWidth: 26; Layout.preferredHeight: 26; radius: 13
                        color: mcPrevM.containsMouse ? Qt.rgba(1, 1, 1, 0.16) : "transparent"
                        Text { anchors.centerIn: parent; text: "󰒮"; color: "#FFFFFF"; font.family: Theme.fontMono; font.pixelSize: 16 }
                        MouseArea { id: mcPrevM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Media.previous() }
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 22

                        Canvas {
                            id: mcWave
                            anchors.fill: parent
                            property real progress: Media.progress
                            property real phase: 0
                            property real amp: Media.isPlaying ? 3.2 : 0.0
                            Behavior on amp { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }

                            NumberAnimation on phase {
                                from: 0; to: Math.PI * 2; duration: 1500
                                loops: Animation.Infinite
                                running: card.visible && card.wType === "mediacard" && Media.isPlaying
                            }

                            onProgressChanged: requestPaint()
                            onPhaseChanged: requestPaint()
                            onAmpChanged: requestPaint()
                            onWidthChanged: requestPaint()

                            onPaint: {
                                const ctx = getContext("2d");
                                ctx.clearRect(0, 0, width, height);
                                const cy = height / 2;
                                const pad = 4;
                                const span = Math.max(1, width - pad * 2);
                                const splitX = pad + span * Math.max(0, Math.min(1, progress));

                                if (splitX + 5 < width - pad) {
                                    ctx.beginPath();
                                    ctx.moveTo(Math.max(pad, splitX + 5), cy);
                                    ctx.lineTo(width - pad, cy);
                                    ctx.strokeStyle = Qt.rgba(1, 1, 1, 0.34);
                                    ctx.lineWidth = 2.5;
                                    ctx.lineCap = "round";
                                    ctx.stroke();
                                }
                                if (splitX > pad + 2) {
                                    ctx.beginPath();
                                    const freq = 0.28;
                                    for (let x = pad; x <= splitX - 4; x += 1.5) {
                                        const y = cy + amp * Math.sin(x * freq - phase);
                                        if (x === pad) ctx.moveTo(x, y);
                                        else ctx.lineTo(x, y);
                                    }
                                    ctx.strokeStyle = "#FFFFFF";
                                    ctx.lineWidth = 2.5;
                                    ctx.lineCap = "round";
                                    ctx.stroke();
                                }
                                ctx.fillStyle = "#FFFFFF";
                                ctx.beginPath();
                                ctx.roundedRect(splitX - 1.5, cy - 6.5, 3, 13, 1.5, 1.5);
                                ctx.fill();
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            function seekAt(mx) { Media.seekToFraction(Math.max(0, Math.min(1, (mx - 4) / Math.max(1, width - 8)))); }
                            onPressed: mouse => seekAt(mouse.x)
                            onPositionChanged: mouse => { if (pressed) seekAt(mouse.x); }
                        }
                    }

                    Rectangle {
                        Layout.preferredWidth: 26; Layout.preferredHeight: 26; radius: 13
                        color: mcNextM.containsMouse ? Qt.rgba(1, 1, 1, 0.16) : "transparent"
                        Text { anchors.centerIn: parent; text: "󰒭"; color: "#FFFFFF"; font.family: Theme.fontMono; font.pixelSize: 16 }
                        MouseArea { id: mcNextM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Media.next() }
                    }
                }
            }
        }

        // 10. FULL CALENDAR WIDGET
        ColumnLayout {
            id: calWCol
            visible: card.wType === "calendar"
            anchors.fill: parent
            anchors.margins: 14
            spacing: 6
            enabled: !card.editMode

            property int viewYear: new Date().getFullYear()
            property int viewMonth: new Date().getMonth()
            property int slideDir: 1
            readonly property bool isCurrentMonth: {
                const now = new Date();
                return viewYear === now.getFullYear() && viewMonth === now.getMonth();
            }
            readonly property var cells: {
                const first = new Date(viewYear, viewMonth, 1);
                const startDay = first.getDay();
                const daysInMonth = new Date(viewYear, viewMonth + 1, 0).getDate();
                const prevDays = new Date(viewYear, viewMonth, 0).getDate();
                const now = new Date();
                const todayDate = now.getDate();
                const out = [];
                for (let i = startDay - 1; i >= 0; i--) {
                    out.push({ day: prevDays - i, inMonth: false, isToday: false, col: out.length % 7 });
                }
                for (let d = 1; d <= daysInMonth; d++) {
                    out.push({ day: d, inMonth: true, isToday: isCurrentMonth && d === todayDate, col: out.length % 7 });
                }
                while (out.length % 7 !== 0) {
                    out.push({ day: out.length - (startDay + daysInMonth) + 1, inMonth: false, isToday: false, col: out.length % 7 });
                }
                return out;
            }
            function stepMonth(delta) {
                slideDir = delta >= 0 ? 1 : -1;
                let m = viewMonth + delta;
                let y = viewYear;
                if (m < 0) { m = 11; y -= 1; }
                else if (m > 11) { m = 0; y += 1; }
                viewYear = y;
                viewMonth = m;
                calWSlideAnim.restart();
            }

            function jumpToday() {
                const n = new Date();
                const curVal = viewYear * 12 + viewMonth;
                const nowVal = n.getFullYear() * 12 + n.getMonth();
                slideDir = nowVal >= curVal ? 1 : -1;
                viewYear = n.getFullYear();
                viewMonth = n.getMonth();
                calWSlideAnim.restart();
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 4
                Text {
                    Layout.fillWidth: true
                    text: Qt.formatDate(new Date(calWCol.viewYear, calWCol.viewMonth, 1), "MMMM yyyy")
                    color: Theme.fgSurface
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                }
                Rectangle {
                    readonly property bool shown: !calWCol.isCurrentMonth
                    visible: opacity > 0.01
                    opacity: shown ? 1.0 : 0.0
                    height: 20; width: cwTodTxt.implicitWidth + 12; radius: 10
                    color: cwTodM.containsMouse ? Theme.primary : Theme.primaryContainer
                    scale: shown ? (cwTodM.pressed ? 0.92 : 1.0) : 0.72
                    Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }
                    Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    Text { id: cwTodTxt; anchors.centerIn: parent; text: "Today"; color: cwTodM.containsMouse ? Theme.fgPrimary : Theme.fgPrimaryContainer; font.family: Theme.fontSans; font.pixelSize: 9; font.weight: Font.DemiBold }
                    MouseArea {
                        id: cwTodM; anchors.fill: parent; enabled: parent.shown; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: calWCol.jumpToday()
                    }
                }
                Rectangle {
                    width: 22; height: 22; radius: 11
                    color: cwPrevM.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                    scale: cwPrevM.pressed ? 0.88 : 1.0
                    Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    Text { anchors.centerIn: parent; text: "󰅁"; color: Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 13 }
                    MouseArea { id: cwPrevM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: calWCol.stepMonth(-1) }
                }
                Rectangle {
                    width: 22; height: 22; radius: 11
                    color: cwNextM.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                    scale: cwNextM.pressed ? 0.88 : 1.0
                    Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    Text { anchors.centerIn: parent; text: "󰅂"; color: Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 13 }
                    MouseArea { id: cwNextM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: calWCol.stepMonth(1) }
                }
            }

            GridLayout {
                Layout.fillWidth: true
                columns: 7
                columnSpacing: 2
                Repeater {
                    model: ["S", "M", "T", "W", "T", "F", "S"]
                    delegate: Text {
                        required property string modelData
                        required property int index
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: modelData
                        color: (index === 0 || index === 6) ? Theme.alpha(Theme.primary, 0.8) : Theme.fgSurfaceVariant
                        font.family: Theme.fontSans; font.pixelSize: 9; font.weight: Font.DemiBold
                    }
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                ParallelAnimation {
                    id: calWSlideAnim
                    NumberAnimation { target: calWGridSlide; property: "x"; from: calWCol.slideDir * 24; to: 0; duration: 200; easing.type: Easing.OutCubic }
                    NumberAnimation { target: calWGrid; property: "opacity"; from: 0.15; to: 1.0; duration: 170; easing.type: Easing.OutQuad }
                }

                GridLayout {
                    id: calWGrid
                    anchors.fill: parent
                    columns: 7
                    columnSpacing: 2
                    rowSpacing: 2
                    transform: Translate { id: calWGridSlide; x: 0 }

                Repeater {
                    model: calWCol.cells
                    delegate: Item {
                        required property var modelData
                        readonly property var dayEvents: modelData.inMonth
                            ? CalendarEvents.eventsForDate(calWCol.viewYear, calWCol.viewMonth, modelData.day)
                            : []
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        Rectangle {
                            anchors.centerIn: parent
                            width: 26; height: 26; radius: 13
                            color: modelData.isToday ? Theme.primary : "transparent"

                            Text {
                                anchors.centerIn: parent
                                anchors.verticalCenterOffset: dayEvents.length > 0 ? -1.5 : 0
                                text: modelData.day
                                color: modelData.isToday
                                    ? Theme.fgPrimary
                                    : (modelData.inMonth ? Theme.fgSurface : Theme.alpha(Theme.fgSurfaceVariant, 0.34))
                                font.family: Theme.fontSans; font.pixelSize: 10
                                font.weight: modelData.isToday ? Font.Bold : Font.Normal
                            }

                            Rectangle {
                                visible: dayEvents.length > 0
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 2
                                width: 3.5; height: 3.5; radius: 1.75
                                color: modelData.isToday ? Theme.fgPrimary : Theme.primary
                            }
                        }
                    }
                }
            }
            }
        }

        // 11. DIGITAL CLOCK WIDGET
        ColumnLayout {
            visible: card.wType === "clock_digital"
            anchors.fill: parent
            anchors.margins: 16
            spacing: 6

            Item { Layout.fillHeight: true }

            Text {
                Layout.alignment: Qt.AlignHCenter
                text: SystemStatus.timeShort
                color: Theme.primary
                font.family: Theme.fontSans
                font.pixelSize: 38
                font.weight: Font.Bold
                Behavior on color { ColorAnimation { duration: Theme.themeAnimMs } }
            }

            Rectangle {
                Layout.alignment: Qt.AlignHCenter
                height: 24
                width: digDateTxt.implicitWidth + 20
                radius: 12
                color: Theme.primaryContainer
                Text {
                    id: digDateTxt
                    anchors.centerIn: parent
                    text: SystemStatus.weekdayFull + " · " + SystemStatus.monthDay
                    color: Theme.fgPrimaryContainer
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    font.weight: Font.Medium
                }
            }

            Item { Layout.fillHeight: true }
        }

        // 12. ANALOG CLOCK WIDGET
        Item {
            visible: card.wType === "clock_analog"
            anchors.fill: parent
            anchors.margins: 14

            Canvas {
                id: analogCanvas
                anchors.fill: parent
                property color faceCol: Theme.surfaceContainerHigh
                property color tickCol: Theme.alpha(Theme.fgSurfaceVariant, 0.5)
                property color hourCol: Theme.fgSurface
                property color minCol: Theme.primary
                property color secCol: Theme.tertiary
                property int tickRev: 0

                onFaceColChanged: requestPaint()
                onHourColChanged: requestPaint()
                onMinColChanged: requestPaint()
                onSecColChanged: requestPaint()
                onTickRevChanged: requestPaint()
                onWidthChanged: requestPaint()
                onVisibleChanged: if (visible) requestPaint()

                Timer {
                    interval: 1000
                    running: card.visible && card.wType === "clock_analog"
                    repeat: true
                    onTriggered: analogCanvas.tickRev++
                }

                onPaint: {
                    const ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);
                    const cx = width / 2;
                    const cy = height / 2;
                    const r = Math.min(width, height) / 2 - 4;

                    // Clock dial
                    ctx.fillStyle = faceCol;
                    ctx.beginPath();
                    ctx.arc(cx, cy, r, 0, Math.PI * 2);
                    ctx.fill();

                    // Hour ticks
                    for (let i = 0; i < 12; i++) {
                        const a = (i / 12) * Math.PI * 2 - Math.PI / 2;
                        const major = (i % 3 === 0);
                        const r1 = r - (major ? 12 : 8);
                        const r2 = r - 4;
                        ctx.strokeStyle = major ? hourCol : tickCol;
                        ctx.lineWidth = major ? 2.2 : 1.2;
                        ctx.lineCap = "round";
                        ctx.beginPath();
                        ctx.moveTo(cx + Math.cos(a) * r1, cy + Math.sin(a) * r1);
                        ctx.lineTo(cx + Math.cos(a) * r2, cy + Math.sin(a) * r2);
                        ctx.stroke();
                    }

                    const now = new Date();
                    const sec = now.getSeconds();
                    const min = now.getMinutes() + sec / 60;
                    const hr = (now.getHours() % 12) + min / 60;

                    // Hour hand
                    const ha = (hr / 12) * Math.PI * 2 - Math.PI / 2;
                    ctx.strokeStyle = hourCol;
                    ctx.lineWidth = 4.2;
                    ctx.lineCap = "round";
                    ctx.beginPath();
                    ctx.moveTo(cx, cy);
                    ctx.lineTo(cx + Math.cos(ha) * (r * 0.48), cy + Math.sin(ha) * (r * 0.48));
                    ctx.stroke();

                    // Minute hand
                    const ma = (min / 60) * Math.PI * 2 - Math.PI / 2;
                    ctx.strokeStyle = minCol;
                    ctx.lineWidth = 3.0;
                    ctx.lineCap = "round";
                    ctx.beginPath();
                    ctx.moveTo(cx, cy);
                    ctx.lineTo(cx + Math.cos(ma) * (r * 0.72), cy + Math.sin(ma) * (r * 0.72));
                    ctx.stroke();

                    // Second hand
                    const sa = (sec / 60) * Math.PI * 2 - Math.PI / 2;
                    ctx.strokeStyle = secCol;
                    ctx.lineWidth = 1.5;
                    ctx.lineCap = "round";
                    ctx.beginPath();
                    ctx.moveTo(cx - Math.cos(sa) * 10, cy - Math.sin(sa) * 10);
                    ctx.lineTo(cx + Math.cos(sa) * (r * 0.78), cy + Math.sin(sa) * (r * 0.78));
                    ctx.stroke();

                    // Center hub
                    ctx.fillStyle = minCol;
                    ctx.beginPath();
                    ctx.arc(cx, cy, 4.5, 0, Math.PI * 2);
                    ctx.fill();
                }
            }
        }

        // 13. NOTIFICATIONS FEED WIDGET
        ColumnLayout {
            id: nwCol
            visible: card.wType === "notifications"
            anchors.fill: parent
            anchors.margins: 14
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                enabled: !card.editMode

                Text { text: "󰂚"; color: Theme.primary; font.family: Theme.fontMono; font.pixelSize: 14 }
                Text {
                    Layout.fillWidth: true
                    text: "Notifications" + (Notifications.count > 0 ? (" (" + Notifications.count + ")") : "")
                    color: Theme.fgSurface
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                }

                Rectangle {
                    height: 22; width: nwDndTxt.implicitWidth + 12; radius: 11
                    color: ShellState.dnd ? Theme.primary : Theme.surfaceContainerHigh
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    Text { id: nwDndTxt; anchors.centerIn: parent; text: "DND"; color: ShellState.dnd ? Theme.fgPrimary : Theme.fgSurfaceVariant; font.family: Theme.fontSans; font.pixelSize: 9; font.weight: Font.DemiBold }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: ShellState.dnd = !ShellState.dnd }
                }

                Rectangle {
                    visible: Notifications.count > 0
                    height: 22; width: nwClrTxt.implicitWidth + 12; radius: 11
                    color: nwClrM.containsMouse ? Theme.error : Theme.surfaceContainerHigh
                    scale: nwClrM.pressed ? 0.92 : 1.0
                    Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    Text { id: nwClrTxt; anchors.centerIn: parent; text: "Clear"; color: nwClrM.containsMouse ? Theme.fgError : Theme.fgSurfaceVariant; font.family: Theme.fontSans; font.pixelSize: 9; font.weight: Font.Medium }
                    MouseArea { id: nwClrM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: nwClearAnim.restart() }
                }
            }

            ListModel { id: nwModel }

            function syncNwModel() {
                const list = (Notifications.history || []).slice(0, 3);
                const nextUids = new Set(list.map(n => n.uid));
                for (let i = nwModel.count - 1; i >= 0; i--) {
                    if (!nextUids.has(nwModel.get(i).uid)) {
                        nwModel.remove(i);
                    }
                }
                for (let target = 0; target < list.length; target++) {
                    const n = list[target];
                    let cur = -1;
                    for (let j = target; j < nwModel.count; j++) {
                        if (nwModel.get(j).uid === n.uid) { cur = j; break; }
                    }
                    if (cur === -1) {
                        nwModel.insert(target, {
                            uid: n.uid,
                            summary: n.summary || n.appName || "",
                            body: n.body || "",
                            iconSource: n.iconSource || ""
                        });
                    } else if (cur !== target) {
                        nwModel.move(cur, target, 1);
                    }
                }
            }

            Connections {
                target: Notifications
                function onHistoryChanged() {
                    if (card.wType === "notifications") nwCol.syncNwModel();
                }
            }

            Component.onCompleted: if (card.wType === "notifications") syncNwModel()

            SequentialAnimation {
                id: nwClearAnim
                ParallelAnimation {
                    NumberAnimation { target: nwListSlide; property: "x"; to: 24; duration: 130; easing.type: Easing.InCubic }
                    NumberAnimation { target: nwListView; property: "opacity"; to: 0.0; duration: 120; easing.type: Easing.OutQuad }
                }
                ScriptAction {
                    script: {
                        Notifications.clearAll();
                        nwListSlide.x = 0;
                        nwListView.opacity = 1.0;
                    }
                }
            }

            Text {
                visible: Notifications.count === 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                verticalAlignment: Text.AlignVCenter
                horizontalAlignment: Text.AlignHCenter
                text: "All caught up"
                color: Theme.fgSurfaceVariant
                font.family: Theme.fontSans
                font.pixelSize: 11
            }

            ListView {
                id: nwListView
                visible: Notifications.count > 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 8
                interactive: false
                model: nwModel
                transform: Translate { id: nwListSlide; x: 0 }

                add: Transition {
                    ParallelAnimation {
                        NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 150; easing.type: Easing.OutQuad }
                        NumberAnimation { property: "x"; from: -16; to: 0; duration: 170; easing.type: Easing.OutCubic }
                    }
                }
                remove: Transition {
                    ParallelAnimation {
                        NumberAnimation { property: "opacity"; to: 0.0; duration: 120; easing.type: Easing.OutQuad }
                        NumberAnimation { property: "x"; to: 24; duration: 130; easing.type: Easing.InCubic }
                    }
                }
                displaced: Transition {
                    SpringAnimation { properties: "y"; spring: Motion.morphSpring; damping: Motion.morphDamping; epsilon: 0.5 }
                }

                delegate: Rectangle {
                    id: nwRow
                    required property int uid
                    required property string summary
                    required property string body
                    required property string iconSource

                    width: nwListView.width
                    height: 46
                    radius: 12
                    color: nwRowHover.hovered ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                    HoverHandler {
                        id: nwRowHover
                        enabled: !card.editMode
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 8

                        ClippingRectangle {
                            Layout.preferredWidth: 26; Layout.preferredHeight: 26; radius: 8
                            color: Theme.primaryContainer
                            Image {
                                id: nwIcon
                                anchors.fill: parent
                                source: nwRow.iconSource
                                fillMode: Image.PreserveAspectCrop
                                visible: source.toString().length > 0 && status === Image.Ready
                                smooth: true
                            }
                            Text {
                                anchors.centerIn: parent
                                visible: !nwIcon.visible
                                text: "󰂚"; color: Theme.fgPrimaryContainer; font.family: Theme.fontMono; font.pixelSize: 12
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Text { Layout.fillWidth: true; elide: Text.ElideRight; text: nwRow.summary; color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.DemiBold }
                            Text { Layout.fillWidth: true; elide: Text.ElideRight; visible: nwRow.body.length > 0; text: nwRow.body; color: Theme.fgSurfaceVariant; font.family: Theme.fontSans; font.pixelSize: 10 }
                        }

                        Rectangle {
                            enabled: !card.editMode
                            visible: !card.editMode
                            opacity: nwDelM.containsMouse ? 1.0 : (nwRowHover.hovered ? 0.95 : 0.55)
                            Layout.preferredWidth: 20
                            Layout.preferredHeight: 20
                            radius: 10
                            color: nwDelM.containsMouse ? Theme.error : Theme.alpha(Theme.fgSurface, nwRowHover.hovered ? 0.12 : 0.06)
                            Behavior on opacity { NumberAnimation { duration: Motion.fast } }
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                            Text { anchors.centerIn: parent; text: "󰅖"; color: nwDelM.containsMouse ? Theme.fgError : Theme.fgSurfaceVariant; font.family: Theme.fontMono; font.pixelSize: 10 }
                            MouseArea {
                                id: nwDelM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: Notifications.dismiss(nwRow.uid)
                            }
                        }
                    }
                }
            }
        }
    }

    // Normal mode: tight per-widget PanelWindows (non-editable)
    Variants {
        model: (ShellState.ready && ShellState.desktopWidgetsVisible && !ShellState.editingDesktopWidgets) ? ShellState.desktopWidgets : []

        delegate: PanelWindow {
            id: staticWin
            required property var modelData
            screen: root.modelData
            visible: true

            anchors { top: true; left: true }
            margins {
                top: Math.round(Number(modelData.y || 52))
                left: Math.round(Number(modelData.x || 24))
            }

            implicitWidth: body.width
            implicitHeight: body.height
            exclusiveZone: 0
            color: "transparent"

            WlrLayershell.namespace: "expressive-widget"
            WlrLayershell.layer: WlrLayer.Bottom

            WidgetBody {
                id: body
                widgetData: staticWin.modelData
                editMode: false
                scale: 0.985
                Component.onCompleted: scale = 1.0
                Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
            }
        }
    }

    // Edit mode: fullscreen Desktop Widgets Editor with alignment grid & toolbar
    PanelWindow {
        id: editWin
        screen: root.modelData
        visible: ShellState.desktopWidgetsVisible && ShellState.editingDesktopWidgets

        anchors { top: true; bottom: true; left: true; right: true }
        exclusiveZone: 0
        color: "transparent"

        WlrLayershell.namespace: "expressive-widget"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        property string selectedUid: ShellState.desktopWidgets.length > 0 ? ShellState.desktopWidgets[0].uid : ""
        property string justAddedUid: ""
        property int addTypeIdx: 0
        property bool typeMenuOpen: false
        property bool gridMenuOpen: false
        property bool showGrid: true
        property int gridSize: 16

        readonly property int selectedIdx: {
            for (let i = 0; i < ShellState.desktopWidgets.length; i++) {
                if (ShellState.desktopWidgets[i].uid === selectedUid) return i;
            }
            return -1;
        }
        readonly property var selectedWidget: selectedIdx >= 0 ? ShellState.desktopWidgets[selectedIdx] : null

        function widgetSize(wType) {
            const w = (wType === "mediacard") ? 340
                : (wType === "notifications" ? 284
                    : ((wType === "media" || wType === "calendar") ? 268
                        : (wType === "clock_analog" ? 208 : 244)));
            const h = (wType === "clock") ? 286
                : (wType === "calendar" ? 266
                    : (wType === "notifications" ? 216
                        : (wType === "clock_analog" ? 208
                            : (wType === "agenda" ? 186
                                : (wType === "mediacard" ? 174
                                    : (wType === "sysmon" ? 148
                                        : ((wType === "storage" || wType === "quicktoggles") ? 144
                                            : (wType === "battery" ? 112
                                                : (wType === "clock_digital" ? 124 : 136)))))))));
            return { w: w, h: h };
        }

        function snapVal(v) {
            return showGrid ? Math.round(v / gridSize) * gridSize : Math.round(v);
        }

        onVisibleChanged: {
            if (visible) {
                typeMenuOpen = false;
                gridMenuOpen = false;
                syncEditModel();
                if (selectedIdx === -1 && ShellState.desktopWidgets.length > 0) {
                    selectedUid = ShellState.desktopWidgets[0].uid;
                }
            }
        }

        ListModel { id: editWidgetsModel }

        function syncEditModel() {
            const list = ShellState.desktopWidgets || [];
            const nextUids = new Set(list.map(w => w.uid));
            for (let i = editWidgetsModel.count - 1; i >= 0; i--) {
                if (!nextUids.has(editWidgetsModel.get(i).uid)) {
                    editWidgetsModel.remove(i);
                }
            }
            for (let target = 0; target < list.length; target++) {
                const w = list[target];
                let cur = -1;
                for (let j = target; j < editWidgetsModel.count; j++) {
                    if (editWidgetsModel.get(j).uid === w.uid) { cur = j; break; }
                }
                if (cur === -1) {
                    editWidgetsModel.insert(target, {
                        uid: w.uid,
                        type: w.type,
                        wx: Number(w.x || 24),
                        wy: Number(w.y || 52)
                    });
                } else {
                    if (cur !== target) editWidgetsModel.move(cur, target, 1);
                    const row = editWidgetsModel.get(target);
                    if (row.wx !== Number(w.x || 24)) editWidgetsModel.setProperty(target, "wx", Number(w.x || 24));
                    if (row.wy !== Number(w.y || 52)) editWidgetsModel.setProperty(target, "wy", Number(w.y || 52));
                }
            }
        }

        Connections {
            target: ShellState
            function onDesktopWidgetsChanged() {
                if (editWin.visible) editWin.syncEditModel();
            }
        }

        // Subtle dim + click empty area to deselect / close dropdowns
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.22)
            focus: editWin.visible
            Keys.onEscapePressed: ShellState.editingDesktopWidgets = false
            MouseArea {
                anchors.fill: parent
                onClicked: {
                    editWin.typeMenuOpen = false;
                    editWin.gridMenuOpen = false;
                    editWin.selectedUid = "";
                }
            }
        }

        // Alignment Grid + Center Crosshairs
        Canvas {
            id: gridCanvas
            anchors.fill: parent
            visible: editWin.showGrid
            property int gSize: editWin.gridSize
            property color lineCol: Theme.alpha(Theme.primary, 0.14)
            property color centerCol: Theme.alpha(Theme.primary, 0.48)

            onGSizeChanged: requestPaint()
            onLineColChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onVisibleChanged: if (visible) requestPaint()

            onPaint: {
                const ctx = getContext("2d");
                ctx.clearRect(0, 0, width, height);
                const step = Math.max(8, gSize);

                ctx.strokeStyle = lineCol;
                ctx.lineWidth = 1;
                ctx.beginPath();
                for (let x = step; x < width; x += step) {
                    ctx.moveTo(x + 0.5, 0);
                    ctx.lineTo(x + 0.5, height);
                }
                for (let y = step; y < height; y += step) {
                    ctx.moveTo(0, y + 0.5);
                    ctx.lineTo(width, y + 0.5);
                }
                ctx.stroke();

                // Center crosshairs
                ctx.strokeStyle = centerCol;
                ctx.lineWidth = 1.2;
                ctx.beginPath();
                ctx.moveTo(Math.round(width / 2) + 0.5, 0);
                ctx.lineTo(Math.round(width / 2) + 0.5, height);
                ctx.moveTo(0, Math.round(height / 2) + 0.5);
                ctx.lineTo(width, Math.round(height / 2) + 0.5);
                ctx.stroke();
            }
        }

        // Draggable Widgets
        Repeater {
            id: editRepeater
            model: editWidgetsModel

            delegate: Item {
                id: dragBox
                required property string uid
                required property string type
                required property real wx
                required property real wy
                required property int index
                readonly property var modelData: ({ uid: uid, type: type, x: wx, y: wy })
                readonly property bool isSel: uid === editWin.selectedUid
                property bool closing: false
                x: wx
                y: wy
                width: editBody.width
                height: editBody.height
                z: index

                Behavior on x { enabled: !boxDrag.isDragging && editWin.visible; SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping; epsilon: 0.5 } }
                Behavior on y { enabled: !boxDrag.isDragging && editWin.visible; SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping; epsilon: 0.5 } }

                function animateOutAndRemove() {
                    if (closing) return;
                    closing = true;
                    delOutAnim.restart();
                }

                SequentialAnimation {
                    id: delOutAnim
                    ParallelAnimation {
                        NumberAnimation { target: editBody; property: "opacity"; to: 0.0; duration: 130; easing.type: Easing.OutQuad }
                        NumberAnimation { target: editBody; property: "scale"; to: 0.80; duration: 140; easing.type: Easing.InCubic }
                    }
                    ScriptAction {
                        script: {
                            const uid = dragBox.modelData.uid;
                            ShellState.removeDesktopWidget(uid);
                            if (editWin.selectedUid === uid) {
                                editWin.selectedUid = ShellState.desktopWidgets.length > 0 ? ShellState.desktopWidgets[0].uid : "";
                            }
                        }
                    }
                }

                WidgetBody {
                    id: editBody
                    widgetData: dragBox.modelData
                    editMode: true
                    selected: dragBox.isSel
                    readonly property bool isNew: dragBox.modelData.uid === editWin.justAddedUid
                    opacity: isNew ? 0.0 : 1.0
                    scale: isNew ? 0.82 : 0.97
                    Component.onCompleted: {
                        if (isNew) editWin.justAddedUid = "";
                        opacity = 1.0;
                        scale = 1.0;
                    }
                    Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutQuad } }
                    Behavior on scale { SpringAnimation { spring: Motion.popSpring; damping: Motion.popDamping } }
                }

                MouseArea {
                    id: boxDrag
                    anchors.fill: parent
                    property bool isDragging: false
                    property real pressX: 0
                    property real pressY: 0
                    property real startBoxX: 0
                    property real startBoxY: 0

                    cursorShape: isDragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.RightButton

                    onPressed: mouse => {
                        if (mouse.button === Qt.RightButton) {
                            ShellState.editingDesktopWidgets = false;
                            return;
                        }
                        editWin.selectedUid = dragBox.modelData.uid;
                        editWin.typeMenuOpen = false;
                        editWin.gridMenuOpen = false;
                        const pt = mapToItem(editWin.contentItem, mouse.x, mouse.y);
                        pressX = pt.x;
                        pressY = pt.y;
                        startBoxX = dragBox.x;
                        startBoxY = dragBox.y;
                        isDragging = true;
                    }
                    onPositionChanged: mouse => {
                        if (!isDragging) return;
                        const pt = mapToItem(editWin.contentItem, mouse.x, mouse.y);
                        const maxX = Math.max(24, editWin.width - dragBox.width);
                        const maxY = Math.max(52, editWin.height - dragBox.height);
                        dragBox.x = Math.max(0, Math.min(maxX, editWin.snapVal(startBoxX + (pt.x - pressX))));
                        dragBox.y = Math.max(0, Math.min(maxY, editWin.snapVal(startBoxY + (pt.y - pressY))));
                    }
                    onReleased: {
                        if (!isDragging) return;
                        const nx = dragBox.x;
                        const ny = dragBox.y;
                        ShellState.moveDesktopWidget(dragBox.uid, nx, ny);
                        isDragging = false;
                    }
                }
            }
        }

        // Top Floating Desktop Widgets Toolbar
        Rectangle {
            id: toolbar
            z: 60
            anchors.top: parent.top
            anchors.topMargin: 12
            anchors.horizontalCenter: parent.horizontalCenter
            height: 44
            width: Math.min(parent.width - 24, toolRow.implicitWidth + 16)
            radius: 16
            color: Theme.alpha(Theme.surfaceContainer, 0.94)
            border.width: 1
            border.color: Theme.glassBorder

            MouseArea { anchors.fill: parent }

            RowLayout {
                id: toolRow
                anchors.fill: parent
                anchors.leftMargin: 10
                anchors.rightMargin: 8
                spacing: 6

                // Title
                Text { text: "󰍜"; color: Theme.fgSurfaceVariant; font.family: Theme.fontMono; font.pixelSize: 14 }
                Text {
                    text: "Desktop Widgets"
                    color: Theme.fgSurface
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                }

                // Widget type dropdown trigger
                Rectangle {
                    id: typeBtn
                    Layout.preferredHeight: 30
                    Layout.preferredWidth: 148
                    radius: 10
                    color: Theme.surfaceContainerHigh
                    border.width: 1
                    border.color: editWin.typeMenuOpen ? Theme.primary : Theme.glassBorder

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 8
                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: ShellState.allDesktopWidgetTypes[editWin.addTypeIdx].label
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                        }
                        Text { text: "󰅀"; color: Theme.fgSurfaceVariant; font.family: Theme.fontMono; font.pixelSize: 12 }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            editWin.gridMenuOpen = false;
                            editWin.typeMenuOpen = !editWin.typeMenuOpen;
                        }
                    }
                }

                // Add (+) button
                Rectangle {
                    Layout.preferredWidth: 30
                    Layout.preferredHeight: 30
                    radius: 10
                    color: Theme.primary
                    Text { anchors.centerIn: parent; text: "󰐕"; color: Theme.fgPrimary; font.family: Theme.fontMono; font.pixelSize: 16 }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            const t = ShellState.allDesktopWidgetTypes[editWin.addTypeIdx].type;
                            ShellState.addDesktopWidget(t);
                            if (ShellState.desktopWidgets.length > 0) {
                                const uid = ShellState.desktopWidgets[ShellState.desktopWidgets.length - 1].uid;
                                editWin.justAddedUid = uid;
                                editWin.selectedUid = uid;
                            }
                        }
                    }
                }

                // Separator
                Rectangle { width: 1; height: 20; color: Theme.glassBorder }

                // Duplicate selected
                Rectangle {
                    Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 10
                    opacity: editWin.selectedWidget ? 1.0 : 0.4
                    color: dupM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                    Text { anchors.centerIn: parent; text: "󰆏"; color: Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 14 }
                    MouseArea {
                        id: dupM; anchors.fill: parent; hoverEnabled: true; enabled: editWin.selectedWidget !== null
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            const src = editWin.selectedWidget;
                            ShellState.addDesktopWidget(src.type);
                            const uid = ShellState.desktopWidgets[ShellState.desktopWidgets.length - 1].uid;
                            const sz = editWin.widgetSize(src.type);
                            const nx = Math.min(Math.max(0, editWin.width - sz.w), editWin.snapVal(Number(src.x || 24) + 24));
                            const ny = Math.min(Math.max(0, editWin.height - sz.h), editWin.snapVal(Number(src.y || 52) + 24));
                            ShellState.moveDesktopWidget(uid, nx, ny);
                            editWin.justAddedUid = uid;
                            editWin.selectedUid = uid;
                        }
                    }
                }

                // Bring forward (layer up)
                Rectangle {
                    Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 10
                    opacity: (editWin.selectedIdx >= 0 && editWin.selectedIdx < ShellState.desktopWidgets.length - 1) ? 1.0 : 0.4
                    color: upM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                    Text { anchors.centerIn: parent; text: "󰜷"; color: Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 14 }
                    MouseArea {
                        id: upM; anchors.fill: parent; hoverEnabled: true
                        enabled: editWin.selectedIdx >= 0 && editWin.selectedIdx < ShellState.desktopWidgets.length - 1
                        cursorShape: Qt.PointingHandCursor
                        onClicked: ShellState.reorderDesktopWidget(editWin.selectedIdx, editWin.selectedIdx + 1)
                    }
                }

                // Send backward (layer down)
                Rectangle {
                    Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 10
                    opacity: editWin.selectedIdx > 0 ? 1.0 : 0.4
                    color: dnM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                    Text { anchors.centerIn: parent; text: "󰜮"; color: Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 14 }
                    MouseArea {
                        id: dnM; anchors.fill: parent; hoverEnabled: true
                        enabled: editWin.selectedIdx > 0
                        cursorShape: Qt.PointingHandCursor
                        onClicked: ShellState.reorderDesktopWidget(editWin.selectedIdx, editWin.selectedIdx - 1)
                    }
                }

                // Center horizontally
                Rectangle {
                    Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 10
                    opacity: editWin.selectedWidget ? 1.0 : 0.4
                    color: chM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                    Text { anchors.centerIn: parent; text: "󰘟"; color: Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 14 }
                    MouseArea {
                        id: chM; anchors.fill: parent; hoverEnabled: true; enabled: editWin.selectedWidget !== null
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            const sz = editWin.widgetSize(editWin.selectedWidget.type);
                            const cx = editWin.snapVal((editWin.width - sz.w) / 2);
                            ShellState.moveDesktopWidget(editWin.selectedUid, cx, editWin.selectedWidget.y);
                        }
                    }
                }

                // Center vertically
                Rectangle {
                    Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 10
                    opacity: editWin.selectedWidget ? 1.0 : 0.4
                    color: cvM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                    Text { anchors.centerIn: parent; text: "󰘠"; color: Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 14 }
                    MouseArea {
                        id: cvM; anchors.fill: parent; hoverEnabled: true; enabled: editWin.selectedWidget !== null
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            const sz = editWin.widgetSize(editWin.selectedWidget.type);
                            const cy = editWin.snapVal((editWin.height - sz.h) / 2);
                            ShellState.moveDesktopWidget(editWin.selectedUid, editWin.selectedWidget.x, cy);
                        }
                    }
                }

                // Delete selected (Shift+click deletes all)
                Rectangle {
                    Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 10
                    opacity: ShellState.desktopWidgets.length > 0 ? (editWin.selectedWidget ? 1.0 : 0.7) : 0.4
                    color: delSelM.containsMouse ? Theme.error : Theme.alpha(Theme.error, 0.25)
                    Text { anchors.centerIn: parent; text: "󰆴"; color: delSelM.containsMouse ? Theme.fgError : Theme.error; font.family: Theme.fontMono; font.pixelSize: 14 }
                    MouseArea {
                        id: delSelM; anchors.fill: parent; hoverEnabled: true; enabled: ShellState.desktopWidgets.length > 0
                        cursorShape: Qt.PointingHandCursor
                        onClicked: mouse => {
                            if (mouse.modifiers & Qt.ShiftModifier) {
                                for (let i = 0; i < editRepeater.count; i++) {
                                    const it = editRepeater.itemAt(i);
                                    if (it && it.animateOutAndRemove) it.animateOutAndRemove();
                                }
                                editWin.selectedUid = "";
                                return;
                            }
                            if (!editWin.selectedWidget) return;
                            if (editWin.selectedIdx >= 0) {
                                const it = editRepeater.itemAt(editWin.selectedIdx);
                                if (it && it.animateOutAndRemove) {
                                    it.animateOutAndRemove();
                                    return;
                                }
                            }
                            const uid = editWin.selectedUid;
                            ShellState.removeDesktopWidget(uid);
                            editWin.selectedUid = ShellState.desktopWidgets.length > 0 ? ShellState.desktopWidgets[0].uid : "";
                        }
                    }
                }

                // Separator
                Rectangle { width: 1; height: 20; color: Theme.glassBorder }

                // Grid toggle
                Rectangle {
                    Layout.preferredHeight: 30
                    Layout.preferredWidth: gridLbl.implicitWidth + 18
                    radius: 10
                    color: editWin.showGrid ? Theme.primary : Theme.surfaceContainerHigh
                    Text {
                        id: gridLbl
                        anchors.centerIn: parent
                        text: "Grid"
                        color: editWin.showGrid ? Theme.fgPrimary : Theme.fgSurface
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: editWin.showGrid = !editWin.showGrid
                    }
                }

                // Grid size dropdown trigger
                Rectangle {
                    id: gridSzBtn
                    Layout.preferredHeight: 30
                    Layout.preferredWidth: 54
                    radius: 10
                    color: Theme.surfaceContainerHigh
                    border.width: 1
                    border.color: editWin.gridMenuOpen ? Theme.primary : Theme.glassBorder

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 9
                        anchors.rightMargin: 6
                        Text { Layout.fillWidth: true; text: editWin.gridSize; color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 11 }
                        Text { text: "󰅀"; color: Theme.fgSurfaceVariant; font.family: Theme.fontMono; font.pixelSize: 12 }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            editWin.typeMenuOpen = false;
                            editWin.gridMenuOpen = !editWin.gridMenuOpen;
                        }
                    }
                }

                // Done button
                Rectangle {
                    Layout.preferredHeight: 30
                    Layout.preferredWidth: doneTxt.implicitWidth + 20
                    radius: 10
                    color: Theme.primary
                    Text {
                        id: doneTxt
                        anchors.centerIn: parent
                        text: "Done"
                        color: Theme.fgPrimary
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: ShellState.editingDesktopWidgets = false
                    }
                }
            }
        }

        // Widget Type Dropdown Menu
        Rectangle {
            z: 70
            opacity: editWin.typeMenuOpen ? 1.0 : 0.0
            visible: opacity > 0.01
            scale: editWin.typeMenuOpen ? 1.0 : 0.92
            transformOrigin: Item.TopLeft
            Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }
            Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
            anchors.top: toolbar.bottom
            anchors.topMargin: 6
            x: toolbar.x + typeBtn.x
            width: 168
            height: typeMenuCol.implicitHeight + 10
            radius: 12
            color: Theme.alpha(Theme.surfaceContainerHigh, 0.96)
            border.width: 1
            border.color: Theme.glassBorder

            Column {
                id: typeMenuCol
                anchors.fill: parent
                anchors.margins: 5
                spacing: 3

                Repeater {
                    model: ShellState.allDesktopWidgetTypes
                    delegate: Rectangle {
                        required property var modelData
                        required property int index
                        width: typeMenuCol.width
                        height: 30
                        radius: 8
                        color: index === editWin.addTypeIdx ? Theme.primaryContainer : (tmM.containsMouse ? Theme.surfaceContainerHighest : "transparent")
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 8
                            Text { text: modelData.icon; color: Theme.primary; font.family: Theme.fontMono; font.pixelSize: 13 }
                            Text { Layout.fillWidth: true; text: modelData.label; color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 11 }
                        }
                        MouseArea {
                            id: tmM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { editWin.addTypeIdx = index; editWin.typeMenuOpen = false; }
                        }
                    }
                }
            }
        }

        // Grid Size Dropdown Menu
        Rectangle {
            z: 70
            opacity: editWin.gridMenuOpen ? 1.0 : 0.0
            visible: opacity > 0.01
            scale: editWin.gridMenuOpen ? 1.0 : 0.92
            transformOrigin: Item.TopLeft
            Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }
            Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
            anchors.top: toolbar.bottom
            anchors.topMargin: 6
            x: toolbar.x + gridSzBtn.x
            width: 64
            height: gridMenuCol.implicitHeight + 10
            radius: 12
            color: Theme.alpha(Theme.surfaceContainerHigh, 0.96)
            border.width: 1
            border.color: Theme.glassBorder

            Column {
                id: gridMenuCol
                anchors.fill: parent
                anchors.margins: 5
                spacing: 3

                Repeater {
                    model: [8, 16, 24, 32]
                    delegate: Rectangle {
                        required property int modelData
                        width: gridMenuCol.width
                        height: 28
                        radius: 8
                        color: modelData === editWin.gridSize ? Theme.primaryContainer : (gmM.containsMouse ? Theme.surfaceContainerHighest : "transparent")
                        Text { anchors.centerIn: parent; text: modelData; color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 11 }
                        MouseArea {
                            id: gmM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: { editWin.gridSize = modelData; editWin.gridMenuOpen = false; }
                        }
                    }
                }
            }
        }
    }
}
