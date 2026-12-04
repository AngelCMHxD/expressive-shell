import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import "../theme"
import "../services"

// M3 Expressive Screen Color Picker (Super+C)
// Freezes the output with grim, caches RGBA pixel data in-memory for 144fps
// live 11x11 pixel loupe inspection, and copies HEX / RGB / HSL via wl-copy.
PanelWindow {
    id: pickerWin

    required property var modelData
    screen: modelData

    readonly property bool isOpen: ShellState.activeOverlay === "colorpicker"
    property bool windowVisible: false
    property int captureSeq: 0
    property string tmpFile: ""
    property string freezePath: ""
    property string errorMsg: ""

    // Cached RGBA pixel buffer for instant zero-subprocess sampling
    property var pixelData: null
    property int pixelW: 0
    property int pixelH: 0

    // Cursor & currently sampled color state
    property real cursorX: width / 2
    property real cursorY: height / 2
    property int curR: 255
    property int curG: 255
    property int curB: 255
    property string curHex: "#FFFFFF"
    property string curRgb: "rgb(255, 255, 255)"
    property string curHsl: "hsl(0, 0%, 100%)"
    property bool hasSample: false
    property string copiedBadge: ""

    readonly property int gridCount: 11
    readonly property int gridHalf: 5
    readonly property int cellPx: 12
    readonly property int loupeSize: gridCount * cellPx // 132px

    visible: windowVisible

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    exclusiveZone: -1
    color: "transparent"

    WlrLayershell.namespace: "expressive-colorpicker"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: isOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    function toHex(r, g, b) {
        function h(v) {
            const s = Math.max(0, Math.min(255, v)).toString(16).toUpperCase();
            return s.length < 2 ? "0" + s : s;
        }
        return "#" + h(r) + h(g) + h(b);
    }

    function toHsl(r, g, b) {
        const rn = r / 255, gn = g / 255, bn = b / 255;
        const max = Math.max(rn, gn, bn), min = Math.min(rn, gn, bn);
        const l = (max + min) / 2;
        let h = 0, s = 0;
        if (max !== min) {
            const d = max - min;
            s = l > 0.5 ? d / (2 - max - min) : d / (max + min);
            if (max === rn) h = (gn - bn) / d + (gn < bn ? 6 : 0);
            else if (max === gn) h = (bn - rn) / d + 2;
            else h = (rn - gn) / d + 4;
            h /= 6;
        }
        return "hsl(" + Math.round(h * 360) + ", " + Math.round(s * 100) + "%, " + Math.round(l * 100) + "%)";
    }

    function hexToRgbTuple(hex) {
        const clean = String(hex || "#000000").replace("#", "");
        const n = parseInt(clean, 16);
        return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
    }

    function formatColor(r, g, b, fmt) {
        if (fmt === "rgb") return "rgb(" + r + ", " + g + ", " + b + ")";
        if (fmt === "hsl") return toHsl(r, g, b);
        return toHex(r, g, b);
    }

    function formatHexInCurrent(hex) {
        const t = hexToRgbTuple(hex);
        return formatColor(t[0], t[1], t[2], ShellState.colorPickerFormat);
    }

    function currentFormatted() {
        return formatColor(curR, curG, curB, ShellState.colorPickerFormat);
    }

    function contrastColor(hexStr) {
        const c = Qt.color(hexStr);
        const lum = 0.299 * c.r + 0.587 * c.g + 0.114 * c.b;
        return lum > 0.58 ? "#111827" : "#FFFFFF";
    }

    function cycleFormat() {
        const order = ["hex", "rgb", "hsl"];
        const idx = order.indexOf(ShellState.colorPickerFormat);
        ShellState.colorPickerFormat = order[(idx + 1) % order.length];
    }

    function sampleAt(mx, my) {
        cursorX = Math.max(0, Math.min(Math.max(0, pickerWin.width - 1), mx));
        cursorY = Math.max(0, Math.min(Math.max(0, pickerWin.height - 1), my));
        if (!pixelData || pixelW <= 0 || pixelH <= 0) return;

        const px = Math.max(0, Math.min(pixelW - 1, Math.round(cursorX)));
        const py = Math.max(0, Math.min(pixelH - 1, Math.round(cursorY)));
        const idx = (py * pixelW + px) * 4;
        curR = pixelData[idx];
        curG = pixelData[idx + 1];
        curB = pixelData[idx + 2];
        curHex = toHex(curR, curG, curB);
        curRgb = "rgb(" + curR + ", " + curG + ", " + curB + ")";
        curHsl = toHsl(curR, curG, curB);
        hasSample = true;
        loupeCanvas.requestPaint();
    }

    function copyColor(hexVal, formattedVal, keepOpen) {
        Quickshell.execDetached(["wl-copy", "-n", formattedVal]);
        ShellState.addPickedColor(hexVal);
        Notifications.pushMock(JSON.stringify({
            appName: "Color Picker",
            appIcon: "color-picker",
            summary: "Copied " + formattedVal,
            body: hexVal + " added to recent colors"
        }));
        if (keepOpen) {
            copiedBadge = "Copied " + formattedVal;
            badgeResetTimer.restart();
        } else {
            ShellState.closeOverlay();
        }
    }

    Timer {
        id: badgeResetTimer
        interval: 1400
        onTriggered: pickerWin.copiedBadge = ""
    }

    Process {
        id: freezeProc
        onExited: code => {
            if (!pickerWin.isOpen) return;
            if (code === 0) {
                pickerWin.errorMsg = "";
                pickerWin.freezePath = "file://" + pickerWin.tmpFile;
                samplerCanvas.loadImage(pickerWin.freezePath);
            } else {
                pickerWin.errorMsg = "Install `grim` & `wl-clipboard` to pick colors";
            }
            pickerWin.windowVisible = true;
            fadeIn.restart();
        }
    }

    onIsOpenChanged: {
        if (isOpen) {
            errorMsg = "";
            hasSample = false;
            copiedBadge = "";
            pixelData = null;
            cursorX = pickerWin.width > 0 ? pickerWin.width / 2 : 960;
            cursorY = pickerWin.height > 0 ? pickerWin.height / 2 : 540;
            rootItem.opacity = 0.0;

            const oldFile = tmpFile;
            captureSeq += 1;
            const outName = modelData ? modelData.name : "0";
            tmpFile = "/tmp/expressive-color-" + outName + "-" + captureSeq + ".png";

            if (freezeProc.running) freezeProc.running = false;
            freezeProc.command = [
                "sh", "-c",
                "rm -f \"$1\" && grim -o \"$2\" \"$3\"",
                "_", oldFile, outName, tmpFile
            ];
            freezeProc.running = true;
        } else {
            if (freezeProc.running) freezeProc.running = false;
            fadeOut.restart();
        }
    }

    Item {
        id: rootItem
        anchors.fill: parent
        focus: pickerWin.isOpen

        Keys.onEscapePressed: ShellState.closeOverlay()
        Keys.onTabPressed: event => {
            pickerWin.cycleFormat();
            event.accepted = true;
        }
        Keys.onReturnPressed: {
            if (pickerWin.hasSample) {
                pickerWin.copyColor(pickerWin.curHex, pickerWin.currentFormatted(), false);
            }
        }
        Keys.onPressed: event => {
            const step = (event.modifiers & Qt.ShiftModifier) ? 10 : 1;
            if (event.key === Qt.Key_Left) {
                pickerWin.sampleAt(pickerWin.cursorX - step, pickerWin.cursorY);
                event.accepted = true;
            } else if (event.key === Qt.Key_Right) {
                pickerWin.sampleAt(pickerWin.cursorX + step, pickerWin.cursorY);
                event.accepted = true;
            } else if (event.key === Qt.Key_Up) {
                pickerWin.sampleAt(pickerWin.cursorX, pickerWin.cursorY - step);
                event.accepted = true;
            } else if (event.key === Qt.Key_Down) {
                pickerWin.sampleAt(pickerWin.cursorX, pickerWin.cursorY + step);
                event.accepted = true;
            } else if (event.key === Qt.Key_Space) {
                pickerWin.cycleFormat();
                event.accepted = true;
            }
        }

        NumberAnimation {
            id: fadeIn
            target: rootItem
            property: "opacity"
            to: 1.0
            duration: Motion.fast
            easing.type: Easing.OutCubic
        }

        NumberAnimation {
            id: fadeOut
            target: rootItem
            property: "opacity"
            to: 0.0
            duration: 120
            easing.type: Easing.InCubic
            onStopped: {
                if (!pickerWin.isOpen) {
                    pickerWin.windowVisible = false;
                    if (pickerWin.freezePath) {
                        samplerCanvas.unloadImage(pickerWin.freezePath);
                    }
                    pickerWin.freezePath = "";
                    pickerWin.pixelData = null;
                    if (pickerWin.tmpFile) {
                        Quickshell.execDetached(["rm", "-f", pickerWin.tmpFile]);
                    }
                }
            }
        }

        // Frozen screen image
        Image {
            id: freezeImg
            anchors.fill: parent
            source: pickerWin.freezePath
            fillMode: Image.Stretch
            asynchronous: false
            cache: false
        }

        // Off-screen pixel sampler (reads RGBA buffer once per capture)
        Canvas {
            id: samplerCanvas
            width: pickerWin.width
            height: pickerWin.height
            opacity: 0.001
            enabled: false
            onImageLoaded: requestPaint()
            onPaint: {
                if (!pickerWin.freezePath || !isImageLoaded(pickerWin.freezePath)) return;
                if (width <= 0 || height <= 0) return;
                const ctx = getContext("2d");
                ctx.clearRect(0, 0, width, height);
                ctx.drawImage(pickerWin.freezePath, 0, 0, width, height);
                const imgData = ctx.getImageData(0, 0, width, height);
                pickerWin.pixelData = imgData.data;
                pickerWin.pixelW = width;
                pickerWin.pixelH = height;
                pickerWin.sampleAt(pickerWin.cursorX, pickerWin.cursorY);
            }
        }

        // Fullscreen pointer surface
        MouseArea {
            id: pickerMouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.CrossCursor

            onEntered: {
                rootItem.forceActiveFocus();
                pickerWin.sampleAt(mouseX, mouseY);
            }
            onPositionChanged: mouse => {
                pickerWin.sampleAt(mouse.x, mouse.y);
            }
            onClicked: mouse => {
                if (!pickerWin.hasSample) return;
                const keepOpen = (mouse.button === Qt.RightButton) || Boolean(mouse.modifiers & Qt.ShiftModifier);
                pickerWin.copyColor(pickerWin.curHex, pickerWin.currentFormatted(), keepOpen);
            }
            onWheel: wheel => {
                pickerWin.cycleFormat();
                wheel.accepted = true;
            }
        }

        // Magnifier Loupe + Live Color HUD (follows cursor, auto-flips near edges)
        Item {
            id: loupeGroup
            visible: pickerWin.hasSample && (pickerMouse.containsMouse || Quickshell.screens.length === 1) && !dockMouse.containsMouse

            readonly property real pad: 22
            readonly property real hudW: 214
            readonly property real hudH: 88
            readonly property bool flipLeft: (pickerWin.cursorX + pad + pickerWin.loupeSize + 12 + hudW) > pickerWin.width
            readonly property bool flipUp: (pickerWin.cursorY + pad + pickerWin.loupeSize) > pickerWin.height

            readonly property real loupeX: flipLeft
                ? Math.max(12, pickerWin.cursorX - pad - pickerWin.loupeSize)
                : Math.min(pickerWin.width - pickerWin.loupeSize - 12, pickerWin.cursorX + pad)
            readonly property real loupeY: flipUp
                ? Math.max(12, pickerWin.cursorY - pad - pickerWin.loupeSize)
                : Math.min(pickerWin.height - pickerWin.loupeSize - 12, pickerWin.cursorY + pad)

            // Outer M3 squircle loupe lens
            Rectangle {
                id: loupeCard
                x: loupeGroup.loupeX
                y: loupeGroup.loupeY
                width: pickerWin.loupeSize
                height: pickerWin.loupeSize
                radius: 28
                color: Theme.surfaceContainerLowest
                border.width: 3
                border.color: pickerWin.curHex

                Behavior on border.color { ColorAnimation { duration: 60 } }

                ClippingRectangle {
                    anchors.fill: parent
                    anchors.margins: 3
                    radius: 25
                    color: "transparent"

                    Canvas {
                        id: loupeCanvas
                        anchors.fill: parent
                        onPaint: {
                            const ctx = getContext("2d");
                            ctx.clearRect(0, 0, width, height);
                            if (!pickerWin.pixelData || pickerWin.pixelW <= 0 || pickerWin.pixelH <= 0) return;

                            const cx = Math.round(pickerWin.cursorX);
                            const cy = Math.round(pickerWin.cursorY);
                            const half = pickerWin.gridHalf;
                            const stepX = width / pickerWin.gridCount;
                            const stepY = height / pickerWin.gridCount;

                            for (let gy = -half; gy <= half; gy++) {
                                const sy = Math.max(0, Math.min(pickerWin.pixelH - 1, cy + gy));
                                for (let gx = -half; gx <= half; gx++) {
                                    const sx = Math.max(0, Math.min(pickerWin.pixelW - 1, cx + gx));
                                    const idx = (sy * pickerWin.pixelW + sx) * 4;
                                    const r = pickerWin.pixelData[idx];
                                    const g = pickerWin.pixelData[idx + 1];
                                    const b = pickerWin.pixelData[idx + 2];
                                    ctx.fillStyle = "rgb(" + r + "," + g + "," + b + ")";
                                    ctx.fillRect((gx + half) * stepX, (gy + half) * stepY, Math.ceil(stepX), Math.ceil(stepY));
                                }
                            }

                            // Subtle pixel grid lines
                            ctx.strokeStyle = "rgba(255, 255, 255, 0.14)";
                            ctx.lineWidth = 1;
                            for (let i = 1; i < pickerWin.gridCount; i++) {
                                const px = Math.round(i * stepX) + 0.5;
                                const py = Math.round(i * stepY) + 0.5;
                                ctx.beginPath();
                                ctx.moveTo(px, 0);
                                ctx.lineTo(px, height);
                                ctx.stroke();
                                ctx.beginPath();
                                ctx.moveTo(0, py);
                                ctx.lineTo(width, py);
                                ctx.stroke();
                            }

                            // Center pixel crosshair box
                            const midX = half * stepX;
                            const midY = half * stepY;
                            ctx.strokeStyle = "#FFFFFF";
                            ctx.lineWidth = 2;
                            ctx.strokeRect(midX + 1, midY + 1, stepX - 2, stepY - 2);
                            ctx.strokeStyle = "#111827";
                            ctx.lineWidth = 1;
                            ctx.strokeRect(midX + 2.5, midY + 2.5, stepX - 5, stepY - 5);
                        }
                    }
                }
            }

            // Adjacent live color HUD pill
            Rectangle {
                id: hudCard
                x: loupeGroup.flipLeft
                    ? Math.max(12, loupeCard.x - width - 10)
                    : Math.min(pickerWin.width - width - 12, loupeCard.x + loupeCard.width + 10)
                y: Math.max(12, Math.min(pickerWin.height - height - 12, loupeCard.y + (loupeCard.height - height) / 2))
                width: loupeGroup.hudW
                height: loupeGroup.hudH
                radius: Theme.radiusLarge
                color: Theme.alpha(Theme.surfaceContainer, 0.94)
                border.width: 1.5
                border.color: Theme.alpha(Theme.outlineVariant, 0.8)

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 12

                    // Live swatch
                    Rectangle {
                        Layout.preferredWidth: 38
                        Layout.preferredHeight: 38
                        radius: 19
                        color: pickerWin.curHex
                        border.width: 2
                        border.color: Theme.alpha(pickerWin.contrastColor(pickerWin.curHex), 0.35)
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Text {
                                Layout.fillWidth: true
                                text: pickerWin.currentFormatted()
                                color: Theme.fgSurface
                                font.family: Theme.fontMono
                                font.pixelSize: 13
                                font.weight: Font.Bold
                                elide: Text.ElideRight
                            }

                            Rectangle {
                                implicitWidth: fmtBadgeTxt.implicitWidth + 10
                                implicitHeight: 18
                                radius: 9
                                color: Theme.primaryContainer
                                Text {
                                    id: fmtBadgeTxt
                                    anchors.centerIn: parent
                                    text: ShellState.colorPickerFormat.toUpperCase()
                                    color: Theme.fgPrimaryContainer
                                    font.family: Theme.fontSans
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                }
                            }
                        }

                        Text {
                            Layout.fillWidth: true
                            text: ShellState.colorPickerFormat === "hex" ? pickerWin.curRgb : pickerWin.curHex
                            color: Theme.fgSurfaceVariant
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }

                        Text {
                            Layout.fillWidth: true
                            text: ShellState.colorPickerFormat === "hsl" ? pickerWin.curRgb : pickerWin.curHsl
                            color: Theme.fgSurfaceVariant
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }

        // Bottom floating M3 Expressive toolbar (format pills + recent swatches + hints)
        Rectangle {
            id: bottomDock
            visible: pickerMouse.containsMouse || Quickshell.screens.length === 1
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 28
            implicitWidth: dockRow.implicitWidth + 24
            implicitHeight: dockRow.implicitHeight + 16
            radius: 26
            color: Theme.alpha(Theme.surfaceContainer, 0.94)
            border.width: 1.5
            border.color: Theme.alpha(Theme.outlineVariant, 0.8)

            // Catch hover & clicks so dock interactions don't trigger pixel picking
            MouseArea {
                id: dockMouse
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.AllButtons
            }

            RowLayout {
                id: dockRow
                anchors.centerIn: parent
                spacing: 10

                // Format switcher pills (with gliding active indicator)
                Item {
                    id: fmtSwitcher
                    implicitWidth: fmtRow.implicitWidth
                    implicitHeight: 30

                    readonly property int activeIndex: Math.max(0, ["hex", "rgb", "hsl"].indexOf(ShellState.colorPickerFormat))
                    readonly property var activeItem: (fmtRepeater.count > activeIndex && fmtRow.width > 0)
                        ? fmtRepeater.itemAt(activeIndex)
                        : null

                    Rectangle {
                        id: fmtActivePill
                        x: fmtSwitcher.activeItem ? fmtSwitcher.activeItem.x : 0
                        y: 0
                        width: fmtSwitcher.activeItem ? fmtSwitcher.activeItem.width : 0
                        height: 30
                        radius: 15
                        color: Theme.primaryContainer
                        visible: width > 0

                        Behavior on x { enabled: pickerWin.windowVisible; SpringAnimation { spring: 10.0; damping: 0.68; epsilon: 0.4 } }
                        Behavior on width { enabled: pickerWin.windowVisible; SpringAnimation { spring: 10.0; damping: 0.68; epsilon: 0.4 } }
                    }

                    Row {
                        id: fmtRow
                        spacing: 4
                        Repeater {
                            id: fmtRepeater
                            model: ["hex", "rgb", "hsl"]
                            delegate: Rectangle {
                                required property string modelData
                                readonly property bool active: ShellState.colorPickerFormat === modelData
                                implicitWidth: fmtLbl.implicitWidth + 18
                                implicitHeight: 30
                                radius: 15
                                color: (!active && fmtM.containsMouse) ? Theme.surfaceContainerHigh : "transparent"
                                Behavior on color { ColorAnimation { duration: Motion.fast } }

                                Text {
                                    id: fmtLbl
                                    anchors.centerIn: parent
                                    text: modelData.toUpperCase()
                                    color: active ? Theme.fgPrimaryContainer : Theme.fgSurfaceVariant
                                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    font.weight: active ? Font.Bold : Font.Medium
                                }

                                MouseArea {
                                    id: fmtM
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: ShellState.colorPickerFormat = modelData
                                }
                            }
                        }
                    }
                }

                // Divider when recent colors exist
                Rectangle {
                    visible: (ShellState.recentPickedColors || []).length > 0
                    width: 1
                    height: 22
                    color: Theme.outlineVariant
                }

                // Recent picked colors
                Row {
                    visible: (ShellState.recentPickedColors || []).length > 0
                    spacing: 6
                    Repeater {
                        model: ShellState.recentPickedColors || []
                        delegate: Rectangle {
                            required property string modelData
                            width: 24
                            height: 24
                            radius: 12
                            color: modelData
                            border.width: swatchM.containsMouse ? 2.5 : 1.5
                            border.color: swatchM.containsMouse ? Theme.primary : Theme.alpha(pickerWin.contrastColor(modelData), 0.35)
                            scale: swatchM.pressed ? 0.88 : (swatchM.containsMouse ? 1.12 : 1.0)
                            Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }

                            MouseArea {
                                id: swatchM
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: mouse => {
                                    const keepOpen = (mouse.button === Qt.RightButton) || Boolean(mouse.modifiers & Qt.ShiftModifier);
                                    pickerWin.copyColor(modelData, pickerWin.formatHexInCurrent(modelData), keepOpen);
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    width: 1
                    height: 22
                    color: Theme.outlineVariant
                }

                // Status / Hint text
                Text {
                    text: pickerWin.copiedBadge.length > 0
                        ? pickerWin.copiedBadge
                        : "Click copy  •  Shift+Click multi  •  Tab format  •  Esc"
                    color: pickerWin.copiedBadge.length > 0 ? Theme.primary : Theme.fgSurfaceVariant
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    font.weight: pickerWin.copiedBadge.length > 0 ? Font.SemiBold : Font.Normal
                }
            }
        }

        // Error pill (only shown if grim failed)
        Rectangle {
            visible: pickerWin.errorMsg.length > 0
            anchors.centerIn: parent
            implicitWidth: errTxt.implicitWidth + 32
            implicitHeight: errTxt.implicitHeight + 20
            radius: Theme.radiusLarge
            color: Theme.error
            Text {
                id: errTxt
                anchors.centerIn: parent
                text: pickerWin.errorMsg
                color: Theme.fgError
                font.family: Theme.fontSans
                font.pixelSize: 13
                font.weight: Font.Medium
            }
        }
    }
}
