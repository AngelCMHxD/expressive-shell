import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Services.SystemTray
import "../theme"
import "../services"

// Android 17 Material 3 Expressive Quick Settings Shade
PanelWindow {
    id: qsWin

    required property var modelData
    screen: modelData

    readonly property bool isOpen: ShellState.activeOverlay === "quicksettings" && Umbriel.isOverlayOutput(modelData)
    property bool windowVisible: false
    property bool morphStart: false
    property bool morphBehaviorsEnabled: false
    visible: windowVisible

    Timer {
        id: morphOutTimer
        interval: 45
        onTriggered: {
            if (!qsWin.isOpen) {
                qsWin.windowVisible = false;
                card.state = "closed";
            }
        }
    }

    // Active sub-page inside the control center: "" | "wifi" | "bluetooth" | "audio" | "settings" | "templates" | "wallpaper_settings" | "customize" | "sysmon"
    property string activePage: ""
    property string settingsTab: "general"
    property string displayedSettingsTab: "general"
    property int settingsTabDir: 1
    property string passwordTargetSsid: ""

    // Floating tooltip overlay (lives outside `card` so tooltips can extend past panel edges without clipping)
    property Item activeTooltipTarget: null
    property string activeTooltipText: ""
    property string displayedTooltipText: ""
    property real activeTooltipX: 0
    property real activeTooltipY: 0
    property bool tooltipSlideEnabled: false

    Timer {
        id: tooltipHideTimer
        interval: 90
        repeat: false
        onTriggered: {
            qsWin.activeTooltipTarget = null;
            qsWin.activeTooltipText = "";
        }
    }

    function showTooltip(target, text) {
        if (!target || !text) {
            hideTooltip(target, true);
            return;
        }
        tooltipHideTimer.stop();
        const pt = target.mapToItem(qsWin.contentItem, target.width / 2, target.height);
        const alreadyVisible = floatingTooltip.opacity > 0.15;
        tooltipSlideEnabled = alreadyVisible;
        activeTooltipTarget = target;
        activeTooltipText = text;
        displayedTooltipText = text;
        activeTooltipX = pt.x;
        activeTooltipY = pt.y + 6;
    }

    function hideTooltip(target, immediate) {
        if (!target || activeTooltipTarget === target) {
            if (immediate) {
                tooltipHideTimer.stop();
                activeTooltipTarget = null;
                activeTooltipText = "";
            } else {
                tooltipHideTimer.restart();
            }
        }
    }

    function switchSettingsTab(nextTab) {
        if (nextTab === settingsTab) return;
        const order = ["general", "desktop", "power", "look", "system"];
        const curIdx = order.indexOf(settingsTab);
        const nextIdx = order.indexOf(nextTab);
        settingsTabDir = (nextIdx >= curIdx) ? 1 : -1;
        settingsTab = nextTab;
        settingsTabAnim.restart();
    }
    property int pageSlideDir: 1

    onIsOpenChanged: {
        if (isOpen) {
            morphOutTimer.stop();
            passwordTargetSsid = "";
            const initial = ShellState.qsInitialPage || "";
            ShellState.qsInitialPage = "";
            if (initial) {
                openSubPage(initial);
            } else {
                activePage = "";
            }
            const doMorph = ShellState.overlaysShareRegion(ShellState.previousOverlay, "quicksettings")
                && ShellState.morphFromW > 40 && ShellState.morphFromH > 40;
            morphBehaviorsEnabled = false;
            morphStart = doMorph;
            if (doMorph) {
                pageSlideDir = ShellState.overlaySlideDir(ShellState.previousOverlay, "quicksettings");
                mainCol.opacity = 0.0;
                subPageCol.opacity = 0.0;
            } else {
                mainCol.opacity = 1.0;
                subPageCol.opacity = 1.0;
                mainPageSlide.x = 0;
                subPageSlide.x = 0;
            }
            card.state = doMorph ? "morph" : "closed";
            windowVisible = true;
            if (doMorph) morphBehaviorsEnabled = true;
            openTrigger.restart();
        } else {
            hideTooltip(null, true);
            openTrigger.stop();
            if (ShellState.overlaysShareRegion("quicksettings", ShellState.activeOverlay)) {
                morphOutTimer.restart();
            } else {
                card.state = "closed";
            }
        }
    }

    function openSubPage(page) {
        hideTooltip(null, true);
        pageSlideDir = 1;
        passwordTargetSsid = "";
        activePage = page;
        if (page === "wifi") SystemStatus.refreshWifiNetworks(true);
        else if (page === "bluetooth") SystemStatus.refreshBtDevices();
        else if (page === "audio") {
            syncAudioAppsModel();
            SystemStatus.refreshAudioDetails();
        } else if (page === "settings" || page === "templates") {
            if (page === "settings") {
                settingsTab = "general";
                displayedSettingsTab = "general";
                settingsTabSlide.x = 0;
                settingsTabCol.opacity = 1.0;
            }
            ShellState.refreshTemplates();
        } else if (page === "sysmon") {
            SystemMonitor.refresh();
        }
        if (card.state === "open") subPageSlideAnim.restart();
    }

    function goBackPage() {
        pageSlideDir = -1;
        passwordTargetSsid = "";
        if (activePage === "templates" || activePage === "wallpaper_settings") {
            activePage = "settings";
            subPageSlideAnim.restart();
        } else {
            activePage = "";
            mainPageSlideAnim.restart();
        }
    }

    // Incremental ListModel for per-app audio streams so dragging a slider never recreates delegates
    ListModel {
        id: audioAppsModel
    }

    function syncAudioAppsModel() {
        const list = (SystemStatus.audioApps || []).slice(0, 6);
        const nextIds = new Set(list.map(a => a.id));

        for (let i = audioAppsModel.count - 1; i >= 0; i--) {
            if (!nextIds.has(audioAppsModel.get(i).streamId)) {
                audioAppsModel.remove(i);
            }
        }

        for (let target = 0; target < list.length; target++) {
            const a = list[target];
            let cur = -1;
            for (let j = target; j < audioAppsModel.count; j++) {
                if (audioAppsModel.get(j).streamId === a.id) {
                    cur = j;
                    break;
                }
            }
            if (cur === -1) {
                audioAppsModel.insert(target, {
                    streamId: a.id,
                    name: a.name || "Audio stream",
                    media: a.media || "",
                    muted: Boolean(a.muted),
                    volume: Number(a.volume || 0)
                });
            } else {
                if (cur !== target) audioAppsModel.move(cur, target, 1);
                const row = audioAppsModel.get(target);
                if (row.name !== (a.name || "Audio stream")) audioAppsModel.setProperty(target, "name", a.name || "Audio stream");
                if (row.media !== (a.media || "")) audioAppsModel.setProperty(target, "media", a.media || "");
                if (row.muted !== Boolean(a.muted)) audioAppsModel.setProperty(target, "muted", Boolean(a.muted));
                if (Math.abs(row.volume - Number(a.volume || 0)) > 0.002) {
                    audioAppsModel.setProperty(target, "volume", Number(a.volume || 0));
                }
            }
        }
    }

    Connections {
        target: SystemStatus
        function onAudioAppsChanged() {
            qsWin.syncAudioAppsModel();
        }
    }

    Timer {
        id: openTrigger
        interval: 25
        onTriggered: {
            const wasMorph = qsWin.morphStart;
            qsWin.morphBehaviorsEnabled = true;
            qsWin.morphStart = false;
            card.state = "open";
            if (wasMorph) {
                if (qsWin.activePage === "") mainPageSlideAnim.restart();
                else subPageSlideAnim.restart();
            }
            ShellState.reportOverlayGeometry("quicksettings", 372, card.targetH, 12);
        }
    }

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    exclusiveZone: 0
    color: "transparent"

    WlrLayershell.namespace: "expressive-shade"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: isOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    // Click outside to close
    MouseArea {
        anchors.fill: parent
        onClicked: ShellState.closeOverlay()
    }

    // Shared pill-chip selector row (used by Idle & Battery settings cards)
    component SettingChipRow: RowLayout {
        property string label: ""
        property var options: []
        property var currentValue: null
        property color activeColor: Theme.primary
        property color activeFgColor: Theme.fgPrimary
        property bool allowCustom: false
        property int customFactor: 1
        property string customSuffix: ""
        property int customMin: 1
        property int customMax: 999
        signal picked(var val)

        Layout.fillWidth: true
        spacing: 4

        Text {
            text: label
            Layout.preferredWidth: 46
            color: Theme.fgSurfaceVariant
            font.family: Theme.fontSans
            font.pixelSize: 10
            font.weight: Font.Medium
        }

        Repeater {
            model: options
            delegate: Rectangle {
                required property var modelData
                readonly property bool sel: currentValue === modelData.val
                Layout.fillWidth: true
                Layout.preferredHeight: 24
                radius: 12
                color: sel ? activeColor : Theme.surfaceContainerHighest
                Behavior on color { ColorAnimation { duration: Motion.fast } }

                Text {
                    anchors.centerIn: parent
                    text: modelData.label
                    color: sel ? activeFgColor : Theme.fgSurface
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                    font.weight: sel ? Font.DemiBold : Font.Medium
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: picked(modelData.val)
                }
            }
        }

        // Optional manual numeric input pill
        Rectangle {
            visible: allowCustom
            Layout.preferredWidth: 46
            Layout.preferredHeight: 26
            radius: 13
            color: customEdit.activeFocus ? Theme.surfaceContainerHighest : Theme.surfaceContainer
            border.width: customEdit.activeFocus ? 1.5 : 1
            border.color: customEdit.activeFocus ? activeColor : Theme.glassBorder

            Row {
                anchors.centerIn: parent
                spacing: 1
                TextInput {
                    id: customEdit
                    width: 24
                    horizontalAlignment: TextInput.AlignRight
                    text: currentValue > 0 ? String(Math.round(currentValue / customFactor)) : ""
                    color: Theme.fgSurface
                    font.family: Theme.fontMono
                    font.pixelSize: 10
                    font.weight: Font.DemiBold
                    maximumLength: 3
                    selectByMouse: true
                    validator: IntValidator { bottom: customMin; top: customMax }
                    onEditingFinished: {
                        const n = parseInt(text, 10);
                        if (!isNaN(n) && n >= customMin && n <= customMax) {
                            picked(n * customFactor);
                        }
                    }
                    Keys.onReturnPressed: { focus = false; editingFinished(); }
                }
                Text {
                    visible: customSuffix.length > 0
                    text: customSuffix
                    color: Theme.fgSurfaceVariant
                    font.family: Theme.fontMono
                    font.pixelSize: 10
                }
            }
        }
    }

    // =========================================================================
    // Reusable M3 Expressive Dropdown (expands to show selectable options)
    // =========================================================================
    component A17Dropdown: Item {
        id: dd
        property var options: []      // [{ val: "...", label: "..." }]
        property string currentValue: ""
        property bool disabled: false
        property bool open: false
        signal picked(string val)

        readonly property string currentLabel: {
            for (let i = 0; i < options.length; i++) {
                if (options[i].val === currentValue) return options[i].label;
            }
            return options.length > 0 ? options[0].label : "";
        }

        implicitWidth: ddBtn.implicitWidth
        implicitHeight: 28
        z: open ? 80 : 1

        Rectangle {
            id: ddBtn
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: 28
            implicitWidth: ddRow.implicitWidth + 18
            width: implicitWidth
            radius: 14
            color: (ddM.containsMouse || dd.open) ? Theme.surfaceContainerHighest : Theme.surfaceContainer
            border.width: 1
            border.color: dd.open ? Theme.primary : Theme.glassBorder
            opacity: dd.disabled ? 0.45 : 1.0
            Behavior on color { ColorAnimation { duration: Motion.fast } }

            RowLayout {
                id: ddRow
                anchors.centerIn: parent
                spacing: 5
                Text {
                    text: dd.currentLabel
                    color: Theme.fgSurface
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    font.weight: Font.Medium
                }
                Text {
                    text: dd.open ? "󰅃" : "󰅀"
                    color: Theme.fgSurfaceVariant
                    font.family: Theme.fontMono
                    font.pixelSize: 11
                }
            }

            MouseArea {
                id: ddM
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: dd.open = !dd.open
            }
        }

        // Expanded dropdown menu
        Rectangle {
            id: ddMenu
            visible: opacity > 0.01
            anchors.right: parent.right
            anchors.top: ddBtn.bottom
            anchors.topMargin: 4
            width: Math.max(ddBtn.width, ddCol.implicitWidth + 12)
            height: ddCol.implicitHeight + 10
            radius: 14
            color: Theme.glassSurfaceHigh
            border.width: 1
            border.color: Theme.glassBorder
            z: 90

            opacity: dd.open ? 1.0 : 0.0
            scale: dd.open ? 1.0 : 0.92
            transformOrigin: Item.TopRight
            Behavior on opacity { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
            Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }

            ColumnLayout {
                id: ddCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 5
                spacing: 2

                Repeater {
                    model: dd.options

                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool isSel: modelData.val === dd.currentValue
                        Layout.fillWidth: true
                        Layout.preferredHeight: 28
                        radius: 9
                        color: isSel
                            ? Theme.primaryContainer
                            : (optM.containsMouse ? Theme.surfaceContainerHighest : "transparent")
                        Behavior on color { ColorAnimation { duration: Motion.fast } }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.leftMargin: 10
                            anchors.right: parent.right
                            anchors.rightMargin: 10
                            text: modelData.label
                            color: isSel ? Theme.fgPrimaryContainer : Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            font.weight: isSel ? Font.DemiBold : Font.Medium
                        }

                        MouseArea {
                            id: optM
                            anchors.fill: parent
                            enabled: dd.open
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                dd.open = false;
                                dd.picked(modelData.val);
                            }
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // Android 17 Split-Track Expressive Slider (detached vertical handle + smart-flipping icon)
    // =========================================================================
    component A17Slider: Item {
        id: slider
        property string icon: ""
        property real value: 0.5
        property bool muted: false
        signal valueEdited(real v)

        Layout.fillWidth: true
        Layout.preferredHeight: 40

        // Local drag mirror so dragging is always instant and never fights external updates
        property real animValue: Math.max(0.0, Math.min(1.0, value))
        Behavior on animValue {
            enabled: !dragArea.isDragging
            NumberAnimation { duration: 280; easing.type: Easing.OutCubic }
        }

        readonly property real handleW: 4
        readonly property real gap: 5
        readonly property real minX: handleW / 2
        readonly property real maxX: Math.max(minX + 1, width - handleW / 2)
        readonly property real handleX: minX + (maxX - minX) * animValue
        readonly property real rightTrackW: Math.max(0, width - (handleX + handleW / 2 + gap))
        // Flip icon to the left of the handle before the right track gets too tight for it
        readonly property bool iconOnLeft: rightTrackW < 34

        Canvas {
            id: sliderCanvas
            anchors.fill: parent

            property real val: slider.animValue
            property color activeCol: slider.muted ? Theme.outlineVariant : Theme.primary
            property color trackCol: Theme.surfaceContainerHigh

            onValChanged: requestPaint()
            onActiveColChanged: requestPaint()
            onTrackColChanged: requestPaint()
            onWidthChanged: requestPaint()

            function drawAsymRect(ctx, x, y, w, h, rL, rR) {
                if (w <= 1) return;
                const rl = Math.min(rL, w / 2, h / 2);
                const rr = Math.min(rR, w / 2, h / 2);
                ctx.beginPath();
                ctx.moveTo(x + rl, y);
                ctx.lineTo(x + w - rr, y);
                ctx.quadraticCurveTo(x + w, y, x + w, y + rr);
                ctx.lineTo(x + w, y + h - rr);
                ctx.quadraticCurveTo(x + w, y + h, x + w - rr, y + h);
                ctx.lineTo(x + rl, y + h);
                ctx.quadraticCurveTo(x, y + h, x, y + h - rl);
                ctx.lineTo(x, y + rl);
                ctx.quadraticCurveTo(x, y, x + rl, y);
                ctx.closePath();
                ctx.fill();
            }

            onPaint: {
                const ctx = getContext("2d");
                ctx.clearRect(0, 0, width, height);

                const barH = 34;
                const barY = (height - barH) / 2;
                const gap = slider.gap;
                const handleW = slider.handleW;
                const handleX = slider.handleX;

                // Left active bar (fills cleanly all the way to handle at 100%, vanishes cleanly at 0%)
                const leftW = Math.max(0, handleX - handleW / 2 - gap);
                if (leftW > 1.5) {
                    ctx.fillStyle = activeCol;
                    drawAsymRect(ctx, 0, barY, leftW, barH, 12, 4);
                }

                // Detached tall vertical handle pill
                ctx.fillStyle = activeCol;
                drawAsymRect(ctx, handleX - handleW / 2, 1, handleW, height - 2, 2, 2);

                // Right inactive track (vanishes cleanly at 100%)
                const rightX = handleX + handleW / 2 + gap;
                const rightW = Math.max(0, width - rightX);
                if (rightW > 1.5) {
                    ctx.fillStyle = trackCol;
                    drawAsymRect(ctx, rightX, barY, rightW, barH, 4, 12);
                }
            }
        }

        // Decorative slider icon (never clickable): sits in the right track while there is room,
        // and flips smoothly to the left of the handle before it can be covered or clipped
        Text {
            id: rightSideIcon
            anchors.verticalCenter: parent.verticalCenter
            x: slider.width - 28
            text: slider.icon
            color: Theme.fgSurface
            font.family: Theme.fontMono
            font.pixelSize: 16
            opacity: slider.iconOnLeft ? 0.0 : 1.0
            Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutQuad } }
        }

        Text {
            id: leftSideIcon
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(10, slider.handleX - slider.handleW / 2 - slider.gap - 28)
            text: slider.icon
            color: slider.muted ? Theme.fgSurface : Theme.fgPrimary
            font.family: Theme.fontMono
            font.pixelSize: 16
            opacity: slider.iconOnLeft ? 1.0 : 0.0
            Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutQuad } }
            Behavior on color { ColorAnimation { duration: Motion.fast } }
        }

        MouseArea {
            id: dragArea
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            property bool isDragging: false
            property real pressX: 0

            function updateFromX(mx) {
                const span = Math.max(1, slider.maxX - slider.minX);
                const v = Math.max(0, Math.min(1, (mx - slider.minX) / span));
                slider.valueEdited(v);
            }
            onPressed: mouse => {
                isDragging = false;
                pressX = mouse.x;
                updateFromX(mouse.x);
            }
            onPositionChanged: mouse => {
                if (!pressed) return;
                if (!isDragging && Math.abs(mouse.x - pressX) > 4) {
                    isDragging = true;
                }
                if (isDragging) updateFromX(mouse.x);
            }
            onReleased: isDragging = false
            onCanceled: isDragging = false
        }
    }

    // =========================================================================
    // Android 17 Split-Action 2x1 Tile (left icon toggles on/off; body opens menu)
    // =========================================================================
    component SplitTile: Rectangle {
        id: stile
        property string icon: ""
        property string label: ""
        property string sublabel: ""
        property bool active: false
        property bool squishBoost: false
        property real expandAmt: (bodyMouse.pressed || iconMouse.pressed || squishBoost) ? 1.0 : 0.0
        signal toggleClicked()
        signal menuClicked()

        Behavior on expandAmt {
            SpringAnimation { spring: 16.0; damping: 0.52; epsilon: 0.002 }
        }

        Timer {
            id: stileImpulse
            interval: 45
            onTriggered: stile.squishBoost = false
        }

        function triggerSquish() {
            squishBoost = true;
            stileImpulse.restart();
        }

        height: 64
        // Android 17 M3E: full pill when inactive, expressive rounded-rect when active
        radius: active ? 20 : 32
        color: active
            ? (bodyMouse.containsMouse ? Theme.alpha(Theme.primaryContainer, 0.95) : Theme.primaryContainer)
            : (bodyMouse.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh)

        Behavior on radius { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
        Behavior on color { ColorAnimation { duration: Motion.fast } }

        // Body click opens configuration sub-menu
        MouseArea {
            id: bodyMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                stile.triggerSquish();
                stile.menuClicked();
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 9
            anchors.rightMargin: 12
            spacing: 10

            // Left toggle button (morphs concentrically with outer tile: circle inactive -> rounded squircle active)
            Rectangle {
                id: iconCircle
                Layout.preferredWidth: 46
                Layout.preferredHeight: 46
                radius: stile.active ? 12 : 23
                color: stile.active
                    ? (iconMouse.containsMouse ? Theme.primary : Theme.alpha(Theme.primary, 0.24))
                    : (iconMouse.containsMouse ? Theme.outlineVariant : Theme.surfaceContainerHighest)

                scale: iconMouse.pressed ? 0.90 : (iconMouse.containsMouse ? 1.05 : 1.0)
                Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                Behavior on radius { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                Behavior on color { ColorAnimation { duration: Motion.fast } }

                Text {
                    anchors.centerIn: parent
                    text: stile.icon
                    color: stile.active
                        ? (iconMouse.containsMouse ? Theme.fgPrimary : Theme.fgPrimaryContainer)
                        : Theme.fgSurface
                    font.family: Theme.fontMono
                    font.pixelSize: 19
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                }

                MouseArea {
                    id: iconMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        stile.triggerSquish();
                        stile.toggleClicked();
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                Text {
                    Layout.fillWidth: true
                    text: stile.label
                    elide: Text.ElideRight
                    color: stile.active ? Theme.fgPrimaryContainer : Theme.fgSurface
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                }

                Text {
                    Layout.fillWidth: true
                    visible: stile.sublabel.length > 0
                    text: stile.sublabel
                    elide: Text.ElideRight
                    color: stile.active
                        ? Theme.alpha(Theme.fgPrimaryContainer, 0.78)
                        : Theme.fgSurfaceVariant
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                }
            }

            Text {
                text: "󰅂"
                color: stile.active
                    ? Theme.alpha(Theme.fgPrimaryContainer, 0.7)
                    : Theme.fgSurfaceVariant
                font.family: Theme.fontMono
                font.pixelSize: 14
            }
        }
    }

    // =========================================================================
    // Android 17 / Expressive Wide 2x1 Toggle Tile (vibrant primary squircle when active)
    // =========================================================================
    component WideTile: Rectangle {
        id: wtile
        property string icon: ""
        property string label: ""
        property string sublabel: ""
        property bool active: false
        property bool squishBoost: false
        property real expandAmt: (wm.pressed || squishBoost) ? 1.0 : 0.0
        signal clicked()

        Behavior on expandAmt {
            SpringAnimation { spring: 16.0; damping: 0.52; epsilon: 0.002 }
        }

        Timer {
            id: wtileImpulse
            interval: 45
            onTriggered: wtile.squishBoost = false
        }

        height: 58
        radius: active ? 18 : 29
        color: active
            ? Theme.primary
            : (wm.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh)

        Behavior on radius { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
        Behavior on color { ColorAnimation { duration: Motion.fast } }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 16
            anchors.rightMargin: 14
            spacing: 11

            Text {
                text: wtile.icon
                color: wtile.active ? Theme.fgPrimary : Theme.fgSurface
                font.family: Theme.fontMono
                font.pixelSize: 18
                Behavior on color { ColorAnimation { duration: Motion.fast } }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: wtile.label
                    color: wtile.active ? Theme.fgPrimary : Theme.fgSurface
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                }

                Text {
                    Layout.fillWidth: true
                    visible: wtile.sublabel.length > 0
                    elide: Text.ElideRight
                    text: wtile.sublabel
                    color: wtile.active ? Theme.alpha(Theme.fgPrimary, 0.78) : Theme.fgSurfaceVariant
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                }
            }
        }

        MouseArea {
            id: wm
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                wtile.squishBoost = true;
                wtileImpulse.restart();
                wtile.clicked();
            }
        }
    }

    // =========================================================================
    // Android 17 Compact 1x1 Icon Tile (circle inactive -> glowing squircle active + immediate-neighbor squish)
    // =========================================================================
    component IconTile: Rectangle {
        id: itile
        property string icon: ""
        property string tooltip: ""
        property bool active: false
        property bool squishBoost: false
        property real expandAmt: (im.pressed || squishBoost) ? 1.0 : 0.0
        signal clicked()

        Behavior on expandAmt {
            SpringAnimation { spring: 16.0; damping: 0.52; epsilon: 0.002 }
        }

        Timer {
            id: itileImpulse
            interval: 45
            onTriggered: itile.squishBoost = false
        }

        height: 58
        // Exact Android 17 M3E morph: circle (29) inactive -> rounded squircle (18) active
        radius: active ? 18 : 29
        color: active
            ? Theme.primary
            : (im.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh)

        Behavior on radius { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
        Behavior on color { ColorAnimation { duration: Motion.fast } }

        Text {
            anchors.centerIn: parent
            text: itile.icon
            color: itile.active ? Theme.fgPrimary : Theme.fgSurface
            font.family: Theme.fontMono
            font.pixelSize: 20
            Behavior on color { ColorAnimation { duration: Motion.fast } }
        }

        MouseArea {
            id: im
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                itile.squishBoost = true;
                itileImpulse.restart();
                itile.clicked();
            }
        }
    }

    // =========================================================================
    // Main Pop-in M3E Control Center Card
    // =========================================================================
    Rectangle {
        id: card
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: 6
        anchors.rightMargin: qsWin.morphStart ? ShellState.morphFromRight : 12
        readonly property real targetW: qsWin.activePage === "sysmon" ? 500 : 372
        width: qsWin.morphStart ? ShellState.morphFromW : targetW
        readonly property real maxCardHeight: Math.max(360, qsWin.height - 84)
        readonly property real targetH: Math.min(maxCardHeight, (qsWin.activePage === "" ? mainCol.implicitHeight : subPageCol.implicitHeight) + 32)
        height: qsWin.morphStart ? ShellState.morphFromH : targetH
        radius: Theme.radiusExtraLarge
        color: Theme.glassSurface
        border.width: 1
        border.color: Theme.glassBorder
        clip: true

        onTargetHChanged: if (qsWin.isOpen && !qsWin.morphStart) ShellState.reportOverlayGeometry("quicksettings", targetW, targetH, 12)
        onTargetWChanged: if (qsWin.isOpen && !qsWin.morphStart) ShellState.reportOverlayGeometry("quicksettings", targetW, targetH, 12)

        Behavior on anchors.rightMargin {
            enabled: qsWin.morphBehaviorsEnabled
            SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping; epsilon: 0.4 }
        }
        Behavior on width {
            enabled: qsWin.morphBehaviorsEnabled
            SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping; epsilon: 0.4 }
        }
        Behavior on height {
            enabled: qsWin.morphBehaviorsEnabled
            SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping; epsilon: 0.4 }
        }

        focus: qsWin.isOpen
        Keys.onEscapePressed: {
            if (qsWin.activePage !== "") {
                qsWin.goBackPage();
            } else {
                ShellState.closeOverlay();
            }
        }

        MouseArea { anchors.fill: parent }

        transformOrigin: Item.TopRight
        state: "closed"
        opacity: 0.0
        scale: 0.86
        transform: Translate { id: cardTranslate; y: -12 }

        states: [
            State {
                name: "morph"
                PropertyChanges { target: card; opacity: 1.0; scale: 1.0 }
                PropertyChanges { target: cardTranslate; y: 0 }
            },
            State {
                name: "open"
                PropertyChanges { target: card; opacity: 1.0; scale: 1.0 }
                PropertyChanges { target: cardTranslate; y: 0 }
            },
            State {
                name: "closed"
                PropertyChanges { target: card; opacity: 0.0; scale: 0.86 }
                PropertyChanges { target: cardTranslate; y: -12 }
            }
        ]

        transitions: [
            Transition {
                from: "closed"; to: "open"
                ParallelAnimation {
                    NumberAnimation { target: card; property: "opacity"; from: 0.0; to: 1.0; duration: 45; easing.type: Easing.OutQuad }
                    SpringAnimation { target: card; property: "scale"; spring: 7.5; damping: 0.36; epsilon: 0.004 }
                    SpringAnimation { target: cardTranslate; property: "y"; spring: 7.5; damping: 0.36; epsilon: 0.004 }
                }
            },
            Transition {
                from: "open"; to: "closed"
                SequentialAnimation {
                    ParallelAnimation {
                        NumberAnimation { target: card; property: "opacity"; duration: 120; easing.type: Easing.OutQuad }
                        NumberAnimation { target: card; property: "scale"; duration: 130; easing.type: Easing.InCubic }
                        NumberAnimation { target: cardTranslate; property: "y"; duration: 130; easing.type: Easing.InCubic }
                    }
                    ScriptAction {
                        script: { if (!qsWin.isOpen) qsWin.windowVisible = false; }
                    }
                }
            }
        ]

        ParallelAnimation {
            id: mainPageSlideAnim
            NumberAnimation { target: mainPageSlide; property: "x"; from: qsWin.pageSlideDir * 28; to: 0; duration: 210; easing.type: Easing.OutCubic }
            NumberAnimation { target: mainCol; property: "opacity"; from: 0.0; to: 1.0; duration: 170; easing.type: Easing.OutQuad }
        }

        ParallelAnimation {
            id: subPageSlideAnim
            NumberAnimation { target: subPageSlide; property: "x"; from: qsWin.pageSlideDir * 28; to: 0; duration: 210; easing.type: Easing.OutCubic }
            NumberAnimation { target: subPageCol; property: "opacity"; from: 0.0; to: 1.0; duration: 170; easing.type: Easing.OutQuad }
        }

        // =====================================================================
        // PAGE 1: Main Expressive Shell / Android 17 Quick Settings View
        // =====================================================================
        ColumnLayout {
            id: mainCol
            visible: qsWin.activePage === ""
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 16
            spacing: 11
            transform: Translate { id: mainPageSlide; x: 0 }

            // Top action header (Expressive Shell style: Wallpapers, Settings, Customize, SysMon, Lock left; Power right)
            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                z: 20

                component HeaderIconBtn: Rectangle {
                    id: hBtn
                    property string icon: ""
                    property string tip: ""
                    signal triggered()
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    radius: 16
                    color: hM.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    onVisibleChanged: if (!visible) qsWin.hideTooltip(hBtn)

                    Text { anchors.centerIn: parent; text: hBtn.icon; color: Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 17 }
                    MouseArea {
                        id: hM
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onContainsMouseChanged: {
                            if (containsMouse && hBtn.tip.length > 0) qsWin.showTooltip(hBtn, hBtn.tip);
                            else qsWin.hideTooltip(hBtn);
                        }
                        onClicked: {
                            qsWin.hideTooltip(hBtn, true);
                            hBtn.triggered();
                        }
                    }
                }

                HeaderIconBtn { icon: "󰸉"; tip: "Wallpapers"; onTriggered: ShellState.toggleOverlay("wallpapers") }
                HeaderIconBtn { icon: "󰒓"; tip: "Shell settings"; onTriggered: qsWin.openSubPage("settings") }
                HeaderIconBtn { icon: "󰕮"; tip: "Customize bar & controls"; onTriggered: qsWin.openSubPage("customize") }
                HeaderIconBtn { icon: "󰘚"; tip: "System monitor"; onTriggered: qsWin.openSubPage("sysmon") }
                HeaderIconBtn { icon: "󰌾"; tip: "Lock screen"; onTriggered: { ShellState.closeOverlay(); SystemStatus.lockSession(); } }

                Item { Layout.fillWidth: true }

                Rectangle {
                    Layout.preferredHeight: 32
                    Layout.preferredWidth: pwrHdrRow.implicitWidth + 14
                    radius: 16
                    color: pwrHdrM.containsMouse ? Theme.surfaceContainerHighest : "transparent"

                    RowLayout {
                        id: pwrHdrRow
                        anchors.centerIn: parent
                        spacing: 3
                        Text { text: "󰐥"; color: Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 17 }
                        Text { text: "󰅀"; color: Theme.fgSurfaceVariant; font.family: Theme.fontMono; font.pixelSize: 13 }
                    }

                    MouseArea { id: pwrHdrM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ShellState.toggleOverlay("session") }
                }
            }

            // Shell update banner (only visible when upstream has new commits)
            Rectangle {
                visible: UpdateChecker.updateAvailable
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                radius: 16
                color: Theme.primaryContainer
                border.width: 1
                border.color: Theme.alpha(Theme.primary, 0.3)

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 8
                    spacing: 10

                    Text {
                        text: "󰚰"
                        color: Theme.fgPrimaryContainer
                        font.family: Theme.fontMono
                        font.pixelSize: 18
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        Text {
                            text: "Shell update available"
                            color: Theme.fgPrimaryContainer
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }

                        Text {
                            text: (UpdateChecker.commitsBehind === 1
                                ? "1 new commit"
                                : (UpdateChecker.commitsBehind + " new commits"))
                                + (UpdateChecker.latestSubject ? (" · " + UpdateChecker.latestSubject) : "")
                            color: Theme.alpha(Theme.fgPrimaryContainer, 0.8)
                            font.family: Theme.fontSans
                            font.pixelSize: 10
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                    }

                    Rectangle {
                        Layout.preferredHeight: 28
                        Layout.preferredWidth: updBtnTxt.implicitWidth + 20
                        radius: 14
                        color: updBtnM.containsMouse ? Qt.lighter(Theme.primary, 1.08) : Theme.primary
                        opacity: UpdateChecker.updating ? 0.65 : 1.0

                        Text {
                            id: updBtnTxt
                            anchors.centerIn: parent
                            text: UpdateChecker.updating ? "Updating…" : "Update"
                            color: Theme.fgPrimary
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }

                        MouseArea {
                            id: updBtnM
                            anchors.fill: parent
                            hoverEnabled: true
                            enabled: !UpdateChecker.updating
                            cursorShape: Qt.PointingHandCursor
                            onClicked: UpdateChecker.applyUpdate()
                        }
                    }
                }
            }

            // Brightness slider + circular companion button (Night / Dark toggle, matching Expressive Shell)
            RowLayout {
                visible: SystemStatus.hasBrightness
                Layout.fillWidth: true
                spacing: 8

                A17Slider {
                    icon: "󰃠"
                    value: SystemStatus.brightness
                    onValueEdited: v => SystemStatus.setBrightness(v)
                }

                Rectangle {
                    Layout.preferredWidth: 34
                    Layout.preferredHeight: 34
                    radius: 17
                    color: ShellState.darkMode ? Theme.primaryContainer : Theme.surfaceContainerHigh
                    scale: nightM.pressed ? 0.9 : 1.0
                    Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    Text {
                        anchors.centerIn: parent
                        text: ShellState.darkMode ? "󰖔" : "󰖨"
                        color: ShellState.darkMode ? Theme.fgPrimaryContainer : Theme.fgSurface
                        font.family: Theme.fontMono
                        font.pixelSize: 16
                    }
                    MouseArea { id: nightM; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: ShellState.darkMode = !ShellState.darkMode }
                }
            }

            // Volume slider + built-in Sound & Volume panel button
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                A17Slider {
                    icon: SystemStatus.muted ? "󰖁" : (SystemStatus.volume > 0.5 ? "󰕾" : "󰖀")
                    value: SystemStatus.volume
                    muted: SystemStatus.muted
                    onValueEdited: v => SystemStatus.setVolume(v)
                }

                Rectangle {
                    Layout.preferredWidth: 34
                    Layout.preferredHeight: 34
                    radius: 17
                    color: mixM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                    scale: mixM.pressed ? 0.9 : 1.0
                    Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                    Text { anchors.centerIn: parent; text: "󰒓"; color: Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 16 }
                    MouseArea {
                        id: mixM
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: qsWin.openSubPage("audio")
                    }
                }
            }

            // Configurable 2-column Control Center tile grid (ordered & toggled via ShellState.qsTiles)
            GridLayout {
                id: tilesGrid
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 10
                rowSpacing: 10

                Repeater {
                    model: ShellState.qsTiles

                    delegate: Item {
                        id: tileSlot
                        required property string modelData
                        readonly property string tid: modelData
                        readonly property bool isAvailable: tid !== "ppd" || SystemStatus.hasPowerProfiles

                        visible: isAvailable
                        Layout.fillWidth: true
                        Layout.preferredHeight: (tid === "wifi" || tid === "bluetooth") ? 62 : 58

                        // Wi-Fi / Ethernet SplitTile
                        SplitTile {
                            visible: tileSlot.tid === "wifi"
                            anchors.fill: parent
                            icon: SystemStatus.wifiIconForSignal(SystemStatus.wifiSignal)
                            label: SystemStatus.hasWifi ? "Wi-Fi" : "Ethernet"
                            sublabel: SystemStatus.hasWifi
                                ? (SystemStatus.wifiConnected
                                    ? SystemStatus.wifiSsid
                                    : (SystemStatus.wifiEnabled ? "Networks available" : "Off"))
                                : (SystemStatus.ethernetConnected
                                    ? (SystemStatus.ethernetIp || SystemStatus.ethernetConnection || "Connected")
                                    : "Disconnected")
                            active: SystemStatus.hasWifi ? SystemStatus.wifiEnabled : SystemStatus.ethernetConnected
                            onToggleClicked: SystemStatus.hasWifi ? SystemStatus.toggleWifi() : SystemStatus.toggleEthernet()
                            onMenuClicked: qsWin.openSubPage("wifi")
                        }

                        // Bluetooth SplitTile
                        SplitTile {
                            visible: tileSlot.tid === "bluetooth"
                            anchors.fill: parent
                            icon: SystemStatus.btPowered ? "󰂯" : "󰂲"
                            label: "Bluetooth"
                            sublabel: !SystemStatus.btAvailable
                                ? "Unavailable"
                                : (SystemStatus.btPowered
                                    ? (SystemStatus.btConnectedName || "On")
                                    : "Off")
                            active: SystemStatus.btPowered
                            onToggleClicked: SystemStatus.toggleBluetooth()
                            onMenuClicked: qsWin.openSubPage("bluetooth")
                        }

                        // Microphone WideTile
                        WideTile {
                            visible: tileSlot.tid === "mic"
                            anchors.fill: parent
                            icon: SystemStatus.micMuted ? "󰍭" : "󰍬"
                            label: "Microphone"
                            sublabel: SystemStatus.micMuted ? "Muted" : "Active"
                            active: !SystemStatus.micMuted
                            onClicked: SystemStatus.toggleMicMute()
                        }

                        // Desktop Widgets WideTile
                        WideTile {
                            visible: tileSlot.tid === "widgets"
                            anchors.fill: parent
                            icon: "󰕰"
                            label: "Widgets"
                            sublabel: ShellState.desktopWidgetsVisible ? "Shown" : "Hidden"
                            active: ShellState.desktopWidgetsVisible
                            onClicked: ShellState.desktopWidgetsVisible = !ShellState.desktopWidgetsVisible
                        }

                        // Dark / Light Theme WideTile
                        WideTile {
                            visible: tileSlot.tid === "theme"
                            anchors.fill: parent
                            icon: ShellState.darkMode ? "󰔎" : "󰖨"
                            label: ShellState.darkMode ? "Dark theme" : "Light theme"
                            active: ShellState.darkMode
                            onClicked: ShellState.darkMode = !ShellState.darkMode
                        }

                        // Taskbar Mode WideTile
                        WideTile {
                            visible: tileSlot.tid === "dock"
                            anchors.fill: parent
                            icon: ShellState.dockMode === "always" ? "󰘔" : (ShellState.dockMode === "popup" ? "󰘕" : "󰘖")
                            label: "Taskbar"
                            sublabel: ShellState.dockMode === "always" ? "Fixed" : (ShellState.dockMode === "popup" ? "Pop-up" : "Off")
                            active: ShellState.dockMode !== "off"
                            onClicked: ShellState.cycleDockMode()
                        }

                        // Do Not Disturb WideTile
                        WideTile {
                            visible: tileSlot.tid === "dnd"
                            anchors.fill: parent
                            icon: ShellState.dnd ? "󰂛" : "󰂚"
                            label: "Do Not Disturb"
                            sublabel: ShellState.dnd ? "Notifications muted" : "Notifications on"
                            active: ShellState.dnd
                            onClicked: ShellState.dnd = !ShellState.dnd
                        }

                        // Power Profile (PPD) WideTile
                        WideTile {
                            visible: tileSlot.tid === "ppd"
                            anchors.fill: parent
                            icon: SystemStatus.powerProfile === "performance"
                                ? "󰓅"
                                : (SystemStatus.powerProfile === "power-saver" ? "󰌪" : "󰾅")
                            label: "Power"
                            sublabel: SystemStatus.powerProfileLabel
                            active: SystemStatus.powerProfile !== "balanced"
                            onClicked: SystemStatus.cyclePowerProfile()
                        }

                        // Screen Capture SplitTile (icon takes screenshot, body opens settings)
                        SplitTile {
                            visible: tileSlot.tid === "screenshot"
                            anchors.fill: parent
                            opacity: ShellState.hasGrim ? 1.0 : 0.45
                            icon: "󰹑"
                            label: "Screen capture"
                            sublabel: ShellState.hasGrim
                                ? (ShellState.instantScreenshot ? ("Instant · " + ShellState.instantScreenshotAction) : "Region & full")
                                : "Install grim"
                            active: ShellState.instantScreenshot
                            onToggleClicked: if (ShellState.hasGrim) ShellState.toggleOverlay("screenshot")
                            onMenuClicked: qsWin.openSubPage("screenshot")
                        }

                        // Caffeine WideTile (keeps screen/system awake)
                        WideTile {
                            visible: tileSlot.tid === "caffeine"
                            anchors.fill: parent
                            icon: ShellState.idleEnabled ? "󰾪" : "󰅶"
                            label: "Caffeine"
                            sublabel: ShellState.idleEnabled ? "Auto-lock on" : "Awake"
                            active: !ShellState.idleEnabled
                            onClicked: ShellState.idleEnabled = !ShellState.idleEnabled
                        }

                        SplitTile {
                            visible: tileSlot.tid === "nightlight"
                            anchors.fill: parent
                            icon: "󰖔"
                            label: "Night Light"
                            sublabel: !ShellState.nightLightEnabled
                                ? "Off"
                                : (ShellState.nightLightBackend ? (ShellState.nightLightCurrentKelvin + "K") : "Install gammastep")
                            active: ShellState.nightLightEnabled
                            onToggleClicked: ShellState.nightLightEnabled = !ShellState.nightLightEnabled
                            onMenuClicked: qsWin.openSubPage("nightlight")
                        }
                    }
                }
            }

            // Subtle Expressive Shell footer readout
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 2

                Text {
                    text: "Umbriel · " + (SystemStatus.hasBattery
                        ? ((SystemStatus.batteryCharging ? "Charging " : "Battery ") + SystemStatus.batteryPercent + "%")
                        : "Desktop")
                    color: Theme.fgSurfaceVariant
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                    font.weight: Font.Medium
                }

                Item { Layout.fillWidth: true }

                Text {
                    text: Wallpaper.useAwww ? "awww" : "Static BG"
                    color: Theme.fgSurfaceVariant
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                }
            }
        }

        // =====================================================================
        // PAGE 2: Inline Wi-Fi / Bluetooth Sub-Menu
        // =====================================================================
        ColumnLayout {
            id: subPageCol
            visible: qsWin.activePage !== ""
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 16
            spacing: 12
            transform: Translate { id: subPageSlide; x: 0 }

            // Sub-page header: Back + Title + Scan + Power Switch
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    radius: 16
                    color: backM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                    Text { anchors.centerIn: parent; text: "󰁍"; color: Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 16 }
                    MouseArea {
                        id: backM
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: qsWin.goBackPage()
                    }
                }

                Text {
                    text: qsWin.activePage === "wifi"
                        ? (SystemStatus.hasWifi ? "Internet & Wi-Fi" : "Ethernet")
                        : (qsWin.activePage === "bluetooth"
                            ? "Bluetooth"
                            : (qsWin.activePage === "audio"
                                ? "Sound & volume"
                                : (qsWin.activePage === "templates"
                                    ? "App templates"
                                    : (qsWin.activePage === "wallpaper_settings"
                                        ? "Wallpaper"
                                        : (qsWin.activePage === "customize"
                                            ? "Customize bar & controls"
                                            : (qsWin.activePage === "nightlight"
                                                ? "Night Light"
                                                : (qsWin.activePage === "screenshot"
                                                    ? "Screenshots"
                                                    : (qsWin.activePage === "sysmon" ? "System" : "Shell settings"))))))))
                    color: qsWin.activePage === "sysmon" ? Theme.primary : Theme.fgSurface
                    font.family: Theme.fontSans
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                }

                Item { Layout.fillWidth: true }

                // Restart shell pill (Shell settings header)
                Rectangle {
                    visible: qsWin.activePage === "settings"
                    Layout.preferredWidth: restartShellRow.implicitWidth + 22
                    Layout.preferredHeight: 32
                    radius: 16
                    color: restartShellM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                    Row {
                        id: restartShellRow
                        anchors.centerIn: parent
                        spacing: 5
                        Text { text: "󰑐"; color: Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 13 }
                        Text { text: "Restart"; color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.Medium }
                    }

                    MouseArea {
                        id: restartShellM
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: ShellState.requestRestart()
                    }
                }

                // Refresh / Scan button
                Rectangle {
                    visible: qsWin.activePage !== "settings" && qsWin.activePage !== "wallpaper_settings" && qsWin.activePage !== "customize" && qsWin.activePage !== "sysmon"
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    radius: 16
                    color: scanM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                    readonly property bool isScanning: (qsWin.activePage === "wifi" && SystemStatus.wifiScanning)
                        || (qsWin.activePage === "bluetooth" && SystemStatus.btScanning)
                        || (qsWin.activePage === "templates" && ShellState.syncingTemplates)

                    Text {
                        anchors.centerIn: parent
                        visible: !parent.isScanning
                        text: "󰑐"
                        color: Theme.fgSurface
                        font.family: Theme.fontMono
                        font.pixelSize: 15
                    }

                    // Pixel-centered Canvas M3 arc spinner (same as LockScreen, zero font-glyph wobble)
                    Canvas {
                        id: scanSpinner
                        anchors.centerIn: parent
                        width: 18
                        height: 18
                        visible: parent.isScanning
                        property color col: Theme.primary
                        onColChanged: requestPaint()
                        onVisibleChanged: if (visible) requestPaint()
                        Component.onCompleted: requestPaint()
                        onPaint: {
                            const ctx = getContext("2d");
                            ctx.clearRect(0, 0, width, height);
                            ctx.strokeStyle = col;
                            ctx.lineWidth = 2.0;
                            ctx.lineCap = "round";
                            ctx.beginPath();
                            ctx.arc(width / 2, height / 2, 6.5, 0, Math.PI * 1.45, false);
                            ctx.stroke();
                        }
                        RotationAnimation on rotation {
                            from: 0
                            to: 360
                            duration: 850
                            loops: Animation.Infinite
                            running: scanSpinner.visible
                        }
                    }
                    MouseArea {
                        id: scanM
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (qsWin.activePage === "wifi") SystemStatus.refreshWifiNetworks(true);
                            else if (qsWin.activePage === "bluetooth") SystemStatus.scanBluetooth();
                            else if (qsWin.activePage === "audio") SystemStatus.refreshAudioDetails();
                            else if (qsWin.activePage === "templates") ShellState.syncTemplates();
                        }
                    }
                }

                // Power toggle pill (Wi-Fi / Bluetooth only)
                Rectangle {
                    visible: qsWin.activePage === "wifi" || qsWin.activePage === "bluetooth"
                    readonly property bool isOn: qsWin.activePage === "wifi"
                        ? (SystemStatus.hasWifi ? SystemStatus.wifiEnabled : SystemStatus.ethernetConnected)
                        : SystemStatus.btPowered
                    Layout.preferredHeight: 30
                    Layout.preferredWidth: 52
                    radius: 15
                    opacity: (qsWin.activePage === "bluetooth" && !SystemStatus.btAvailable) ? 0.45 : 1.0
                    color: isOn ? Theme.primary : Theme.surfaceContainerHighest
                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        x: parent.isOn ? (parent.width - width - 3) : 3
                        width: 24
                        height: 24
                        radius: 12
                        color: parent.isOn ? Theme.fgPrimary : Theme.fgSurfaceVariant
                        Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (qsWin.activePage === "wifi") {
                                if (SystemStatus.hasWifi) SystemStatus.toggleWifi();
                                else SystemStatus.toggleEthernet();
                            } else {
                                SystemStatus.toggleBluetooth();
                            }
                        }
                    }
                }
            }

            // --- ETHERNET DETAILS (when no Wi-Fi adapter is present) ---
            ColumnLayout {
                visible: qsWin.activePage === "wifi" && !SystemStatus.hasWifi
                Layout.fillWidth: true
                spacing: 8

                // Connection header card
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 62
                    radius: 18
                    color: Theme.surfaceContainerHigh

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 14
                        spacing: 12

                        Rectangle {
                            Layout.preferredWidth: 38
                            Layout.preferredHeight: 38
                            radius: 19
                            color: SystemStatus.ethernetConnected ? Theme.primaryContainer : Theme.surfaceContainerHighest

                            Text {
                                anchors.centerIn: parent
                                text: SystemStatus.ethernetConnected ? "󰈀" : "󰌙"
                                color: SystemStatus.ethernetConnected ? Theme.fgPrimaryContainer : Theme.fgSurfaceVariant
                                font.family: Theme.fontMono
                                font.pixelSize: 18
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                text: SystemStatus.ethernetConnection || (SystemStatus.ethernetConnected ? "Wired connection" : "Ethernet")
                                color: Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: SystemStatus.ethernetDevice ? (SystemStatus.ethernetDevice + " · Wired") : "No interface detected"
                                color: Theme.fgSurfaceVariant
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                            }
                        }

                        Rectangle {
                            height: 22
                            width: ethStatusTxt.implicitWidth + 14
                            radius: 11
                            color: SystemStatus.ethernetConnected ? Theme.alpha(Theme.primary, 0.2) : Theme.surfaceContainerHighest
                            Text {
                                id: ethStatusTxt
                                anchors.centerIn: parent
                                text: SystemStatus.ethernetConnected ? "Online" : "Offline"
                                color: SystemStatus.ethernetConnected ? Theme.primary : Theme.fgSurfaceVariant
                                font.family: Theme.fontSans
                                font.pixelSize: 10
                                font.weight: Font.DemiBold
                            }
                        }
                    }
                }

                // 2-column M3 metric tiles
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    rowSpacing: 8
                    columnSpacing: 8

                    // IPv4 tile
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 58
                        radius: 16
                        color: Theme.surfaceContainerHigh

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 11
                            spacing: 2
                            Text {
                                text: "IPv4 Address"
                                color: Theme.fgSurfaceVariant
                                font.family: Theme.fontSans
                                font.pixelSize: 10
                                font.weight: Font.Medium
                            }
                            Text {
                                text: SystemStatus.ethernetIp || "—"
                                color: Theme.fgSurface
                                font.family: Theme.fontMono
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }

                    // Link speed tile
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 58
                        radius: 16
                        color: Theme.surfaceContainerHigh

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 11
                            spacing: 2
                            Text {
                                text: "Link Speed"
                                color: Theme.fgSurfaceVariant
                                font.family: Theme.fontSans
                                font.pixelSize: 10
                                font.weight: Font.Medium
                            }
                            Text {
                                text: SystemStatus.ethernetSpeed || "—"
                                color: Theme.fgSurface
                                font.family: Theme.fontMono
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }
                    }
                }
            }

            // --- WI-FI NETWORK LIST ---
            ColumnLayout {
                id: wifiSection
                visible: qsWin.activePage === "wifi" && SystemStatus.hasWifi
                Layout.fillWidth: true
                spacing: 6

                ListModel { id: wifiModel }

                function syncWifiModel() {
                    const list = SystemStatus.wifiEnabled ? SystemStatus.wifiNetworks.slice(0, 7) : [];
                    const nextKeys = new Set(list.map(n => n.ssid));
                    for (let i = wifiModel.count - 1; i >= 0; i--) {
                        if (!nextKeys.has(wifiModel.get(i).ssid)) {
                            wifiModel.remove(i);
                        }
                    }
                    for (let target = 0; target < list.length; target++) {
                        const net = list[target];
                        let cur = -1;
                        for (let j = 0; j < wifiModel.count; j++) {
                            if (wifiModel.get(j).ssid === net.ssid) { cur = j; break; }
                        }
                        if (cur === -1) {
                            wifiModel.insert(target, {
                                ssid: net.ssid,
                                inUse: Boolean(net.inUse),
                                signal: Math.round(net.signal || 0),
                                secured: Boolean(net.secured)
                            });
                        } else {
                            if (cur !== target) wifiModel.move(cur, target, 1);
                            wifiModel.setProperty(target, "inUse", Boolean(net.inUse));
                            wifiModel.setProperty(target, "signal", Math.round(net.signal || 0));
                            wifiModel.setProperty(target, "secured", Boolean(net.secured));
                        }
                    }
                }

                Component.onCompleted: syncWifiModel()
                Connections {
                    target: SystemStatus
                    function onWifiNetworksChanged() { wifiSection.syncWifiModel(); }
                    function onWifiEnabledChanged() { wifiSection.syncWifiModel(); }
                    function onWifiPasswordRequired(ssid) {
                        qsWin.passwordTargetSsid = ssid;
                        wifiPwInput.text = "";
                        wifiPwInput.forceActiveFocus();
                    }
                }

                // Inline Wi-Fi password bar when connecting to a secured network
                Rectangle {
                    id: wifiPwBar
                    readonly property bool shown: qsWin.passwordTargetSsid.length > 0
                    visible: opacity > 0.01
                    opacity: shown ? 1.0 : 0.0
                    Layout.fillWidth: true
                    Layout.preferredHeight: shown ? 42 : 0
                    clip: true
                    radius: 21
                    color: Theme.surfaceContainerHigh
                    border.width: 1.5
                    border.color: Theme.primary

                    Behavior on Layout.preferredHeight { SpringAnimation { spring: Motion.morphSpring; damping: 0.78; epsilon: 0.5 } }
                    Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 6
                        spacing: 8

                        TextInput {
                            id: wifiPwInput
                            Layout.fillWidth: true
                            echoMode: TextInput.Password
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            clip: true
                            Keys.onReturnPressed: {
                                SystemStatus.connectWifi(qsWin.passwordTargetSsid, text);
                                text = "";
                                qsWin.passwordTargetSsid = "";
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: wifiPwInput.text.length === 0
                                text: "Password for " + qsWin.passwordTargetSsid
                                color: Theme.fgSurfaceVariant
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: 30
                            Layout.preferredHeight: 30
                            radius: 15
                            color: Theme.primary
                            scale: pwSubmitM.pressed ? 0.9 : 1.0
                            Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                            Text { anchors.centerIn: parent; text: "󰁔"; color: Theme.fgPrimary; font.family: Theme.fontMono; font.pixelSize: 14 }
                            MouseArea {
                                id: pwSubmitM
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    SystemStatus.connectWifi(qsWin.passwordTargetSsid, wifiPwInput.text);
                                    wifiPwInput.text = "";
                                    qsWin.passwordTargetSsid = "";
                                }
                            }
                        }
                    }
                }

                // Status banner (errors only; connecting state is shown directly on the tile with a pulsing border glow)
                Rectangle {
                    id: wifiStatusBanner
                    readonly property bool shown: SystemStatus.wifiStatusMsg.length > 0 && SystemStatus.wifiConnectingSsid.length === 0
                    visible: opacity > 0.01
                    opacity: shown ? 1.0 : 0.0
                    Layout.fillWidth: true
                    Layout.preferredHeight: shown ? 30 : 0
                    clip: true
                    radius: 15
                    color: Theme.alpha(Theme.error, 0.22)
                    border.width: 1
                    border.color: Theme.alpha(Theme.error, 0.5)

                    Behavior on Layout.preferredHeight { SpringAnimation { spring: Motion.morphSpring; damping: 0.78; epsilon: 0.5 } }
                    Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8

                        Text {
                            text: "󰀪"
                            color: Theme.error
                            font.family: Theme.fontMono
                            font.pixelSize: 12
                        }

                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: SystemStatus.wifiStatusMsg
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }
                    }
                }

                Rectangle {
                    id: wifiEmptyCard
                    readonly property bool shown: !SystemStatus.wifiEnabled || wifiModel.count === 0
                    visible: opacity > 0.01
                    opacity: shown ? 1.0 : 0.0
                    Layout.fillWidth: true
                    Layout.preferredHeight: shown ? 68 : 0
                    clip: true
                    radius: Theme.radiusLarge
                    color: Theme.surfaceContainerHigh

                    Behavior on Layout.preferredHeight { SpringAnimation { spring: Motion.morphSpring; damping: 0.78; epsilon: 0.5 } }
                    Behavior on opacity { NumberAnimation { duration: Motion.medium; easing.type: Easing.OutCubic } }

                    Text {
                        anchors.centerIn: parent
                        text: !SystemStatus.wifiEnabled
                            ? "Wi-Fi is turned off"
                            : (SystemStatus.wifiScanning ? "Scanning networks..." : "No networks found")
                        color: Theme.fgSurfaceVariant
                        font.family: Theme.fontSans
                        font.pixelSize: 12
                    }
                }

                ListView {
                    id: wifiListView
                    Layout.fillWidth: true
                    Layout.preferredHeight: contentHeight
                    visible: Layout.preferredHeight > 0.5
                    interactive: false
                    clip: true
                    spacing: 6
                    model: wifiModel

                    Behavior on Layout.preferredHeight { SpringAnimation { spring: Motion.morphSpring; damping: 0.78; epsilon: 0.5 } }

                    add: Transition {
                        ParallelAnimation {
                            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Motion.medium; easing.type: Easing.OutCubic }
                            NumberAnimation { property: "scale"; from: 0.90; to: 1.0; duration: Motion.medium; easing.type: Easing.OutBack }
                        }
                    }
                    remove: Transition {
                        ParallelAnimation {
                            NumberAnimation { property: "opacity"; to: 0.0; duration: Motion.fast; easing.type: Easing.InCubic }
                            NumberAnimation { property: "scale"; to: 0.90; duration: Motion.fast; easing.type: Easing.InCubic }
                        }
                    }
                    displaced: Transition {
                        SpringAnimation { properties: "x,y"; spring: 10.0; damping: 0.72; epsilon: 0.4 }
                    }
                    move: Transition {
                        SpringAnimation { properties: "x,y"; spring: 9.0; damping: 0.70; epsilon: 0.4 }
                    }
                    moveDisplaced: Transition {
                        SpringAnimation { properties: "x,y"; spring: 10.0; damping: 0.72; epsilon: 0.4 }
                    }

                    delegate: Rectangle {
                        id: wifiTile
                        required property string ssid
                        required property bool inUse
                        required property int signal
                        required property bool secured
                        readonly property bool isConnecting: SystemStatus.wifiConnectingSsid === ssid && !inUse

                        width: wifiListView.width
                        height: 46
                        radius: inUse ? 18 : 14
                        border.width: 0
                        color: inUse
                            ? Theme.primaryContainer
                            : (isConnecting
                                ? Theme.alpha(Theme.primaryContainer, 0.32)
                                : (wm.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh))
                        scale: wm.pressed ? 0.97 : 1.0

                        Behavior on color { ColorAnimation { duration: Motion.medium; easing.type: Easing.OutCubic } }
                        Behavior on radius { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                        Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }

                        // Shader-free orbiting border pulse glow (inspired by Umbriel's border/pulse effect)
                        Canvas {
                            id: wifiPulseGlow
                            anchors.fill: parent
                            opacity: wifiTile.isConnecting ? 1.0 : 0.0
                            visible: opacity > 0.01
                            property real phase: 0
                            property color glowColor: Theme.primary
                            onPhaseChanged: requestPaint()
                            onGlowColorChanged: requestPaint()
                            onVisibleChanged: if (visible) requestPaint()

                            Behavior on opacity { NumberAnimation { duration: Motion.medium; easing.type: Easing.OutCubic } }
                            NumberAnimation on phase {
                                from: 0
                                to: Math.PI * 2
                                duration: 2400
                                loops: Animation.Infinite
                                running: wifiPulseGlow.visible
                            }

                            onPaint: {
                                const ctx = getContext("2d");
                                ctx.clearRect(0, 0, width, height);
                                if (width <= 4 || height <= 4) return;
                                const r = wifiTile.radius;
                                const cx = width / 2;
                                const cy = height / 2;
                                const rx = width * 0.55;
                                const ry = height * 0.75;
                                const gx1 = cx + Math.cos(phase) * rx;
                                const gy1 = cy + Math.sin(phase) * ry;
                                const gx2 = cx - Math.cos(phase) * rx;
                                const gy2 = cy - Math.sin(phase) * ry;

                                const c = glowColor;
                                const cr = Math.round(c.r * 255);
                                const cg = Math.round(c.g * 255);
                                const cb = Math.round(c.b * 255);
                                const rgba = a => "rgba(" + cr + "," + cg + "," + cb + "," + a + ")";

                                function roundRectPath(pad) {
                                    const x = pad, y = pad, w = width - pad * 2, h = height - pad * 2;
                                    const rad = Math.max(0, r - pad);
                                    ctx.beginPath();
                                    ctx.moveTo(x + rad, y);
                                    ctx.lineTo(x + w - rad, y);
                                    ctx.quadraticCurveTo(x + w, y, x + w, y + rad);
                                    ctx.lineTo(x + w, y + h - rad);
                                    ctx.quadraticCurveTo(x + w, y + h, x + w - rad, y + h);
                                    ctx.lineTo(x + rad, y + h);
                                    ctx.quadraticCurveTo(x, y + h, x, y + h - rad);
                                    ctx.lineTo(x, y + rad);
                                    ctx.quadraticCurveTo(x, y, x + rad, y);
                                    ctx.closePath();
                                }

                                // Subtle minimalist rotating border ring (single crisp 1.5px stroke)
                                const ringGrad = ctx.createLinearGradient(gx1, gy1, gx2, gy2);
                                ringGrad.addColorStop(0.0, rgba(0.88));
                                ringGrad.addColorStop(0.4, rgba(0.28));
                                ringGrad.addColorStop(0.7, rgba(0.18));
                                ringGrad.addColorStop(1.0, rgba(0.50));
                                roundRectPath(0.85);
                                ctx.strokeStyle = ringGrad;
                                ctx.lineWidth = 1.5;
                                ctx.stroke();
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            spacing: 10

                            Text {
                                text: wifiTile.signal >= 85 ? "󰤨" : (wifiTile.signal >= 65 ? "󰤥" : (wifiTile.signal >= 40 ? "󰤢" : "󰤟"))
                                color: wifiTile.inUse ? Theme.fgPrimaryContainer : (wifiTile.isConnecting ? Theme.primary : Theme.fgSurface)
                                Behavior on color { ColorAnimation { duration: Motion.medium } }
                                font.family: Theme.fontMono
                                font.pixelSize: 16
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: wifiTile.ssid
                                    color: wifiTile.inUse ? Theme.fgPrimaryContainer : Theme.fgSurface
                                    Behavior on color { ColorAnimation { duration: Motion.medium } }
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    font.weight: (wifiTile.inUse || wifiTile.isConnecting) ? Font.DemiBold : Font.Normal
                                }
                                Text {
                                    readonly property bool showSub: wifiTile.inUse || wifiTile.isConnecting
                                    Layout.preferredHeight: showSub ? implicitHeight : 0
                                    opacity: showSub ? 1.0 : 0.0
                                    clip: true
                                    text: wifiTile.isConnecting ? "Connecting..." : "Connected · click to disconnect"
                                    color: wifiTile.inUse
                                        ? Theme.alpha(Theme.fgPrimaryContainer, 0.8)
                                        : Theme.primary
                                    font.family: Theme.fontSans
                                    font.pixelSize: 10

                                    Behavior on Layout.preferredHeight { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
                                    Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
                                    SequentialAnimation on opacity {
                                        running: wifiTile.isConnecting
                                        loops: Animation.Infinite
                                        NumberAnimation { from: 1.0; to: 0.45; duration: 600; easing.type: Easing.InOutSine }
                                        NumberAnimation { from: 0.45; to: 1.0; duration: 600; easing.type: Easing.InOutSine }
                                    }
                                }
                            }

                            Text {
                                opacity: (wifiTile.secured && !wifiTile.inUse) ? 1.0 : 0.0
                                visible: opacity > 0.01
                                Behavior on opacity { NumberAnimation { duration: Motion.fast } }
                                text: "󰌾"
                                color: Theme.fgSurfaceVariant
                                font.family: Theme.fontMono
                                font.pixelSize: 12
                            }

                            Text {
                                text: wifiTile.signal + "%"
                                color: wifiTile.inUse ? Theme.fgPrimaryContainer : Theme.fgSurfaceVariant
                                Behavior on color { ColorAnimation { duration: Motion.medium } }
                                font.family: Theme.fontSans
                                font.pixelSize: 10
                            }
                        }

                        MouseArea {
                            id: wm
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: mouse => {
                                if (wifiTile.inUse) {
                                    SystemStatus.disconnectWifi(wifiTile.ssid);
                                } else if (mouse.button === Qt.RightButton && wifiTile.secured) {
                                    qsWin.passwordTargetSsid = wifiTile.ssid;
                                    wifiPwInput.forceActiveFocus();
                                } else {
                                    SystemStatus.connectWifi(wifiTile.ssid, "");
                                }
                            }
                        }
                    }
                }
            }

            // --- BLUETOOTH DEVICE LIST ---
            ColumnLayout {
                id: btSection
                visible: qsWin.activePage === "bluetooth"
                Layout.fillWidth: true
                spacing: 6

                ListModel { id: btModel }

                function syncBtModel() {
                    const list = (SystemStatus.btAvailable && SystemStatus.btPowered)
                        ? SystemStatus.btDevices.slice(0, 7)
                        : [];
                    const nextKeys = new Set(list.map(d => d.mac));
                    for (let i = btModel.count - 1; i >= 0; i--) {
                        if (!nextKeys.has(btModel.get(i).mac)) {
                            btModel.remove(i);
                        }
                    }
                    for (let target = 0; target < list.length; target++) {
                        const dev = list[target];
                        let cur = -1;
                        for (let j = 0; j < btModel.count; j++) {
                            if (btModel.get(j).mac === dev.mac) { cur = j; break; }
                        }
                        if (cur === -1) {
                            btModel.insert(target, {
                                mac: dev.mac,
                                name: dev.name,
                                connected: Boolean(dev.connected)
                            });
                        } else {
                            if (cur !== target) btModel.move(cur, target, 1);
                            btModel.setProperty(target, "name", dev.name);
                            btModel.setProperty(target, "connected", Boolean(dev.connected));
                        }
                    }
                }

                Component.onCompleted: syncBtModel()
                Connections {
                    target: SystemStatus
                    function onBtDevicesChanged() { btSection.syncBtModel(); }
                    function onBtPoweredChanged() { btSection.syncBtModel(); }
                    function onBtAvailableChanged() { btSection.syncBtModel(); }
                }

                // Status banner (errors only; connecting state is shown directly on the tile with a pulsing border glow)
                Rectangle {
                    id: btStatusBanner
                    readonly property bool shown: SystemStatus.btStatusMsg.length > 0 && SystemStatus.btConnectingMac.length === 0
                    visible: opacity > 0.01
                    opacity: shown ? 1.0 : 0.0
                    Layout.fillWidth: true
                    Layout.preferredHeight: shown ? 30 : 0
                    clip: true
                    radius: 15
                    color: Theme.alpha(Theme.error, 0.22)
                    border.width: 1
                    border.color: Theme.alpha(Theme.error, 0.5)

                    Behavior on Layout.preferredHeight { SpringAnimation { spring: Motion.morphSpring; damping: 0.78; epsilon: 0.5 } }
                    Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8

                        Text {
                            text: "󰀪"
                            color: Theme.error
                            font.family: Theme.fontMono
                            font.pixelSize: 12
                        }

                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: SystemStatus.btStatusMsg
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }
                    }
                }

                Rectangle {
                    id: btEmptyCard
                    readonly property bool shown: !SystemStatus.btAvailable || !SystemStatus.btPowered || btModel.count === 0
                    visible: opacity > 0.01
                    opacity: shown ? 1.0 : 0.0
                    Layout.fillWidth: true
                    Layout.preferredHeight: shown ? 68 : 0
                    clip: true
                    radius: Theme.radiusLarge
                    color: Theme.surfaceContainerHigh

                    Behavior on Layout.preferredHeight { SpringAnimation { spring: Motion.morphSpring; damping: 0.78; epsilon: 0.5 } }
                    Behavior on opacity { NumberAnimation { duration: Motion.medium; easing.type: Easing.OutCubic } }

                    Text {
                        anchors.centerIn: parent
                        text: !SystemStatus.btAvailable
                            ? "No Bluetooth adapter detected"
                            : (!SystemStatus.btPowered
                                ? "Bluetooth is turned off"
                                : (SystemStatus.btScanning ? "Scanning for devices..." : "No paired devices — press 󰑐 to scan"))
                        color: Theme.fgSurfaceVariant
                        font.family: Theme.fontSans
                        font.pixelSize: 12
                    }
                }

                ListView {
                    id: btListView
                    Layout.fillWidth: true
                    Layout.preferredHeight: contentHeight
                    visible: Layout.preferredHeight > 0.5
                    interactive: false
                    clip: true
                    spacing: 6
                    model: btModel

                    Behavior on Layout.preferredHeight { SpringAnimation { spring: Motion.morphSpring; damping: 0.78; epsilon: 0.5 } }

                    add: Transition {
                        ParallelAnimation {
                            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: Motion.medium; easing.type: Easing.OutCubic }
                            NumberAnimation { property: "scale"; from: 0.90; to: 1.0; duration: Motion.medium; easing.type: Easing.OutBack }
                        }
                    }
                    remove: Transition {
                        ParallelAnimation {
                            NumberAnimation { property: "opacity"; to: 0.0; duration: Motion.fast; easing.type: Easing.InCubic }
                            NumberAnimation { property: "scale"; to: 0.90; duration: Motion.fast; easing.type: Easing.InCubic }
                        }
                    }
                    displaced: Transition {
                        SpringAnimation { properties: "x,y"; spring: 10.0; damping: 0.72; epsilon: 0.4 }
                    }
                    move: Transition {
                        SpringAnimation { properties: "x,y"; spring: 9.0; damping: 0.70; epsilon: 0.4 }
                    }
                    moveDisplaced: Transition {
                        SpringAnimation { properties: "x,y"; spring: 10.0; damping: 0.72; epsilon: 0.4 }
                    }

                    delegate: Rectangle {
                        id: btTile
                        required property string mac
                        required property string name
                        required property bool connected
                        readonly property bool isConnecting: SystemStatus.btConnectingMac === mac && !connected

                        width: btListView.width
                        height: 46
                        radius: connected ? 18 : 14
                        border.width: 0
                        color: connected
                            ? Theme.primaryContainer
                            : (isConnecting
                                ? Theme.alpha(Theme.primaryContainer, 0.32)
                                : (bm.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh))
                        scale: bm.pressed ? 0.97 : 1.0

                        Behavior on color { ColorAnimation { duration: Motion.medium; easing.type: Easing.OutCubic } }
                        Behavior on radius { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                        Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }

                        // Shader-free orbiting border pulse glow (inspired by Umbriel's border/pulse effect)
                        Canvas {
                            id: btPulseGlow
                            anchors.fill: parent
                            opacity: btTile.isConnecting ? 1.0 : 0.0
                            visible: opacity > 0.01
                            property real phase: 0
                            property color glowColor: Theme.primary
                            onPhaseChanged: requestPaint()
                            onGlowColorChanged: requestPaint()
                            onVisibleChanged: if (visible) requestPaint()

                            Behavior on opacity { NumberAnimation { duration: Motion.medium; easing.type: Easing.OutCubic } }
                            NumberAnimation on phase {
                                from: 0
                                to: Math.PI * 2
                                duration: 2400
                                loops: Animation.Infinite
                                running: btPulseGlow.visible
                            }

                            onPaint: {
                                const ctx = getContext("2d");
                                ctx.clearRect(0, 0, width, height);
                                if (width <= 4 || height <= 4) return;
                                const r = btTile.radius;
                                const cx = width / 2;
                                const cy = height / 2;
                                const rx = width * 0.55;
                                const ry = height * 0.75;
                                const gx1 = cx + Math.cos(phase) * rx;
                                const gy1 = cy + Math.sin(phase) * ry;
                                const gx2 = cx - Math.cos(phase) * rx;
                                const gy2 = cy - Math.sin(phase) * ry;

                                const c = glowColor;
                                const cr = Math.round(c.r * 255);
                                const cg = Math.round(c.g * 255);
                                const cb = Math.round(c.b * 255);
                                const rgba = a => "rgba(" + cr + "," + cg + "," + cb + "," + a + ")";

                                function roundRectPath(pad) {
                                    const x = pad, y = pad, w = width - pad * 2, h = height - pad * 2;
                                    const rad = Math.max(0, r - pad);
                                    ctx.beginPath();
                                    ctx.moveTo(x + rad, y);
                                    ctx.lineTo(x + w - rad, y);
                                    ctx.quadraticCurveTo(x + w, y, x + w, y + rad);
                                    ctx.lineTo(x + w, y + h - rad);
                                    ctx.quadraticCurveTo(x + w, y + h, x + w - rad, y + h);
                                    ctx.lineTo(x + rad, y + h);
                                    ctx.quadraticCurveTo(x, y + h, x, y + h - rad);
                                    ctx.lineTo(x, y + rad);
                                    ctx.quadraticCurveTo(x, y, x + rad, y);
                                    ctx.closePath();
                                }

                                const ringGrad = ctx.createLinearGradient(gx1, gy1, gx2, gy2);
                                ringGrad.addColorStop(0.0, rgba(0.88));
                                ringGrad.addColorStop(0.4, rgba(0.28));
                                ringGrad.addColorStop(0.7, rgba(0.18));
                                ringGrad.addColorStop(1.0, rgba(0.50));
                                roundRectPath(0.85);
                                ctx.strokeStyle = ringGrad;
                                ctx.lineWidth = 1.5;
                                ctx.stroke();
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            spacing: 10

                            Text {
                                text: btTile.connected ? "󰂱" : "󰂯"
                                color: btTile.connected ? Theme.fgPrimaryContainer : (btTile.isConnecting ? Theme.primary : Theme.fgSurface)
                                Behavior on color { ColorAnimation { duration: Motion.medium } }
                                font.family: Theme.fontMono
                                font.pixelSize: 16
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: btTile.name
                                    color: btTile.connected ? Theme.fgPrimaryContainer : Theme.fgSurface
                                    Behavior on color { ColorAnimation { duration: Motion.medium } }
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    font.weight: (btTile.connected || btTile.isConnecting) ? Font.DemiBold : Font.Normal
                                }
                                Text {
                                    text: btTile.isConnecting
                                        ? "Connecting..."
                                        : (btTile.connected ? "Connected · click to disconnect" : "Click to connect")
                                    color: btTile.connected
                                        ? Theme.alpha(Theme.fgPrimaryContainer, 0.8)
                                        : (btTile.isConnecting ? Theme.primary : Theme.fgSurfaceVariant)
                                    Behavior on color { ColorAnimation { duration: Motion.medium } }
                                    font.family: Theme.fontSans
                                    font.pixelSize: 10

                                    SequentialAnimation on opacity {
                                        running: btTile.isConnecting
                                        loops: Animation.Infinite
                                        NumberAnimation { from: 1.0; to: 0.45; duration: 600; easing.type: Easing.InOutSine }
                                        NumberAnimation { from: 0.45; to: 1.0; duration: 600; easing.type: Easing.InOutSine }
                                    }
                                }
                            }
                        }

                        MouseArea {
                            id: bm
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: SystemStatus.toggleBtDevice(btTile.mac, btTile.connected)
                        }
                    }
                }
            }

            // --- BUILT-IN SOUND & VOLUME CONTROL PANEL ---
            ColumnLayout {
                visible: qsWin.activePage === "audio"
                Layout.fillWidth: true
                spacing: 12

                // Master Output Volume + side mute button
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: "Output volume"
                            color: Theme.fgSurfaceVariant
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: SystemStatus.muted ? "Muted" : (Math.round(SystemStatus.volume * 100) + "%")
                            color: SystemStatus.muted ? Theme.error : Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        A17Slider {
                            icon: SystemStatus.muted ? "󰖁" : (SystemStatus.volume > 0.5 ? "󰕾" : "󰖀")
                            value: SystemStatus.volume
                            muted: SystemStatus.muted
                            onValueEdited: v => SystemStatus.setVolume(v)
                        }

                        Rectangle {
                            Layout.preferredWidth: 34
                            Layout.preferredHeight: 34
                            radius: 17
                            color: SystemStatus.muted
                                ? Theme.error
                                : (outMuteM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh)
                            scale: outMuteM.pressed ? 0.9 : 1.0
                            Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                            Behavior on color { ColorAnimation { duration: Motion.fast } }

                            Text {
                                anchors.centerIn: parent
                                text: SystemStatus.muted ? "󰖁" : "󰕾"
                                color: SystemStatus.muted ? Theme.fgError : Theme.fgSurface
                                font.family: Theme.fontMono
                                font.pixelSize: 16
                            }

                            MouseArea {
                                id: outMuteM
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: SystemStatus.toggleMute()
                            }
                        }
                    }
                }

                // Microphone Input Volume + side mute button
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            text: "Microphone"
                            color: Theme.fgSurfaceVariant
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: SystemStatus.micMuted ? "Muted" : (Math.round(SystemStatus.micVolume * 100) + "%")
                            color: SystemStatus.micMuted ? Theme.error : Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        A17Slider {
                            icon: SystemStatus.micMuted ? "󰍭" : "󰍬"
                            value: SystemStatus.micVolume
                            muted: SystemStatus.micMuted
                            onValueEdited: v => SystemStatus.setMicVolume(v)
                        }

                        Rectangle {
                            Layout.preferredWidth: 34
                            Layout.preferredHeight: 34
                            radius: 17
                            color: SystemStatus.micMuted
                                ? Theme.error
                                : (micMuteM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh)
                            scale: micMuteM.pressed ? 0.9 : 1.0
                            Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                            Behavior on color { ColorAnimation { duration: Motion.fast } }

                            Text {
                                anchors.centerIn: parent
                                text: SystemStatus.micMuted ? "󰍭" : "󰍬"
                                color: SystemStatus.micMuted ? Theme.fgError : Theme.fgSurface
                                font.family: Theme.fontMono
                                font.pixelSize: 16
                            }

                            MouseArea {
                                id: micMuteM
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: SystemStatus.toggleMicMute()
                            }
                        }
                    }
                }

                // Per-App Audio Streams (backed by incremental ListModel so dragging never breaks)
                ColumnLayout {
                    visible: audioAppsModel.count > 0
                    Layout.fillWidth: true
                    spacing: 8

                    Text {
                        text: "Apps"
                        color: Theme.fgSurfaceVariant
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                    }

                    Repeater {
                        model: audioAppsModel

                        delegate: ColumnLayout {
                            id: appAudioRow
                            required property int streamId
                            required property string name
                            required property string media
                            required property bool muted
                            required property real volume

                            Layout.fillWidth: true
                            spacing: 4

                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: appAudioRow.media ? (appAudioRow.name + " · " + appAudioRow.media) : appAudioRow.name
                                    color: Theme.fgSurface
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    font.weight: Font.Medium
                                }
                                Text {
                                    text: appAudioRow.muted ? "Muted" : (Math.round(appAudioRow.volume * 100) + "%")
                                    color: appAudioRow.muted ? Theme.error : Theme.fgSurfaceVariant
                                    font.family: Theme.fontSans
                                    font.pixelSize: 10
                                    font.weight: Font.DemiBold
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8

                                A17Slider {
                                    icon: appAudioRow.muted ? "󰖁" : "󰎆"
                                    value: Math.min(1.0, appAudioRow.volume)
                                    muted: appAudioRow.muted
                                    onValueEdited: v => SystemStatus.setAppVolume(appAudioRow.streamId, v)
                                }

                                Rectangle {
                                    Layout.preferredWidth: 34
                                    Layout.preferredHeight: 34
                                    radius: 17
                                    color: appAudioRow.muted
                                        ? Theme.error
                                        : (appMuteM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh)
                                    scale: appMuteM.pressed ? 0.9 : 1.0
                                    Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                                    Text {
                                        anchors.centerIn: parent
                                        text: appAudioRow.muted ? "󰖁" : "󰕾"
                                        color: appAudioRow.muted ? Theme.fgError : Theme.fgSurface
                                        font.family: Theme.fontMono
                                        font.pixelSize: 15
                                    }

                                    MouseArea {
                                        id: appMuteM
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: SystemStatus.toggleAppMute(appAudioRow.streamId)
                                    }
                                }
                            }
                        }
                    }
                }

                // Output Device Picker
                ColumnLayout {
                    visible: SystemStatus.audioSinks.length > 0
                    Layout.fillWidth: true
                    spacing: 4

                    Text {
                        text: "Output device"
                        color: Theme.fgSurfaceVariant
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                    }

                    Column {
                        Layout.fillWidth: true
                        spacing: 3

                        Repeater {
                            id: sinkRepeater
                            model: SystemStatus.audioSinks

                            delegate: Rectangle {
                                required property var modelData
                                required property int index
                                readonly property bool isFirst: index === 0
                                readonly property bool isLast: index === sinkRepeater.count - 1

                                width: parent.width
                                height: 44
                                topLeftRadius: modelData.isDefault ? 22 : (isFirst ? 18 : 6)
                                topRightRadius: modelData.isDefault ? 22 : (isFirst ? 18 : 6)
                                bottomLeftRadius: modelData.isDefault ? 22 : (isLast ? 18 : 6)
                                bottomRightRadius: modelData.isDefault ? 22 : (isLast ? 18 : 6)

                                color: modelData.isDefault
                                    ? Theme.primaryContainer
                                    : (sinkM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh)
                                Behavior on color { ColorAnimation { duration: Motion.fast } }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 14
                                    spacing: 10

                                    Text {
                                        text: modelData.isDefault ? "󰕾" : "󰓃"
                                        color: modelData.isDefault ? Theme.fgPrimaryContainer : Theme.fgSurfaceVariant
                                        font.family: Theme.fontMono
                                        font.pixelSize: 15
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: modelData.description
                                        color: modelData.isDefault ? Theme.fgPrimaryContainer : Theme.fgSurface
                                        font.family: Theme.fontSans
                                        font.pixelSize: 12
                                        font.weight: modelData.isDefault ? Font.DemiBold : Font.Normal
                                    }

                                    Text {
                                        visible: modelData.isDefault
                                        text: "󰄬"
                                        color: Theme.fgPrimaryContainer
                                        font.family: Theme.fontMono
                                        font.pixelSize: 14
                                    }
                                }

                                MouseArea {
                                    id: sinkM
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: SystemStatus.setDefaultSink(modelData.name)
                                }
                            }
                        }
                    }
                }

                // Input Device Picker
                ColumnLayout {
                    visible: SystemStatus.audioSources.length > 0
                    Layout.fillWidth: true
                    spacing: 4

                    Text {
                        text: "Input device"
                        color: Theme.fgSurfaceVariant
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                    }

                    Column {
                        Layout.fillWidth: true
                        spacing: 3

                        Repeater {
                            id: srcRepeater
                            model: SystemStatus.audioSources

                            delegate: Rectangle {
                                required property var modelData
                                required property int index
                                readonly property bool isFirst: index === 0
                                readonly property bool isLast: index === srcRepeater.count - 1

                                width: parent.width
                                height: 44
                                topLeftRadius: modelData.isDefault ? 22 : (isFirst ? 18 : 6)
                                topRightRadius: modelData.isDefault ? 22 : (isFirst ? 18 : 6)
                                bottomLeftRadius: modelData.isDefault ? 22 : (isLast ? 18 : 6)
                                bottomRightRadius: modelData.isDefault ? 22 : (isLast ? 18 : 6)

                                color: modelData.isDefault
                                    ? Theme.primaryContainer
                                    : (srcM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh)
                                Behavior on color { ColorAnimation { duration: Motion.fast } }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 14
                                    spacing: 10

                                    Text {
                                        text: "󰍬"
                                        color: modelData.isDefault ? Theme.fgPrimaryContainer : Theme.fgSurfaceVariant
                                        font.family: Theme.fontMono
                                        font.pixelSize: 15
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: modelData.description
                                        color: modelData.isDefault ? Theme.fgPrimaryContainer : Theme.fgSurface
                                        font.family: Theme.fontSans
                                        font.pixelSize: 12
                                        font.weight: modelData.isDefault ? Font.DemiBold : Font.Normal
                                    }

                                    Text {
                                        visible: modelData.isDefault
                                        text: "󰄬"
                                        color: Theme.fgPrimaryContainer
                                        font.family: Theme.fontMono
                                        font.pixelSize: 14
                                    }
                                }

                                MouseArea {
                                    id: srcM
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: SystemStatus.setDefaultSource(modelData.name)
                                }
                            }
                        }
                    }
                }
            }

            // --- SHELL SETTINGS & PATH CONFIG PANEL ---
            ColumnLayout {
                visible: qsWin.activePage === "settings"
                Layout.fillWidth: true
                spacing: 12

                // Category tabs with gliding pill
                Rectangle {
                    id: settingsTabBar
                    Layout.fillWidth: true
                    Layout.preferredHeight: 34
                    radius: 17
                    color: Theme.surfaceContainerHigh

                    readonly property var tabList: [
                        { id: "general", label: "General" },
                        { id: "desktop", label: "Desktop" },
                        { id: "power",   label: "Power" },
                        { id: "look",    label: "Look" },
                        { id: "system",  label: "System" }
                    ]
                    readonly property int activeTabIdx: {
                        for (let i = 0; i < tabList.length; i++) {
                            if (tabList[i].id === qsWin.settingsTab) return i;
                        }
                        return 0;
                    }
                    readonly property var activeTabItem: tabRepeater.itemAt(activeTabIdx)

                    // Gliding pill behind tabs (computed from bar width so it's never 0 on first open)
                    readonly property real tabW: Math.max(0, (width - 6 - 3 * (tabList.length - 1)) / tabList.length)
                    Rectangle {
                        z: 0
                        y: 3
                        height: parent.height - 6
                        x: 3 + settingsTabBar.activeTabIdx * (settingsTabBar.tabW + 3)
                        width: settingsTabBar.tabW
                        radius: 14
                        color: Theme.primary

                        Behavior on x {
                            enabled: card.state === "open"
                            SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping; epsilon: 0.3 }
                        }
                    }

                    RowLayout {
                        z: 1
                        anchors.fill: parent
                        anchors.margins: 3
                        spacing: 3

                        Repeater {
                            id: tabRepeater
                            model: settingsTabBar.tabList
                            delegate: Item {
                                required property var modelData
                                readonly property bool sel: qsWin.displayedSettingsTab === modelData.id
                                Layout.fillWidth: true
                                Layout.fillHeight: true

                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    color: sel ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    font.weight: sel ? Font.DemiBold : Font.Medium
                                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: qsWin.switchSettingsTab(modelData.id)
                                }
                            }
                        }
                    }
                }

                // Animated tab content container
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: settingsTabCol.implicitHeight
                    clip: true

                    SequentialAnimation {
                        id: settingsTabAnim

                        ParallelAnimation {
                            NumberAnimation {
                                target: settingsTabSlide
                                property: "x"
                                to: -qsWin.settingsTabDir * 24
                                duration: 100
                                easing.type: Easing.InCubic
                            }
                            NumberAnimation {
                                target: settingsTabCol
                                property: "opacity"
                                to: 0.0
                                duration: 90
                                easing.type: Easing.InQuad
                            }
                        }

                        ScriptAction {
                            script: {
                                qsWin.displayedSettingsTab = qsWin.settingsTab;
                                settingsTabSlide.x = qsWin.settingsTabDir * 24;
                            }
                        }

                        ParallelAnimation {
                            NumberAnimation {
                                target: settingsTabSlide
                                property: "x"
                                to: 0
                                duration: 160
                                easing.type: Easing.OutCubic
                            }
                            NumberAnimation {
                                target: settingsTabCol
                                property: "opacity"
                                to: 1.0
                                duration: 150
                                easing.type: Easing.OutQuad
                            }
                        }
                    }

                    ColumnLayout {
                        id: settingsTabCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        spacing: 12
                        transform: Translate { id: settingsTabSlide; x: 0 }

                // Profile picture path + smooth crossfading circular preview + file picker
                ColumnLayout {
                    visible: qsWin.displayedSettingsTab === "look"
                    Layout.fillWidth: true
                    spacing: 5

                    Text {
                        text: "Profile picture"
                        color: Theme.fgSurfaceVariant
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        ClippingRectangle {
                            Layout.preferredWidth: 38
                            Layout.preferredHeight: 38
                            radius: 19
                            color: Theme.primaryContainer

                            Text {
                                anchors.centerIn: parent
                                text: "󰀄"
                                color: Theme.fgPrimaryContainer
                                font.family: Theme.fontMono
                                font.pixelSize: 18
                                opacity: avatarPrevImg.status === Image.Ready ? 0.0 : 1.0
                                Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                            }

                            Image {
                                id: avatarPrevImg
                                anchors.fill: parent
                                source: ShellState.resolvedUserAvatarPath ? ("file://" + ShellState.resolvedUserAvatarPath) : ""
                                fillMode: Image.PreserveAspectCrop
                                opacity: status === Image.Ready ? 1.0 : 0.0
                                Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                                smooth: true
                                mipmap: true
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 38
                            radius: 19
                            color: Theme.surfaceContainerHigh
                            border.width: avatarInput.activeFocus ? 1.5 : 1
                            border.color: avatarInput.activeFocus ? Theme.primary : Theme.glassBorder

                            TextInput {
                                id: avatarInput
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                verticalAlignment: TextInput.AlignVCenter
                                color: Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                clip: true
                                text: ShellState.userAvatarPath
                                onEditingFinished: {
                                    const v = text.trim();
                                    ShellState.userAvatarPath = v.length > 0 ? v : "~/.face";
                                }
                                Keys.onReturnPressed: {
                                    focus = false;
                                    editingFinished();
                                }
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: 36
                            Layout.preferredHeight: 36
                            radius: 18
                            color: pickAvM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                            scale: pickAvM.pressed ? 0.9 : 1.0
                            Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                            Text { anchors.centerIn: parent; text: "󰉋"; color: Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 15 }
                            MouseArea {
                                id: pickAvM
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: ShellState.pickAvatarFile()
                            }
                        }
                    }
                }

                // Screenshots folder path + folder picker
                // Taskbar mode 3-way M3E segmented control
                ColumnLayout {
                    visible: qsWin.displayedSettingsTab === "general"
                    Layout.fillWidth: true
                    spacing: 5

                    Text {
                        text: "Taskbar mode"
                        color: Theme.fgSurfaceVariant
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Repeater {
                            model: [
                                { id: "always", label: "Fixed" },
                                { id: "popup", label: "Pop-up" },
                                { id: "off", label: "Off" }
                            ]

                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool selected: ShellState.dockMode === modelData.id
                                Layout.fillWidth: true
                                Layout.preferredHeight: 34
                                radius: selected ? 17 : 10
                                color: selected ? Theme.primary : Theme.surfaceContainerHigh
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                                Behavior on radius { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }

                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    color: selected ? Theme.fgPrimary : Theme.fgSurface
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    font.weight: selected ? Font.DemiBold : Font.Medium
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: ShellState.dockMode = modelData.id
                                }
                            }
                        }
                    }
                }

                // Shell toggles (24h clock + Desktop widgets + Polkit + Launcher sort)
                Column {
                    visible: qsWin.displayedSettingsTab === "general"
                    Layout.fillWidth: true
                    spacing: 3

                    // 24-hour clock
                    Rectangle {
                        width: parent.width
                        height: 46
                        topLeftRadius: 18; topRightRadius: 18
                        bottomLeftRadius: 6; bottomRightRadius: 6
                        color: Theme.surfaceContainerHigh

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 12
                            Text {
                                Layout.fillWidth: true
                                text: "24-hour clock"
                                color: Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }
                            Rectangle {
                                Layout.preferredWidth: 44
                                Layout.preferredHeight: 24
                                radius: 12
                                color: ShellState.use24HourClock ? Theme.primary : Theme.surfaceContainerHighest
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: ShellState.use24HourClock ? (parent.width - width - 3) : 3
                                    width: 18; height: 18; radius: 9
                                    color: ShellState.use24HourClock ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                    Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                                }
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ShellState.use24HourClock = !ShellState.use24HourClock
                        }
                    }

                    // Auto-apply updates
                    Rectangle {
                        width: parent.width
                        height: 46
                        topLeftRadius: 6; topRightRadius: 6
                        bottomLeftRadius: 6; bottomRightRadius: 6
                        color: Theme.surfaceContainerHigh

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 12
                            Text {
                                Layout.fillWidth: true
                                text: "Auto-apply updates"
                                color: Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }
                            Rectangle {
                                Layout.preferredWidth: 44
                                Layout.preferredHeight: 24
                                radius: 12
                                color: ShellState.autoApplyUpdates ? Theme.primary : Theme.surfaceContainerHighest
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: ShellState.autoApplyUpdates ? (parent.width - width - 3) : 3
                                    width: 18; height: 18; radius: 9
                                    color: ShellState.autoApplyUpdates ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                    Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                                }
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ShellState.autoApplyUpdates = !ShellState.autoApplyUpdates
                        }
                    }

                    // Hide paused media on lockscreen
                    Rectangle {
                        width: parent.width
                        height: 46
                        topLeftRadius: 6; topRightRadius: 6
                        bottomLeftRadius: 6; bottomRightRadius: 6
                        color: Theme.surfaceContainerHigh

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 12
                            Text {
                                Layout.fillWidth: true
                                text: "Hide paused media on lockscreen"
                                color: Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }
                            Rectangle {
                                Layout.preferredWidth: 44
                                Layout.preferredHeight: 24
                                radius: 12
                                color: ShellState.hidePausedLockMedia ? Theme.primary : Theme.surfaceContainerHighest
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: ShellState.hidePausedLockMedia ? (parent.width - width - 3) : 3
                                    width: 18; height: 18; radius: 9
                                    color: ShellState.hidePausedLockMedia ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                    Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                                }
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ShellState.hidePausedLockMedia = !ShellState.hidePausedLockMedia
                        }
                    }

                    // Polkit authentication agent
                    Rectangle {
                        width: parent.width
                        height: 46
                        topLeftRadius: 6; topRightRadius: 6
                        bottomLeftRadius: 6; bottomRightRadius: 6
                        color: Theme.surfaceContainerHigh

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 12
                            Text {
                                Layout.fillWidth: true
                                text: "Polkit authentication agent"
                                color: Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }
                            Rectangle {
                                Layout.preferredWidth: 44
                                Layout.preferredHeight: 24
                                radius: 12
                                color: ShellState.polkitEnabled ? Theme.primary : Theme.surfaceContainerHighest
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: ShellState.polkitEnabled ? (parent.width - width - 3) : 3
                                    width: 18; height: 18; radius: 9
                                    color: ShellState.polkitEnabled ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                    Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                                }
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ShellState.polkitEnabled = !ShellState.polkitEnabled
                        }
                    }

                    Rectangle {
                        width: parent.width
                        height: 46
                        radius: 6
                        color: Theme.surfaceContainerHigh

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 12
                            Text {
                                Layout.fillWidth: true
                                text: "Sort launcher by most opened"
                                color: Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }
                            Rectangle {
                                Layout.preferredWidth: 44
                                Layout.preferredHeight: 24
                                radius: 12
                                color: ShellState.launcherSortByUsage ? Theme.primary : Theme.surfaceContainerHighest
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: ShellState.launcherSortByUsage ? (parent.width - width - 3) : 3
                                    width: 18; height: 18; radius: 9
                                    color: ShellState.launcherSortByUsage ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                    Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                                }
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ShellState.launcherSortByUsage = !ShellState.launcherSortByUsage
                        }
                    }

                    Rectangle {
                        width: parent.width
                        height: 46
                        topLeftRadius: 6; topRightRadius: 6
                        bottomLeftRadius: 18; bottomRightRadius: 18
                        color: Theme.surfaceContainerHigh

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 12
                            Text {
                                Layout.fillWidth: true
                                text: "Media pill visualizer"
                                color: Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }
                            Rectangle {
                                Layout.preferredWidth: 44
                                Layout.preferredHeight: 24
                                radius: 12
                                color: ShellState.mediaVisualizer ? Theme.primary : Theme.surfaceContainerHighest
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: ShellState.mediaVisualizer ? (parent.width - width - 3) : 3
                                    width: 18; height: 18; radius: 9
                                    color: ShellState.mediaVisualizer ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                    Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                                }
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ShellState.mediaVisualizer = !ShellState.mediaVisualizer
                        }
                    }
                }

                // Idle & Auto-lock settings (swayidle) — greyed out with tooltip if swayidle is not installed
                Rectangle {
                    id: idleCard
                    visible: qsWin.displayedSettingsTab === "power"
                    Layout.fillWidth: true
                    Layout.preferredHeight: idleCfgCol.implicitHeight + 20
                    radius: 18
                    color: Theme.surfaceContainerHigh
                    opacity: ShellState.hasSwayidle ? 1.0 : 0.48

                    MouseArea {
                        id: idleDisabledHover
                        visible: !ShellState.hasSwayidle
                        anchors.fill: parent
                        hoverEnabled: true
                        z: 5
                    }

                    // Tooltip when swayidle is missing
                    Rectangle {
                        visible: !ShellState.hasSwayidle && idleDisabledHover.containsMouse
                        z: 10
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.top
                        anchors.bottomMargin: 4
                        width: Math.min(parent.width, idleTipTxt.implicitWidth + 18)
                        height: idleTipTxt.implicitHeight + 10
                        radius: 10
                        color: Theme.surfaceContainerHighest
                        border.width: 1
                        border.color: Theme.glassBorder

                        Text {
                            id: idleTipTxt
                            anchors.centerIn: parent
                            text: "Install `swayidle` to enable idle auto-lock & sleep"
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 10
                            font.weight: Font.Medium
                        }
                    }

                    ColumnLayout {
                        id: idleCfgCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 10
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Text { text: "󰒲"; color: Theme.primary; font.family: Theme.fontMono; font.pixelSize: 15 }
                            Text {
                                Layout.fillWidth: true
                                text: "Idle auto-lock & sleep"
                                color: Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }

                            Rectangle {
                                Layout.preferredWidth: 38
                                Layout.preferredHeight: 22
                                radius: 11
                                color: (ShellState.hasSwayidle && ShellState.idleEnabled) ? Theme.primary : Theme.surfaceContainerHighest
                                Behavior on color { ColorAnimation { duration: Motion.fast } }

                                Rectangle {
                                    width: 16; height: 16; radius: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: (ShellState.hasSwayidle && ShellState.idleEnabled) ? 19 : 3
                                    color: (ShellState.hasSwayidle && ShellState.idleEnabled) ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                    Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    enabled: ShellState.hasSwayidle
                                    cursorShape: ShellState.hasSwayidle ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: ShellState.idleEnabled = !ShellState.idleEnabled
                                }
                            }
                        }

                        // Lock timeout chips
                        SettingChipRow {
                            visible: ShellState.hasSwayidle && ShellState.idleEnabled
                            label: "Lock"
                            allowCustom: true
                            customFactor: 60
                            customSuffix: "m"
                            customMin: 1
                            customMax: 240
                            currentValue: ShellState.idleLockSec
                            options: [
                                { val: 120,  label: "2m" },
                                { val: 300,  label: "5m" },
                                { val: 600,  label: "10m" },
                                { val: 1800, label: "30m" },
                                { val: 0,    label: "Off" }
                            ]
                            onPicked: v => ShellState.idleLockSec = v
                        }

                        // Suspend timeout chips
                        SettingChipRow {
                            visible: ShellState.hasSwayidle && ShellState.idleEnabled
                            label: "Sleep"
                            allowCustom: true
                            customFactor: 60
                            customSuffix: "m"
                            customMin: 1
                            customMax: 240
                            currentValue: ShellState.idleSleepSec
                            options: [
                                { val: 600,  label: "10m" },
                                { val: 900,  label: "15m" },
                                { val: 1800, label: "30m" },
                                { val: 3600, label: "1h" },
                                { val: 0,    label: "Off" }
                            ]
                            onPicked: v => ShellState.idleSleepSec = v
                        }
                    }
                }

                // Battery warning & critical notification thresholds
                Rectangle {
                    id: batteryCard
                    visible: qsWin.displayedSettingsTab === "power"
                    Layout.fillWidth: true
                    Layout.preferredHeight: batCfgCol.implicitHeight + 20
                    radius: 18
                    color: Theme.surfaceContainerHigh

                    ColumnLayout {
                        id: batCfgCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 10
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Text { text: "󰁹"; color: Theme.primary; font.family: Theme.fontMono; font.pixelSize: 15 }
                            Text {
                                Layout.fillWidth: true
                                text: "Battery alerts"
                                color: Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }

                            Rectangle {
                                Layout.preferredWidth: 44
                                Layout.preferredHeight: 24
                                radius: 12
                                color: ShellState.batteryAlertsEnabled ? Theme.primary : Theme.surfaceContainerHighest
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: ShellState.batteryAlertsEnabled ? (parent.width - width - 3) : 3
                                    width: 18; height: 18; radius: 9
                                    color: ShellState.batteryAlertsEnabled ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                    Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: ShellState.batteryAlertsEnabled = !ShellState.batteryAlertsEnabled
                                }
                            }
                        }

                        SettingChipRow {
                            visible: ShellState.batteryAlertsEnabled
                            label: "Low"
                            allowCustom: true
                            customFactor: 1
                            customSuffix: "%"
                            customMin: 2
                            customMax: 50
                            currentValue: ShellState.batteryWarnThreshold
                            options: [
                                { val: 15, label: "15%" },
                                { val: 20, label: "20%" },
                                { val: 25, label: "25%" },
                                { val: 30, label: "30%" },
                                { val: 40, label: "40%" }
                            ]
                            onPicked: v => {
                                ShellState.batteryWarnThreshold = v;
                                if (ShellState.batteryCriticalThreshold >= v) {
                                    ShellState.batteryCriticalThreshold = Math.max(1, v - 5);
                                }
                            }
                        }

                        SettingChipRow {
                            visible: ShellState.batteryAlertsEnabled
                            label: "Critical"
                            allowCustom: true
                            customFactor: 1
                            customSuffix: "%"
                            customMin: 1
                            customMax: 30
                            currentValue: ShellState.batteryCriticalThreshold
                            activeColor: Theme.error
                            activeFgColor: Theme.fgError
                            options: [
                                { val: 1,  label: "1%" },
                                { val: 5,  label: "5%" },
                                { val: 10, label: "10%" },
                                { val: 15, label: "15%" },
                                { val: 20, label: "20%" }
                            ]
                            onPicked: v => {
                                ShellState.batteryCriticalThreshold = v;
                                if (ShellState.batteryWarnThreshold <= v) {
                                    ShellState.batteryWarnThreshold = Math.min(50, v + 5);
                                }
                            }
                        }
                    }
                }

                // Google Calendar (GNOME Online Accounts) — greyed out with tooltip if goa / goa-gtk aren't installed
                Rectangle {
                    id: goaBtn
                    visible: qsWin.displayedSettingsTab === "system"
                    Layout.fillWidth: true
                    Layout.preferredHeight: 42
                    radius: 21
                    color: (ShellState.hasGoaCalendar && goaBtnM.containsMouse) ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                    opacity: ShellState.hasGoaCalendar ? 1.0 : 0.48
                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                    // Tooltip when GOA or goa-gtk is missing
                    Rectangle {
                        visible: !ShellState.hasGoaCalendar && goaBtnM.containsMouse
                        z: 10
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.top
                        anchors.bottomMargin: 4
                        width: Math.min(parent.width, goaTipTxt.implicitWidth + 18)
                        height: goaTipTxt.implicitHeight + 10
                        radius: 10
                        color: Theme.surfaceContainerHighest
                        border.width: 1
                        border.color: Theme.glassBorder

                        Text {
                            id: goaTipTxt
                            anchors.centerIn: parent
                            text: "Install `gnome-online-accounts` & `gnome-online-accounts-gtk`"
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 10
                            font.weight: Font.Medium
                        }
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        spacing: 10

                        Text { text: "󰊭"; color: Theme.primary; font.family: Theme.fontMono; font.pixelSize: 16 }
                        Text {
                            Layout.fillWidth: true
                            text: "Google Calendar"
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }
                        Text {
                            text: CalendarEvents.accounts.length > 0
                                ? (CalendarEvents.accounts.length + " connected")
                                : (ShellState.hasGoaCalendar ? "Connect" : "Unavailable")
                            color: Theme.fgSurfaceVariant
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                        }
                        Text { text: "󰅂"; color: Theme.fgSurfaceVariant; font.family: Theme.fontMono; font.pixelSize: 15 }
                    }

                    MouseArea {
                        id: goaBtnM
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: ShellState.hasGoaCalendar ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: {
                            if (!ShellState.hasGoaCalendar) return;
                            ShellState.closeOverlay();
                            CalendarEvents.openOnlineAccounts();
                        }
                    }
                }

                // Wallpaper settings sub-menu button
                Rectangle {
                    visible: qsWin.displayedSettingsTab === "look"
                    Layout.fillWidth: true
                    Layout.preferredHeight: 42
                    radius: 21
                    color: wpSetBtnM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        spacing: 10

                        Text { text: "󰸉"; color: Theme.primary; font.family: Theme.fontMono; font.pixelSize: 16 }
                        Text {
                            Layout.fillWidth: true
                            text: "Wallpaper"
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }
                        Text {
                            text: Wallpaper.autoRotate ? "Auto" : (Wallpaper.useAwww ? "awww" : "Static")
                            color: Theme.fgSurfaceVariant
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                        }
                        Text { text: "󰅂"; color: Theme.fgSurfaceVariant; font.family: Theme.fontMono; font.pixelSize: 15 }
                    }

                    MouseArea {
                        id: wpSetBtnM
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: qsWin.openSubPage("wallpaper_settings")
                    }
                }

                // Taskbar window previews toggle
                Rectangle {
                    visible: qsWin.displayedSettingsTab === "look"
                    Layout.fillWidth: true
                    Layout.preferredHeight: 42
                    radius: 21
                    color: Theme.surfaceContainerHigh

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 12
                        Text {
                            Layout.fillWidth: true
                            text: "Taskbar window previews"
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }
                        Rectangle {
                            Layout.preferredWidth: 44
                            Layout.preferredHeight: 24
                            radius: 12
                            color: ShellState.dockWindowPreviews ? Theme.primary : Theme.surfaceContainerHighest
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                x: ShellState.dockWindowPreviews ? (parent.width - width - 3) : 3
                                width: 18; height: 18; radius: 9
                                color: ShellState.dockWindowPreviews ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                            }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: ShellState.dockWindowPreviews = !ShellState.dockWindowPreviews
                    }
                }

                // Taskbar window name tooltips toggle
                Rectangle {
                    visible: qsWin.displayedSettingsTab === "look"
                    Layout.fillWidth: true
                    Layout.preferredHeight: 42
                    radius: 21
                    color: Theme.surfaceContainerHigh

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 12
                        Text {
                            Layout.fillWidth: true
                            text: "Taskbar window tooltips"
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }
                        Rectangle {
                            Layout.preferredWidth: 44
                            Layout.preferredHeight: 24
                            radius: 12
                            color: ShellState.dockWindowTooltips ? Theme.primary : Theme.surfaceContainerHighest
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                x: ShellState.dockWindowTooltips ? (parent.width - width - 3) : 3
                                width: 18; height: 18; radius: 9
                                color: ShellState.dockWindowTooltips ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                            }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: ShellState.dockWindowTooltips = !ShellState.dockWindowTooltips
                    }
                }

                // Taskbar app name tooltips toggle
                Rectangle {
                    visible: qsWin.displayedSettingsTab === "look"
                    Layout.fillWidth: true
                    Layout.preferredHeight: 42
                    radius: 21
                    color: Theme.surfaceContainerHigh

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 12
                        Text {
                            Layout.fillWidth: true
                            text: "Taskbar app name tooltips"
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }
                        Rectangle {
                            Layout.preferredWidth: 44
                            Layout.preferredHeight: 24
                            radius: 12
                            color: ShellState.dockAppTooltips ? Theme.primary : Theme.surfaceContainerHighest
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                x: ShellState.dockAppTooltips ? (parent.width - width - 3) : 3
                                width: 18; height: 18; radius: 9
                                color: ShellState.dockAppTooltips ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                            }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: ShellState.dockAppTooltips = !ShellState.dockAppTooltips
                    }
                }

                // App templates sub-menu button
                Rectangle {
                    visible: qsWin.displayedSettingsTab === "look"
                    Layout.fillWidth: true
                    Layout.preferredHeight: 42
                    radius: 21
                    color: tplBtnM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        spacing: 10

                        Text { text: "󰏘"; color: Theme.primary; font.family: Theme.fontMono; font.pixelSize: 16 }
                        Text {
                            Layout.fillWidth: true
                            text: "App templates"
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }
                        Text {
                            text: ShellState.availableTemplates.length > 0 ? String(ShellState.availableTemplates.length) : ""
                            color: Theme.fgSurfaceVariant
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                        }
                        Text { text: "󰅂"; color: Theme.fgSurfaceVariant; font.family: Theme.fontMono; font.pixelSize: 15 }
                    }

                    MouseArea {
                        id: tplBtnM
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: qsWin.openSubPage("templates")
                    }
                }

                // Desktop tab: Widgets & Icons toggles + Edit button
                Column {
                    visible: qsWin.displayedSettingsTab === "desktop"
                    Layout.fillWidth: true
                    spacing: 3

                    // Desktop widgets
                    Rectangle {
                        width: parent.width
                        height: 46
                        topLeftRadius: 18; topRightRadius: 18
                        bottomLeftRadius: 6; bottomRightRadius: 6
                        color: Theme.surfaceContainerHigh

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 12
                            Text {
                                Layout.fillWidth: true
                                text: "Desktop widgets"
                                color: Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }
                            Rectangle {
                                Layout.preferredWidth: 44
                                Layout.preferredHeight: 24
                                radius: 12
                                color: ShellState.desktopWidgetsVisible ? Theme.primary : Theme.surfaceContainerHighest
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: ShellState.desktopWidgetsVisible ? (parent.width - width - 3) : 3
                                    width: 18; height: 18; radius: 9
                                    color: ShellState.desktopWidgetsVisible ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                    Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                                }
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ShellState.desktopWidgetsVisible = !ShellState.desktopWidgetsVisible
                        }
                    }

                    // Desktop icons
                    Rectangle {
                        width: parent.width
                        height: 46
                        topLeftRadius: 6; topRightRadius: 6
                        bottomLeftRadius: ShellState.desktopIconsVisible ? 6 : 18
                        bottomRightRadius: ShellState.desktopIconsVisible ? 6 : 18
                        color: Theme.surfaceContainerHigh

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 12
                            Text {
                                Layout.fillWidth: true
                                text: "Desktop icons"
                                color: Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }
                            Rectangle {
                                Layout.preferredWidth: 44
                                Layout.preferredHeight: 24
                                radius: 12
                                color: ShellState.desktopIconsVisible ? Theme.primary : Theme.surfaceContainerHighest
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: ShellState.desktopIconsVisible ? (parent.width - width - 3) : 3
                                    width: 18; height: 18; radius: 9
                                    color: ShellState.desktopIconsVisible ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                    Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                                }
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ShellState.desktopIconsVisible = !ShellState.desktopIconsVisible
                        }
                    }

                    // Snap desktop icons to grid
                    Rectangle {
                        visible: ShellState.desktopIconsVisible
                        width: parent.width
                        height: 46
                        radius: 6
                        color: Theme.surfaceContainerHigh

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 12
                            Text {
                                Layout.fillWidth: true
                                text: "Snap icons to grid"
                                color: Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }
                            Rectangle {
                                Layout.preferredWidth: 44
                                Layout.preferredHeight: 24
                                radius: 12
                                color: ShellState.desktopIconsSnapGrid ? Theme.primary : Theme.surfaceContainerHighest
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: ShellState.desktopIconsSnapGrid ? (parent.width - width - 3) : 3
                                    width: 18; height: 18; radius: 9
                                    color: ShellState.desktopIconsSnapGrid ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                    Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                                }
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ShellState.desktopIconsSnapGrid = !ShellState.desktopIconsSnapGrid
                        }
                    }

                    // Prevent desktop icons from being placed under desktop widgets
                    Rectangle {
                        visible: ShellState.desktopIconsVisible
                        width: parent.width
                        height: 46
                        radius: 6
                        color: Theme.surfaceContainerHigh

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 12
                            Text {
                                Layout.fillWidth: true
                                text: "Avoid desktop widgets"
                                color: Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }
                            Rectangle {
                                Layout.preferredWidth: 44
                                Layout.preferredHeight: 24
                                radius: 12
                                color: ShellState.desktopIconsAvoidWidgets ? Theme.primary : Theme.surfaceContainerHighest
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: ShellState.desktopIconsAvoidWidgets ? (parent.width - width - 3) : 3
                                    width: 18; height: 18; radius: 9
                                    color: ShellState.desktopIconsAvoidWidgets ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                    Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                                }
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ShellState.desktopIconsAvoidWidgets = !ShellState.desktopIconsAvoidWidgets
                        }
                    }

                    // Desktop icon scale
                    Rectangle {
                        visible: ShellState.desktopIconsVisible
                        width: parent.width
                        height: 46
                        topLeftRadius: 6; topRightRadius: 6
                        bottomLeftRadius: 18; bottomRightRadius: 18
                        color: Theme.surfaceContainerHigh

                        SettingChipRow {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 12
                            label: "Icon size"
                            currentValue: ShellState.desktopIconScale
                            options: [
                                { val: 0.8,  label: "S" },
                                { val: 1.0,  label: "M" },
                                { val: 1.25, label: "L" },
                                { val: 1.5,  label: "XL" }
                            ]
                            onPicked: v => ShellState.desktopIconScale = v
                        }
                    }
                }

                // Edit desktop widgets button
                Rectangle {
                    visible: qsWin.displayedSettingsTab === "desktop" && ShellState.desktopWidgetsVisible
                    Layout.fillWidth: true
                    Layout.preferredHeight: 42
                    radius: 21
                    color: editDwBtnM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        spacing: 10
                        Text { text: "󰖲"; color: Theme.primary; font.family: Theme.fontMono; font.pixelSize: 16 }
                        Text {
                            Layout.fillWidth: true
                            text: ShellState.editingDesktopWidgets ? "Done editing desktop widgets" : "Edit desktop widgets"
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }
                        Text { text: "󰅂"; color: Theme.fgSurfaceVariant; font.family: Theme.fontMono; font.pixelSize: 15 }
                    }

                    MouseArea {
                        id: editDwBtnM
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            ShellState.editingDesktopWidgets = !ShellState.editingDesktopWidgets;
                            if (ShellState.editingDesktopWidgets) ShellState.closeOverlay();
                        }
                    }
                }

                // Toggle "Hide from bar" option in tray context menu
                Rectangle {
                    visible: qsWin.displayedSettingsTab === "general"
                    Layout.fillWidth: true
                    Layout.preferredHeight: 46
                    radius: 16
                    color: Theme.surfaceContainerHigh

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 12
                        Text {
                            Layout.fillWidth: true
                            text: "Show 'Hide from bar' in tray menu"
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }
                        Rectangle {
                            Layout.preferredWidth: 44
                            Layout.preferredHeight: 24
                            radius: 12
                            color: ShellState.showHideFromBarOption ? Theme.primary : Theme.surfaceContainerHighest
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                x: ShellState.showHideFromBarOption ? (parent.width - width - 3) : 3
                                width: 18; height: 18; radius: 9
                                color: ShellState.showHideFromBarOption ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                            }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: ShellState.showHideFromBarOption = !ShellState.showHideFromBarOption
                    }
                }

                // Hidden tray apps management (only shown when tray apps are running or hidden)
                ColumnLayout {
                    visible: qsWin.displayedSettingsTab === "general" && (SystemTray.items.values.length > 0 || ShellState.hiddenTrayIds.length > 0)
                    Layout.fillWidth: true
                    spacing: 4

                    Text {
                        text: "Background tray icons"
                        color: Theme.fgSurfaceVariant
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: SystemTray.items

                            delegate: Rectangle {
                                required property var modelData
                                readonly property string tid: String(modelData.id || modelData.title || "")
                                readonly property bool shown: !ShellState.isTrayHidden(tid)

                                height: 28
                                width: trayChipRow.implicitWidth + 16
                                radius: 14
                                color: shown ? Theme.primaryContainer : Theme.surfaceContainerHigh
                                opacity: shown ? 1.0 : 0.65
                                Behavior on color { ColorAnimation { duration: Motion.fast } }

                                Row {
                                    id: trayChipRow
                                    anchors.centerIn: parent
                                    spacing: 6
                                    Image {
                                        width: 14; height: 14
                                        anchors.verticalCenter: parent.verticalCenter
                                        source: modelData.icon || ""
                                        smooth: true
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: String(modelData.title || modelData.id || "App").replace(/_status_icon_\d+$/i, "").replace(/_/g, " ").trim() || "App"
                                        color: shown ? Theme.fgPrimaryContainer : Theme.fgSurfaceVariant
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        font.weight: shown ? Font.DemiBold : Font.Normal
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: ShellState.toggleHideTray(tid)
                                }
                            }
                        }
                    }
                }

                // Customize bar & Control Center button
                Rectangle {
                    visible: qsWin.displayedSettingsTab === "look"
                    Layout.fillWidth: true
                    Layout.preferredHeight: 46
                    radius: 16
                    color: custBtnM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 10

                        Text { text: "󰕮"; color: Theme.primary; font.family: Theme.fontMono; font.pixelSize: 16 }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Text {
                                text: "Customize bar & controls"
                                color: Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }
                            Text {
                                text: ShellState.qsTiles.length + " tiles · " + ShellState.topBarItems.length + " bar items"
                                color: Theme.fgSurfaceVariant
                                font.family: Theme.fontSans
                                font.pixelSize: 10
                            }
                        }
                        Text { text: "󰅂"; color: Theme.fgSurfaceVariant; font.family: Theme.fontMono; font.pixelSize: 16 }
                    }

                    MouseArea {
                        id: custBtnM
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: qsWin.openSubPage("customize")
                    }
                }

                // Umbriel compositor settings button
                Rectangle {
                    visible: qsWin.displayedSettingsTab === "system"
                    Layout.fillWidth: true
                    Layout.preferredHeight: 50
                    radius: 18
                    color: umbBtnM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        spacing: 10

                        Text { text: "󰖲"; color: Theme.primary; font.family: Theme.fontMono; font.pixelSize: 16 }
                        Column {
                            Layout.fillWidth: true
                            spacing: 1
                            Text {
                                text: "Umbriel compositor"
                                color: Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }
                            Text {
                                text: "Layout, blur, effects, keybinds & displays"
                                color: Theme.fgSurfaceVariant
                                font.family: Theme.fontSans
                                font.pixelSize: 10
                            }
                        }
                        Text { text: "󰅂"; color: Theme.fgSurfaceVariant; font.family: Theme.fontMono; font.pixelSize: 16 }
                    }

                    MouseArea {
                        id: umbBtnM
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: ShellState.toggleOverlay("umbriel")
                    }
                }

                // Isolate launched apps in separate systemd scopes
                Rectangle {
                    visible: qsWin.displayedSettingsTab === "system"
                    Layout.fillWidth: true
                    Layout.preferredHeight: 54
                    radius: 18
                    color: Theme.surfaceContainerHigh

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 12
                        Column {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                width: parent.width
                                text: "Isolate launched apps"
                                color: Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                            }
                            Text {
                                width: parent.width
                                text: "Run apps in separate systemd scopes (OOM safe)"
                                color: Theme.fgSurfaceVariant
                                font.family: Theme.fontSans
                                font.pixelSize: 10
                                elide: Text.ElideRight
                            }
                        }
                        Rectangle {
                            Layout.preferredWidth: 44
                            Layout.preferredHeight: 24
                            radius: 12
                            color: ShellState.isolateLaunchedApps ? Theme.primary : Theme.surfaceContainerHighest
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                x: ShellState.isolateLaunchedApps ? (parent.width - width - 3) : 3
                                width: 18; height: 18; radius: 9
                                color: ShellState.isolateLaunchedApps ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                            }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: ShellState.isolateLaunchedApps = !ShellState.isolateLaunchedApps
                    }
                }

                // Open raw state.json shortcut
                Rectangle {
                    visible: qsWin.displayedSettingsTab === "system"
                    Layout.fillWidth: true
                    Layout.preferredHeight: 36
                    radius: 18
                    color: rawCfgM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                    Text {
                        anchors.centerIn: parent
                        text: "󰈔  Open settings.json"
                        color: Theme.fgSurfaceVariant
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }

                    MouseArea {
                        id: rawCfgM
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            ShellState.closeOverlay();
                            Quickshell.execDetached([
                                "sh", "-c",
                                "zed ~/.config/expressive-shell/settings.json || xdg-open ~/.config/expressive-shell/settings.json"
                            ]);
                        }
                    }
                }
                    }
                }
            }

            // --- APP TEMPLATES TOGGLE PANEL (Noctalia-compatible matugen templates) ---
            ColumnLayout {
                id: templatesPage
                visible: qsWin.activePage === "templates"
                Layout.fillWidth: true
                spacing: 10

                property string searchQuery: ""
                property string activeFilter: "all" // "all" | "enabled" | category name

                readonly property var filterTabs: {
                    const cats = new Set();
                    const all = ShellState.availableTemplates || [];
                    for (let i = 0; i < all.length; i++) {
                        const c = String(all[i].category || "").toLowerCase();
                        if (c && c !== "community-templates" && c !== "noctalia-builtin") cats.add(c);
                    }
                    const tabs = [
                        { id: "all", label: "All" },
                        { id: "enabled", label: "Enabled (" + ShellState.enabledTemplates.length + ")" }
                    ];
                    const sorted = Array.from(cats).sort();
                    for (let i = 0; i < sorted.length; i++) {
                        const c = sorted[i];
                        tabs.push({ id: c, label: c.charAt(0).toUpperCase() + c.slice(1) });
                    }
                    return tabs;
                }

                readonly property var filteredTemplates: {
                    const q = searchQuery.trim().toLowerCase();
                    const f = activeFilter;
                    const all = ShellState.availableTemplates || [];
                    return all.filter(t => {
                        if (f === "enabled" && ShellState.enabledTemplates.indexOf(t.id) === -1) return false;
                        if (f !== "all" && f !== "enabled" && String(t.category || "").toLowerCase() !== f) return false;
                        if (q.length === 0) return true;
                        return t.name.toLowerCase().indexOf(q) !== -1
                            || t.id.toLowerCase().indexOf(q) !== -1
                            || t.category.toLowerCase().indexOf(q) !== -1;
                    });
                }

                // Search bar with clear button
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 36
                    radius: 18
                    color: Theme.surfaceContainerHigh
                    border.width: tplSearchInput.activeFocus ? 1.5 : 1
                    border.color: tplSearchInput.activeFocus ? Theme.primary : Theme.glassBorder

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 10
                        spacing: 8

                        Text { text: "󰍉"; color: Theme.fgSurfaceVariant; font.family: Theme.fontMono; font.pixelSize: 14 }

                        TextInput {
                            id: tplSearchInput
                            Layout.fillWidth: true
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            clip: true
                            onTextChanged: templatesPage.searchQuery = text

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: tplSearchInput.text.length === 0
                                text: "Search " + ShellState.availableTemplates.length + " templates..."
                                color: Theme.fgSurfaceVariant
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                            }
                        }

                        Rectangle {
                            visible: tplSearchInput.text.length > 0
                            Layout.preferredWidth: 20
                            Layout.preferredHeight: 20
                            radius: 10
                            color: clrTplM.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                            Text { anchors.centerIn: parent; text: "󰅖"; color: Theme.fgSurfaceVariant; font.family: Theme.fontMono; font.pixelSize: 11 }
                            MouseArea {
                                id: clrTplM
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: tplSearchInput.text = ""
                            }
                        }
                    }
                }

                // Horizontal scrollable filter chips (All | Enabled | Categories)
                Flickable {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 28
                    contentWidth: chipRow.implicitWidth
                    contentHeight: height
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    Row {
                        id: chipRow
                        spacing: 6

                        Repeater {
                            model: templatesPage.filterTabs

                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool selected: templatesPage.activeFilter === modelData.id
                                height: 28
                                width: chipTxt.implicitWidth + 18
                                radius: 14
                                color: selected
                                    ? Theme.primary
                                    : (chipM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh)
                                Behavior on color { ColorAnimation { duration: Motion.fast } }

                                Text {
                                    id: chipTxt
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    color: selected ? Theme.fgPrimary : Theme.fgSurface
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    font.weight: selected ? Font.DemiBold : Font.Medium
                                }

                                MouseArea {
                                    id: chipM
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        templatesPage.activeFilter = modelData.id;
                                        tplFlick.contentY = 0;
                                    }
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    visible: templatesPage.filteredTemplates.length === 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: 68
                    radius: Theme.radiusLarge
                    color: Theme.surfaceContainerHigh
                    Text {
                        anchors.centerIn: parent
                        text: templatesPage.activeFilter === "enabled" ? "No templates enabled yet" : "No matching templates"
                        color: Theme.fgSurfaceVariant
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                    }
                }

                // Incremental ListModel + ListView with launcher-style add/remove/move/displaced animations
                ListModel {
                    id: tplModel
                }

                function syncTplModel() {
                    const list = filteredTemplates || [];
                    const nextIds = new Set(list.map(t => t.id));

                    for (let i = tplModel.count - 1; i >= 0; i--) {
                        if (!nextIds.has(tplModel.get(i).tplId)) {
                            tplModel.remove(i);
                        }
                    }

                    for (let target = 0; target < list.length; target++) {
                        const t = list[target];
                        let cur = -1;
                        for (let j = target; j < tplModel.count; j++) {
                            if (tplModel.get(j).tplId === t.id) {
                                cur = j;
                                break;
                            }
                        }
                        if (cur === -1) {
                            tplModel.insert(target, {
                                tplId: t.id,
                                name: t.name,
                                category: t.category,
                                docUrl: t.docUrl || ""
                            });
                        } else if (cur !== target) {
                            tplModel.move(cur, target, 1);
                        }
                    }
                }

                onFilteredTemplatesChanged: syncTplModel()
                Component.onCompleted: syncTplModel()

                // Fixed-height scrollable M3E template list (steady viewport prevents pop-in while filtering)
                ClippingRectangle {
                    visible: tplModel.count > 0
                    Layout.fillWidth: true
                    Layout.preferredHeight: 380
                    radius: 18
                    color: "transparent"

                    ListView {
                        id: tplFlick
                        anchors.fill: parent
                        model: tplModel
                        spacing: 3
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        add: Transition {
                            ParallelAnimation {
                                NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 150; easing.type: Easing.OutQuad }
                                SpringAnimation { property: "scale"; from: 0.92; to: 1.0; spring: Motion.popSpring; damping: Motion.popDamping }
                            }
                        }
                        remove: Transition {
                            ParallelAnimation {
                                NumberAnimation { property: "opacity"; to: 0.0; duration: 120; easing.type: Easing.InQuad }
                                NumberAnimation { property: "scale"; to: 0.92; duration: 120; easing.type: Easing.InQuad }
                            }
                        }
                        move: Transition {
                            NumberAnimation { properties: "y"; duration: 200; easing.type: Easing.OutCubic }
                        }
                        displaced: Transition {
                            NumberAnimation { properties: "y"; duration: 200; easing.type: Easing.OutCubic }
                        }

                        delegate: Rectangle {
                            id: tplRow
                            required property string tplId
                            required property string name
                            required property string category
                            required property string docUrl
                            required property int index

                            readonly property bool isFirst: index === 0
                            readonly property bool isLast: index === tplModel.count - 1
                            readonly property bool tplEnabled: ShellState.enabledTemplates.indexOf(tplId) !== -1

                            width: tplFlick.width
                            height: 48
                            topLeftRadius: isFirst ? 18 : 6
                            topRightRadius: isFirst ? 18 : 6
                            bottomLeftRadius: isLast ? 18 : 6
                            bottomRightRadius: isLast ? 18 : 6
                            color: tplRowM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                            Behavior on color { ColorAnimation { duration: Motion.fast } }

                            MouseArea {
                                id: tplRowM
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: ShellState.toggleTemplate(tplRow.tplId)
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 12
                                spacing: 8

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 0
                                    Text {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: tplRow.name
                                        color: Theme.fgSurface
                                        font.family: Theme.fontSans
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        text: tplRow.category
                                        color: Theme.fgSurfaceVariant
                                        font.family: Theme.fontSans
                                        font.pixelSize: 10
                                    }
                                }

                                // Noctalia docs external link button
                                Rectangle {
                                    visible: tplRow.docUrl.length > 0
                                    Layout.preferredWidth: 26
                                    Layout.preferredHeight: 26
                                    radius: 13
                                    color: docBtnM.containsMouse ? Theme.primaryContainer : "transparent"
                                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                                    Text {
                                        anchors.centerIn: parent
                                        text: "󰏌"
                                        color: docBtnM.containsMouse ? Theme.fgPrimaryContainer : Theme.fgSurfaceVariant
                                        font.family: Theme.fontMono
                                        font.pixelSize: 14
                                    }

                                    MouseArea {
                                        id: docBtnM
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: Quickshell.execDetached(["xdg-open", tplRow.docUrl])
                                    }
                                }

                                Rectangle {
                                    Layout.preferredWidth: 44
                                    Layout.preferredHeight: 24
                                    Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                                    radius: 12
                                    color: tplRow.tplEnabled ? Theme.primary : Theme.surfaceContainerHighest
                                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        x: tplRow.tplEnabled ? (parent.width - width - 3) : 3
                                        width: 18
                                        height: 18
                                        radius: 9
                                        color: tplRow.tplEnabled ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                        Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                                    }
                                }
                            }
                        }
                    }
                }

                // Bottom action: Open custom templates folder (toggles apply/undo immediately)
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 38
                    radius: 19
                    color: openDirM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                    scale: openDirM.pressed ? 0.97 : 1.0
                    Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                    Text {
                        id: openDirTxt
                        anchors.centerIn: parent
                        text: "󰉋  Open custom templates folder"
                        color: Theme.fgSurface
                        font.family: Theme.fontSans
                        font.pixelSize: 12
                        font.weight: Font.Medium
                    }

                    MouseArea {
                        id: openDirM
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            ShellState.closeOverlay();
                            Quickshell.execDetached(["xdg-open", ShellState.configDir + "/templates"]);
                        }
                    }
                }
            }

            // --- WALLPAPER SETTINGS SUB-PANEL ---
            ColumnLayout {
                visible: qsWin.activePage === "wallpaper_settings"
                Layout.fillWidth: true
                spacing: 12

                // Wallpapers folder path + folder picker
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 5

                    Text {
                        text: "Wallpapers folder"
                        color: Theme.fgSurfaceVariant
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 38
                            radius: 19
                            color: Theme.surfaceContainerHigh
                            border.width: wpDirInput.activeFocus ? 1.5 : 1
                            border.color: wpDirInput.activeFocus ? Theme.primary : Theme.glassBorder

                            TextInput {
                                id: wpDirInput
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                verticalAlignment: TextInput.AlignVCenter
                                color: Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                clip: true
                                text: ShellState.wallpapersDir
                                onEditingFinished: {
                                    const v = text.trim();
                                    ShellState.wallpapersDir = v.length > 0 ? v : "~/Pictures/Wallpapers";
                                }
                                Keys.onReturnPressed: {
                                    focus = false;
                                    editingFinished();
                                }
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: 36
                            Layout.preferredHeight: 36
                            radius: 18
                            color: pickWpM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                            scale: pickWpM.pressed ? 0.9 : 1.0
                            Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                            Text { anchors.centerIn: parent; text: "󰉋"; color: Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 15 }
                            MouseArea {
                                id: pickWpM
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: ShellState.pickWallpapersFolder()
                            }
                        }
                    }
                }

                // Engine & Auto-rotate toggles
                Column {
                    Layout.fillWidth: true
                    spacing: 3

                    Rectangle {
                        width: parent.width
                        height: 46
                        topLeftRadius: 18; topRightRadius: 18
                        bottomLeftRadius: 6; bottomRightRadius: 6
                        color: Theme.surfaceContainerHigh

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 12
                            Text {
                                Layout.fillWidth: true
                                text: "Animated wallpaper (awww)"
                                color: Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }
                            Rectangle {
                                Layout.preferredWidth: 44
                                Layout.preferredHeight: 24
                                radius: 12
                                color: Wallpaper.useAwww ? Theme.primary : Theme.surfaceContainerHighest
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: Wallpaper.useAwww ? (parent.width - width - 3) : 3
                                    width: 18; height: 18; radius: 9
                                    color: Wallpaper.useAwww ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                    Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                                }
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Wallpaper.toggleAwww()
                        }
                    }

                    Rectangle {
                        width: parent.width
                        height: 54
                        topLeftRadius: 6; topRightRadius: 6
                        bottomLeftRadius: 18; bottomRightRadius: 18
                        color: Theme.surfaceContainerHigh

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 12
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    Layout.fillWidth: true
                                    text: "Automatic Rotation"
                                    color: Theme.fgSurface
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: "Cycle wallpapers automatically on a timer"
                                    color: Theme.fgSurfaceVariant
                                    font.family: Theme.fontSans
                                    font.pixelSize: 10
                                }
                            }
                            Rectangle {
                                Layout.preferredWidth: 44
                                Layout.preferredHeight: 24
                                radius: 12
                                color: Wallpaper.autoRotate ? Theme.primary : Theme.surfaceContainerHighest
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: Wallpaper.autoRotate ? (parent.width - width - 3) : 3
                                    width: 18; height: 18; radius: 9
                                    color: Wallpaper.autoRotate ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                    Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                                }
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Wallpaper.autoRotate = !Wallpaper.autoRotate
                        }
                    }
                }

                // Order (Random | Alphabetical)
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 5

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text {
                            text: "Order"
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }
                        Text {
                            text: "Pick wallpapers randomly or alphabetically"
                            color: Theme.fgSurfaceVariant
                            font.family: Theme.fontSans
                            font.pixelSize: 10
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Repeater {
                            model: [
                                { id: "random", label: "Random" },
                                { id: "alphabetical", label: "Alphabetical" }
                            ]

                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool selected: ShellState.rotateOrder === modelData.id
                                Layout.fillWidth: true
                                Layout.preferredHeight: 34
                                radius: selected ? 17 : 10
                                color: selected ? Theme.primary : Theme.surfaceContainerHigh
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                                Behavior on radius { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }

                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    color: selected ? Theme.fgPrimary : Theme.fgSurface
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    font.weight: selected ? Font.DemiBold : Font.Medium
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: ShellState.rotateOrder = modelData.id
                                }
                            }
                        }
                    }
                }

                // Rotation Interval (presets + expandable Custom 10s stepper row)
                ColumnLayout {
                    id: rotIntSecCol
                    Layout.fillWidth: true
                    spacing: 6

                    property bool customOpen: [60, 300, 900, 1800, 3600].indexOf(ShellState.rotateIntervalSec) === -1

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text {
                            text: "Rotation Interval"
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }
                        Text {
                            text: "Time between wallpaper changes"
                            color: Theme.fgSurfaceVariant
                            font.family: Theme.fontSans
                            font.pixelSize: 10
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 4

                        Repeater {
                            model: [
                                { sec: 60, label: "1m" },
                                { sec: 300, label: "5m" },
                                { sec: 900, label: "15m" },
                                { sec: 1800, label: "30m" },
                                { sec: 3600, label: "1h" },
                                { sec: -1, label: "Custom" }
                            ]

                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool isCustomBtn: modelData.sec === -1
                                readonly property bool selected: isCustomBtn
                                    ? rotIntSecCol.customOpen
                                    : (!rotIntSecCol.customOpen && ShellState.rotateIntervalSec === modelData.sec)

                                Layout.fillWidth: true
                                Layout.preferredHeight: 34
                                radius: selected ? 17 : 10
                                color: selected ? Theme.primary : Theme.surfaceContainerHigh
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                                Behavior on radius { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }

                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    color: selected ? Theme.fgPrimary : Theme.fgSurface
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    font.weight: selected ? Font.DemiBold : Font.Medium
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (isCustomBtn) {
                                            rotIntSecCol.customOpen = true;
                                        } else {
                                            rotIntSecCol.customOpen = false;
                                            ShellState.rotateIntervalSec = modelData.sec;
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Smoothly expanding Custom interval row (±10s step or direct seconds input)
                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: rotIntSecCol.customOpen ? 38 : 0
                        clip: true
                        opacity: rotIntSecCol.customOpen ? 1.0 : 0.0
                        Behavior on Layout.preferredHeight { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                        Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }

                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            height: 36
                            radius: 18
                            color: Theme.surfaceContainerHigh
                            border.width: secInput.activeFocus ? 1.5 : 1
                            border.color: secInput.activeFocus ? Theme.primary : Theme.glassBorder

                            RowLayout {
                                anchors.fill: parent
                                spacing: 0

                                Rectangle {
                                    Layout.preferredWidth: 42
                                    Layout.fillHeight: true
                                    radius: 18
                                    color: decSecM.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                                    Text { anchors.centerIn: parent; text: "−10s"; color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.DemiBold }
                                    MouseArea {
                                        id: decSecM
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: ShellState.rotateIntervalSec = Math.max(10, ShellState.rotateIntervalSec - 10)
                                    }
                                }

                                TextInput {
                                    id: secInput
                                    Layout.fillWidth: true
                                    horizontalAlignment: TextInput.AlignHCenter
                                    verticalAlignment: TextInput.AlignVCenter
                                    color: Theme.fgSurface
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    font.weight: Font.DemiBold
                                    text: ShellState.rotateIntervalSec + "s"
                                    onActiveFocusChanged: {
                                        if (activeFocus) text = String(ShellState.rotateIntervalSec);
                                        else {
                                            const n = parseInt(text.replace(/[^0-9]/g, ""), 10);
                                            if (!isNaN(n) && n >= 10) ShellState.rotateIntervalSec = n;
                                            text = ShellState.rotateIntervalSec + "s";
                                        }
                                    }
                                    Keys.onReturnPressed: focus = false
                                }

                                Rectangle {
                                    Layout.preferredWidth: 42
                                    Layout.fillHeight: true
                                    radius: 18
                                    color: incSecM.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                                    Text { anchors.centerIn: parent; text: "+10s"; color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.DemiBold }
                                    MouseArea {
                                        id: incSecM
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: ShellState.rotateIntervalSec = ShellState.rotateIntervalSec + 10
                                    }
                                }
                            }
                        }
                    }
                }

                // Matugen Color Scheme Style
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text {
                            text: "Color Scheme"
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }
                        Text {
                            text: "Matugen palette generation style"
                            color: Theme.fgSurfaceVariant
                            font.family: Theme.fontSans
                            font.pixelSize: 10
                        }
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: 6

                        Repeater {
                            model: [
                                { id: "scheme-tonal-spot", label: "Tonal Spot" },
                                { id: "scheme-expressive", label: "Expressive" },
                                { id: "scheme-vibrant", label: "Vibrant" },
                                { id: "scheme-fidelity", label: "Fidelity" },
                                { id: "scheme-content", label: "Content" },
                                { id: "scheme-fruit-salad", label: "Fruit Salad" },
                                { id: "scheme-rainbow", label: "Rainbow" },
                                { id: "scheme-neutral", label: "Neutral" },
                                { id: "scheme-monochrome", label: "Monochrome" }
                            ]

                            delegate: Rectangle {
                                required property var modelData
                                readonly property bool selected: ShellState.matugenScheme === modelData.id
                                height: 28
                                width: schTxt.implicitWidth + 18
                                radius: 14
                                color: selected
                                    ? Theme.primary
                                    : (schM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh)
                                Behavior on color { ColorAnimation { duration: Motion.fast } }

                                Text {
                                    id: schTxt
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    color: selected ? Theme.fgPrimary : Theme.fgSurface
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    font.weight: selected ? Font.DemiBold : Font.Medium
                                }

                                MouseArea {
                                    id: schM
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: ShellState.matugenScheme = modelData.id
                                }
                            }
                        }
                    }
                }

                // Bottom actions: Next wallpaper + Open picker
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 36
                        radius: 18
                        color: Theme.primary
                        scale: nextWpM.pressed ? 0.96 : 1.0
                        Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }

                        Text {
                            anchors.centerIn: parent
                            text: "󰒝  Next wallpaper"
                            color: Theme.fgPrimary
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }

                        MouseArea {
                            id: nextWpM
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Wallpaper.nextWallpaper()
                        }
                    }

                    Rectangle {
                        Layout.preferredHeight: 36
                        Layout.preferredWidth: browseWpTxt.implicitWidth + 24
                        radius: 18
                        color: browseWpM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                        Behavior on color { ColorAnimation { duration: Motion.fast } }

                        Text {
                            id: browseWpTxt
                            anchors.centerIn: parent
                            text: "󰸉  Browse"
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            font.weight: Font.Medium
                        }

                        MouseArea {
                            id: browseWpM
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ShellState.toggleOverlay("wallpapers")
                        }
                    }
                }
            }

            // --- CUSTOMIZE CONTROL CENTER & TOP BAR PANEL ---
            Flickable {
                id: customizePage
                visible: qsWin.activePage === "customize"
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(460, custCol.implicitHeight)
                contentHeight: custCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                ColumnLayout {
                    id: custCol
                    width: parent.width
                    spacing: 10

                    readonly property var qsMeta: ({
                        "wifi": { label: "Wi-Fi", icon: "󰤨" },
                        "bluetooth": { label: "Bluetooth", icon: "󰂯" },
                        "mic": { label: "Microphone", icon: "󰍬" },
                        "widgets": { label: "Desktop widgets", icon: "󰕰" },
                        "theme": { label: "Dark / Light theme", icon: "󰔎" },
                        "dock": { label: "Taskbar mode", icon: "󰘔" },
                        "dnd": { label: "Do Not Disturb", icon: "󰂚" },
                        "ppd": { label: "Power profile", icon: "󰾅" },
                        "screenshot": { label: "Screen capture", icon: "󰹑" },
                        "nightlight": { label: "Night Light", icon: "󰖔" },
                        "caffeine": { label: "Caffeine", icon: "󰅶" }
                    })

                    readonly property var barMeta: ({
                        "media": { label: "Live media pill", icon: "󰎆" },
                        "tray": { label: "Background tray", icon: "󰀻" },
                        "keyboard": { label: "Keyboard layout", icon: "󰌌" },
                        "notifications": { label: "Notification bell", icon: "󰂚" },
                        "status": { label: "Status cluster", icon: "󰕾" }
                    })

                    // Build ordered list: enabled items first (in their current order), then disabled items
                    readonly property var orderedQsIds: {
                        const res = ShellState.qsTiles.slice();
                        for (const id of ShellState.allQsTileIds) {
                            if (res.indexOf(id) === -1) res.push(id);
                        }
                        return res;
                    }

                    readonly property var orderedBarIds: {
                        const res = ShellState.topBarItems.slice();
                        for (const id of ShellState.allTopBarItemIds) {
                            if (res.indexOf(id) === -1) res.push(id);
                        }
                        return res;
                    }

                    // Section 1: Control Center buttons
                    Text {
                        text: "CONTROL CENTER BUTTONS"
                        color: Theme.fgSurfaceVariant
                        font.family: Theme.fontSans
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 0.7
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 3

                        Repeater {
                            model: custCol.orderedQsIds

                            delegate: Rectangle {
                                id: qRow
                                required property string modelData
                                required property int index
                                readonly property string tid: modelData
                                readonly property bool isOn: ShellState.isQsTileEnabled(tid)
                                readonly property int enabledIdx: ShellState.qsTiles.indexOf(tid)
                                readonly property var meta: custCol.qsMeta[tid] || { label: tid, icon: "󰒓" }
                                readonly property bool isFirst: index === 0
                                readonly property bool isLast: index === custCol.orderedQsIds.length - 1

                                Layout.fillWidth: true
                                Layout.preferredHeight: 40
                                topLeftRadius: isFirst ? 16 : 6
                                topRightRadius: isFirst ? 16 : 6
                                bottomLeftRadius: isLast ? 16 : 6
                                bottomRightRadius: isLast ? 16 : 6
                                color: Theme.surfaceContainerHigh

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 8
                                    spacing: 8

                                    Text {
                                        text: qRow.meta.icon
                                        color: qRow.isOn ? Theme.primary : Theme.fgSurfaceVariant
                                        font.family: Theme.fontMono
                                        font.pixelSize: 15
                                    }

                                    Text {
                                        Layout.fillWidth: true
                                        text: qRow.meta.label
                                        color: qRow.isOn ? Theme.fgSurface : Theme.fgSurfaceVariant
                                        font.family: Theme.fontSans
                                        font.pixelSize: 12
                                        font.weight: Font.Medium
                                    }

                                    // Reorder up
                                    Rectangle {
                                        visible: qRow.isOn
                                        Layout.preferredWidth: 24
                                        Layout.preferredHeight: 24
                                        radius: 12
                                        color: qUpM.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                                        opacity: qRow.enabledIdx > 0 ? 1.0 : 0.3
                                        Text { anchors.centerIn: parent; text: "󰅃"; color: Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 14 }
                                        MouseArea {
                                            id: qUpM
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            enabled: qRow.enabledIdx > 0
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: ShellState.moveQsTile(qRow.tid, -1)
                                        }
                                    }

                                    // Reorder down
                                    Rectangle {
                                        visible: qRow.isOn
                                        Layout.preferredWidth: 24
                                        Layout.preferredHeight: 24
                                        radius: 12
                                        color: qDnM.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                                        opacity: qRow.enabledIdx < ShellState.qsTiles.length - 1 ? 1.0 : 0.3
                                        Text { anchors.centerIn: parent; text: "󰅀"; color: Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 14 }
                                        MouseArea {
                                            id: qDnM
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            enabled: qRow.enabledIdx < ShellState.qsTiles.length - 1
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: ShellState.moveQsTile(qRow.tid, 1)
                                        }
                                    }

                                    // Toggle switch
                                    Rectangle {
                                        Layout.preferredWidth: 36
                                        Layout.preferredHeight: 20
                                        radius: 10
                                        color: qRow.isOn ? Theme.primary : Theme.surfaceContainerHighest
                                        Behavior on color { ColorAnimation { duration: Motion.fast } }

                                        Rectangle {
                                            width: 14
                                            height: 14
                                            radius: 7
                                            anchors.verticalCenter: parent.verticalCenter
                                            x: qRow.isOn ? 19 : 3
                                            color: qRow.isOn ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                            Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: ShellState.toggleQsTile(qRow.tid)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Section 2: Top Bar icons
                    Text {
                        Layout.topMargin: 6
                        text: "TOP BAR ICONS"
                        color: Theme.fgSurfaceVariant
                        font.family: Theme.fontSans
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.letterSpacing: 0.7
                    }

                    ColumnLayout {
                        id: barDragCol
                        Layout.fillWidth: true
                        spacing: 3
                        property bool isDragging: false

                        ListModel { id: barOrderModel }

                        function syncBarOrderModel() {
                            if (isDragging) return;
                            const ord = ShellState.topBarOrder || [];
                            if (barOrderModel.count === ord.length) {
                                let same = true;
                                for (let i = 0; i < ord.length; i++) {
                                    if (barOrderModel.get(i).bid !== ord[i]) { same = false; break; }
                                }
                                if (same) return;
                            }
                            barOrderModel.clear();
                            for (let i = 0; i < ord.length; i++) {
                                barOrderModel.append({ bid: ord[i] });
                            }
                        }

                        Component.onCompleted: syncBarOrderModel()
                        Connections {
                            target: ShellState
                            function onTopBarOrderChanged() { barDragCol.syncBarOrderModel(); }
                        }

                        Repeater {
                            model: barOrderModel

                            delegate: Rectangle {
                                id: bRow
                                required property string bid
                                required property int index
                                readonly property bool isOn: ShellState.isTopBarItemEnabled(bid)
                                readonly property var meta: custCol.barMeta[bid] || { label: bid, icon: "󰒓" }
                                readonly property bool isFirst: index === 0
                                readonly property bool isLast: index === barOrderModel.count - 1
                                property bool dragging: false
                                property real dragStartY: 0
                                property real dragOffsetY: 0

                                Layout.fillWidth: true
                                Layout.preferredHeight: 40
                                z: dragging ? 20 : 0
                                topLeftRadius: isFirst ? 16 : 6
                                topRightRadius: isFirst ? 16 : 6
                                bottomLeftRadius: isLast ? 16 : 6
                                bottomRightRadius: isLast ? 16 : 6
                                color: dragging ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                                border.width: dragging ? 1.5 : 0
                                border.color: dragging ? Theme.primary : "transparent"
                                scale: dragging ? 1.03 : 1.0
                                transform: Translate { y: bRow.dragging ? bRow.dragOffsetY : 0 }
                                Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                                Behavior on color { ColorAnimation { duration: Motion.fast } }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 8

                                    // 6-dot drag grip + icon + label
                                    Item {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true

                                        RowLayout {
                                            anchors.fill: parent
                                            spacing: 8

                                            Text {
                                                text: "󰇙"
                                                color: bRow.dragging ? Theme.primary : Theme.fgSurfaceVariant
                                                font.family: Theme.fontMono
                                                font.pixelSize: 16
                                            }

                                            Text {
                                                text: bRow.meta.icon
                                                color: bRow.isOn ? Theme.primary : Theme.fgSurfaceVariant
                                                font.family: Theme.fontMono
                                                font.pixelSize: 15
                                            }

                                            Text {
                                                Layout.fillWidth: true
                                                text: bRow.meta.label
                                                color: bRow.isOn ? Theme.fgSurface : Theme.fgSurfaceVariant
                                                font.family: Theme.fontSans
                                                font.pixelSize: 12
                                                font.weight: Font.Medium
                                            }
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            preventStealing: true
                                            cursorShape: bRow.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                            onPressed: mouse => {
                                                bRow.dragStartY = mapToItem(barDragCol, 0, mouse.y).y;
                                                bRow.dragOffsetY = 0;
                                                bRow.dragging = true;
                                                barDragCol.isDragging = true;
                                            }
                                            onPositionChanged: mouse => {
                                                if (!bRow.dragging) return;
                                                const curY = mapToItem(barDragCol, 0, mouse.y).y;
                                                const dy = curY - bRow.dragStartY;
                                                bRow.dragOffsetY = dy;
                                                const step = 43;
                                                if (dy > step * 0.6 && bRow.index < barOrderModel.count - 1) {
                                                    const nextIdx = bRow.index + 1;
                                                    bRow.dragStartY += step;
                                                    bRow.dragOffsetY -= step;
                                                    barOrderModel.move(bRow.index, nextIdx, 1);
                                                    ShellState.moveTopBarItemTo(bRow.bid, nextIdx);
                                                } else if (dy < -step * 0.6 && bRow.index > 0) {
                                                    const prevIdx = bRow.index - 1;
                                                    bRow.dragStartY -= step;
                                                    bRow.dragOffsetY += step;
                                                    barOrderModel.move(bRow.index, prevIdx, 1);
                                                    ShellState.moveTopBarItemTo(bRow.bid, prevIdx);
                                                }
                                            }
                                            onReleased: {
                                                bRow.dragging = false;
                                                bRow.dragOffsetY = 0;
                                                barDragCol.isDragging = false;
                                                barDragCol.syncBarOrderModel();
                                            }
                                            onCanceled: {
                                                bRow.dragging = false;
                                                bRow.dragOffsetY = 0;
                                                barDragCol.isDragging = false;
                                                barDragCol.syncBarOrderModel();
                                            }
                                        }
                                    }

                                    // Toggle switch
                                    Rectangle {
                                        Layout.preferredWidth: 36
                                        Layout.preferredHeight: 20
                                        radius: 10
                                        color: bRow.isOn ? Theme.primary : Theme.surfaceContainerHighest
                                        Behavior on color { ColorAnimation { duration: Motion.fast } }

                                        Rectangle {
                                            width: 14
                                            height: 14
                                            radius: 7
                                            anchors.verticalCenter: parent.verticalCenter
                                            x: bRow.isOn ? 19 : 3
                                            color: bRow.isOn ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                            Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: ShellState.toggleTopBarItem(bRow.bid)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // System Monitor sub-page
            SystemMonitorView {
                visible: qsWin.activePage === "sysmon"
                Layout.fillWidth: true
            }

            // Screenshots sub-page
            ColumnLayout {
                visible: qsWin.activePage === "screenshot"
                Layout.fillWidth: true
                spacing: 10

                // Instant screenshot on release + action selector (Copy / Save / Both)
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 50
                    radius: 16
                    color: Theme.surfaceContainerHigh
                    z: 30

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 12
                        spacing: 8

                        Text {
                            Layout.fillWidth: true
                            text: "Instant screenshot"
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }

                        // Action dropdown (Copy / Save / Both)
                        A17Dropdown {
                            disabled: !ShellState.instantScreenshot
                            currentValue: ShellState.instantScreenshotAction
                            options: [
                                { val: "copy", label: "Copy" },
                                { val: "save", label: "Save" },
                                { val: "both", label: "Both" }
                            ]
                            onPicked: v => ShellState.instantScreenshotAction = v
                        }

                        Rectangle {
                            Layout.preferredWidth: 44
                            Layout.preferredHeight: 24
                            radius: 12
                            color: ShellState.instantScreenshot ? Theme.primary : Theme.surfaceContainerHighest
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                x: ShellState.instantScreenshot ? (parent.width - width - 3) : 3
                                width: 18; height: 18; radius: 9
                                color: ShellState.instantScreenshot ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: ShellState.instantScreenshot = !ShellState.instantScreenshot
                            }
                        }
                    }
                }

                // Ctrl 1:1 lock
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 46
                    radius: 16
                    color: Theme.surfaceContainerHigh
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8
                        Text { text: "󰩭"; color: Theme.fgSurfaceVariant; font.family: Theme.fontMono; font.pixelSize: 15 }
                        Text {
                            Layout.fillWidth: true
                            text: "Screenshot Ctrl 1:1 lock"
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }
                        Rectangle {
                            Layout.preferredWidth: 44
                            Layout.preferredHeight: 24
                            radius: 12
                            color: ShellState.screenshotCtrlSquare ? Theme.primary : Theme.surfaceContainerHighest
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                x: ShellState.screenshotCtrlSquare ? (parent.width - width - 3) : 3
                                width: 18; height: 18; radius: 9
                                color: ShellState.screenshotCtrlSquare ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                            }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: ShellState.screenshotCtrlSquare = !ShellState.screenshotCtrlSquare
                    }
                }

                // Shift drag move
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 46
                    radius: 16
                    color: Theme.surfaceContainerHigh
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8
                        Text { text: "󰆾"; color: Theme.fgSurfaceVariant; font.family: Theme.fontMono; font.pixelSize: 15 }
                        Text {
                            Layout.fillWidth: true
                            text: "Screenshot Shift drag move"
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }
                        Rectangle {
                            Layout.preferredWidth: 44
                            Layout.preferredHeight: 24
                            radius: 12
                            color: ShellState.screenshotShiftMove ? Theme.primary : Theme.surfaceContainerHighest
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                x: ShellState.screenshotShiftMove ? (parent.width - width - 3) : 3
                                width: 18; height: 18; radius: 9
                                color: ShellState.screenshotShiftMove ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                            }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: ShellState.screenshotShiftMove = !ShellState.screenshotShiftMove
                    }
                }

                // Window snapping
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 46
                    radius: 16
                    color: Theme.surfaceContainerHigh
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 8
                        Text { text: "󰖲"; color: Theme.fgSurfaceVariant; font.family: Theme.fontMono; font.pixelSize: 15 }
                        Text {
                            Layout.fillWidth: true
                            text: "Window snapping"
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }
                        Rectangle {
                            Layout.preferredWidth: 44
                            Layout.preferredHeight: 24
                            radius: 12
                            color: ShellState.screenshotWindowSnap ? Theme.primary : Theme.surfaceContainerHighest
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                x: ShellState.screenshotWindowSnap ? (parent.width - width - 3) : 3
                                width: 18; height: 18; radius: 9
                                color: ShellState.screenshotWindowSnap ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                            }
                        }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: ShellState.screenshotWindowSnap = !ShellState.screenshotWindowSnap
                    }
                }

                // Screenshot delay slider (0s default, editable for any number of seconds)
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 72
                    radius: 16
                    color: Theme.surfaceContainerHigh
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        anchors.topMargin: 8
                        anchors.bottomMargin: 8
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Text { text: "󰔛"; color: Theme.fgSurfaceVariant; font.family: Theme.fontMono; font.pixelSize: 15 }
                            Text {
                                Layout.fillWidth: true
                                text: "Screenshot delay"
                                color: Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.Medium
                            }
                            Rectangle {
                                Layout.preferredWidth: 52
                                Layout.preferredHeight: 24
                                radius: 12
                                color: Theme.surfaceContainerHighest
                                border.width: delayInput.activeFocus ? 1.5 : 0
                                border.color: Theme.primary
                                Row {
                                    anchors.centerIn: parent
                                    spacing: 1
                                    TextInput {
                                        id: delayInput
                                        width: Math.max(14, contentWidth + 2)
                                        text: String(ShellState.screenshotDelay)
                                        color: Theme.fgSurface
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        horizontalAlignment: Text.AlignRight
                                        validator: DoubleValidator { bottom: 0; top: 9999; decimals: 2; notation: DoubleValidator.StandardNotation }
                                        selectByMouse: true
                                        onEditingFinished: {
                                            const n = parseFloat(text.replace(",", "."));
                                            ShellState.screenshotDelay = isNaN(n) ? 0 : Math.max(0, Math.round(n * 100) / 100);
                                            text = String(ShellState.screenshotDelay);
                                        }
                                        Keys.onReturnPressed: focus = false
                                        Keys.onEscapePressed: {
                                            text = String(ShellState.screenshotDelay);
                                            focus = false;
                                        }
                                    }
                                    Text {
                                        text: "s"
                                        color: Theme.fgSurfaceVariant
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                    }
                                }
                            }
                        }

                        A17Slider {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 24
                            value: Math.min(1.0, ShellState.screenshotDelay / 10.0)
                            onValueEdited: v => {
                                ShellState.screenshotDelay = Math.round(v * 100) / 10;
                            }
                        }
                    }
                }

                // Screenshots folder
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 5

                    Text {
                        text: "Screenshots folder"
                        color: Theme.fgSurfaceVariant
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 38
                            radius: 19
                            color: Theme.surfaceContainerHigh
                            border.width: shotDirInput.activeFocus ? 1.5 : 1
                            border.color: shotDirInput.activeFocus ? Theme.primary : Theme.glassBorder

                            TextInput {
                                id: shotDirInput
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 14
                                verticalAlignment: TextInput.AlignVCenter
                                color: Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                clip: true
                                text: ShellState.screenshotsDir
                                onEditingFinished: {
                                    const v = text.trim();
                                    ShellState.screenshotsDir = v.length > 0 ? v : "~/Pictures/Screenshots";
                                }
                                Keys.onReturnPressed: {
                                    focus = false;
                                    editingFinished();
                                }
                            }
                        }

                        Rectangle {
                            Layout.preferredWidth: 36
                            Layout.preferredHeight: 36
                            radius: 18
                            color: pickShotM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                            scale: pickShotM.pressed ? 0.9 : 1.0
                            Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                            Text { anchors.centerIn: parent; text: "󰉋"; color: Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 15 }
                            MouseArea {
                                id: pickShotM
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: ShellState.pickScreenshotsFolder()
                            }
                        }
                    }
                }

                // Quick capture button
                Rectangle {
                    visible: ShellState.hasGrim
                    Layout.fillWidth: true
                    Layout.preferredHeight: 40
                    radius: 20
                    color: takeShotM.containsMouse ? Theme.primary : Theme.primaryContainer
                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                    RowLayout {
                        anchors.centerIn: parent
                        spacing: 8
                        Text {
                            text: "󰹑"
                            color: takeShotM.containsMouse ? Theme.fgPrimary : Theme.fgPrimaryContainer
                            font.family: Theme.fontMono
                            font.pixelSize: 15
                        }
                        Text {
                            text: "Take screenshot now"
                            color: takeShotM.containsMouse ? Theme.fgPrimary : Theme.fgPrimaryContainer
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }
                    }

                    MouseArea {
                        id: takeShotM
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: ShellState.toggleOverlay("screenshot")
                    }
                }
            }

            // Night Light sub-page
            ColumnLayout {
                visible: qsWin.activePage === "nightlight"
                Layout.fillWidth: true
                spacing: 8

                // Master toggle + live Kelvin readout
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 46
                    radius: 16
                    color: Theme.surfaceContainerHigh

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 12
                        spacing: 8

                        Text {
                            text: "󰖔"
                            color: ShellState.nightLightEnabled ? "#F59E0B" : Theme.fgSurfaceVariant
                            font.family: Theme.fontMono
                            font.pixelSize: 16
                        }
                        Text {
                            Layout.fillWidth: true
                            text: ShellState.nightLightEnabled
                                ? (ShellState.nightLightBackend ? ("Active · " + ShellState.nightLightCurrentKelvin + "K") : "Install gammastep")
                                : "Off"
                            color: (ShellState.nightLightEnabled && !ShellState.nightLightBackend) ? "#EF4444" : Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }
                        Rectangle {
                            Layout.preferredWidth: 44
                            Layout.preferredHeight: 24
                            radius: 12
                            color: ShellState.nightLightEnabled ? Theme.primary : Theme.surfaceContainerHighest
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                x: ShellState.nightLightEnabled ? (parent.width - width - 3) : 3
                                width: 18; height: 18; radius: 9
                                color: ShellState.nightLightEnabled ? Theme.fgPrimary : Theme.fgSurfaceVariant
                                Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: ShellState.nightLightEnabled = !ShellState.nightLightEnabled
                            }
                        }
                    }
                }

                // Live Kelvin & intensity status bar
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 54
                    radius: 16
                    color: Theme.surfaceContainerHigh

                    readonly property real ratio: ShellState.nightLightEnabled
                        ? Math.max(0.0, Math.min(1.0, ShellState.nightLightCurrentIntensity / 100.0))
                        : 0.0

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        anchors.topMargin: 9
                        anchors.bottomMargin: 9
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                text: "6500K"
                                color: Theme.fgSurfaceVariant
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                text: ShellState.nightLightEnabled
                                    ? (ShellState.nightLightCurrentKelvin + "K · " + Math.round(ShellState.nightLightCurrentIntensity) + "%")
                                    : "6500K · 0%"
                                color: ShellState.nightLightEnabled ? "#F59E0B" : Theme.fgSurfaceVariant
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                font.weight: Font.DemiBold
                            }
                            Item { Layout.fillWidth: true }
                            Text {
                                text: "2200K"
                                color: Theme.fgSurfaceVariant
                                font.family: Theme.fontMono
                                font.pixelSize: 10
                            }
                        }

                        Rectangle {
                            id: nlTrack
                            Layout.fillWidth: true
                            Layout.preferredHeight: 8
                            radius: 4
                            color: Theme.surfaceContainerHighest
                            clip: true

                            Rectangle {
                                id: nlFill
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                width: Math.max(parent.parent.parent.ratio > 0.01 ? 8 : 0, nlTrack.width * parent.parent.parent.ratio)
                                radius: 4
                                clip: true
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0.0; color: "#FBBF24" }
                                    GradientStop { position: 1.0; color: "#EA580C" }
                                }
                                Behavior on width { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }

                                // Subtle directional shimmer indicating warming (→) or cooling (←)
                                Rectangle {
                                    id: nlShimmer
                                    visible: ShellState.nightLightEnabled && ShellState.nightLightDirection !== 0 && nlFill.width > 16
                                    width: 28
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    opacity: 0.32
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0.0; color: "transparent" }
                                        GradientStop { position: 0.5; color: "#FFFFFF" }
                                        GradientStop { position: 1.0; color: "transparent" }
                                    }

                                    NumberAnimation on x {
                                        running: nlShimmer.visible && qsWin.isOpen && qsWin.activePage === "nightlight"
                                        loops: Animation.Infinite
                                        from: ShellState.nightLightDirection > 0 ? -nlShimmer.width : nlFill.width
                                        to: ShellState.nightLightDirection > 0 ? nlFill.width : -nlShimmer.width
                                        duration: 1900
                                        easing.type: Easing.InOutSine
                                    }
                                }
                            }
                        }
                    }
                }

                // Editable schedule stops
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Repeater {
                        model: ShellState.nightLightSchedule

                        delegate: Rectangle {
                            id: nlStopRow
                            required property var modelData
                            required property int index
                            Layout.fillWidth: true
                            Layout.preferredHeight: 38
                            radius: 12
                            color: Theme.surfaceContainerHigh

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 8
                                spacing: 6

                                // Editable time (HH:MM)
                                Rectangle {
                                    Layout.preferredWidth: 58
                                    Layout.preferredHeight: 26
                                    radius: 8
                                    color: nlTimeEdit.activeFocus ? Theme.surfaceContainerHighest : Theme.surfaceContainer
                                    border.width: nlTimeEdit.activeFocus ? 1 : 0
                                    border.color: Theme.primary

                                    TextInput {
                                        id: nlTimeEdit
                                        anchors.fill: parent
                                        verticalAlignment: TextInput.AlignVCenter
                                        horizontalAlignment: TextInput.AlignHCenter
                                        text: nlStopRow.modelData.time
                                        color: Theme.fgSurface
                                        font.family: Theme.fontMono
                                        font.pixelSize: 11
                                        font.weight: Font.DemiBold
                                        maximumLength: 5
                                        selectByMouse: true
                                        onEditingFinished: ShellState.updateNightLightStop(nlStopRow.index, text, nlStopRow.modelData.intensity)
                                    }
                                }

                                Text {
                                    text: ShellState.kelvinForIntensity(nlStopRow.modelData.intensity) + "K"
                                    color: Theme.fgSurfaceVariant
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                }

                                Item { Layout.fillWidth: true }

                                // Decrease intensity (-10%)
                                Rectangle {
                                    Layout.preferredWidth: 24; Layout.preferredHeight: 24; radius: 8
                                    color: nlMinusM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainer
                                    Text { anchors.centerIn: parent; text: "−"; color: Theme.fgSurface; font.pixelSize: 12; font.weight: Font.Bold }
                                    MouseArea {
                                        id: nlMinusM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: ShellState.setNightLightStopIntensity(nlStopRow.index, nlStopRow.modelData.intensity - 10)
                                    }
                                }

                                // Editable percentage (0-100%)
                                Rectangle {
                                    Layout.preferredWidth: 50
                                    Layout.preferredHeight: 26
                                    radius: 8
                                    color: nlPctEdit.activeFocus ? Theme.surfaceContainerHighest : Theme.surfaceContainer
                                    border.width: nlPctEdit.activeFocus ? 1 : 0
                                    border.color: Theme.primary

                                    Row {
                                        anchors.centerIn: parent
                                        spacing: 1
                                        TextInput {
                                            id: nlPctEdit
                                            width: 26
                                            horizontalAlignment: TextInput.AlignRight
                                            text: String(nlStopRow.modelData.intensity)
                                            color: "#F59E0B"
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                            font.weight: Font.DemiBold
                                            maximumLength: 3
                                            selectByMouse: true
                                            validator: IntValidator { bottom: 0; top: 100 }
                                            onEditingFinished: ShellState.updateNightLightStop(nlStopRow.index, nlStopRow.modelData.time, parseInt(text, 10))
                                        }
                                        Text {
                                            text: "%"
                                            color: Theme.fgSurfaceVariant
                                            font.family: Theme.fontMono
                                            font.pixelSize: 11
                                        }
                                    }
                                }

                                // Increase intensity (+10%)
                                Rectangle {
                                    Layout.preferredWidth: 24; Layout.preferredHeight: 24; radius: 8
                                    color: nlPlusM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainer
                                    Text { anchors.centerIn: parent; text: "+"; color: Theme.fgSurface; font.pixelSize: 12; font.weight: Font.Bold }
                                    MouseArea {
                                        id: nlPlusM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: ShellState.setNightLightStopIntensity(nlStopRow.index, nlStopRow.modelData.intensity + 10)
                                    }
                                }

                                // Remove stop
                                Rectangle {
                                    visible: ShellState.nightLightSchedule.length > 1
                                    Layout.preferredWidth: 24; Layout.preferredHeight: 24; radius: 8
                                    color: nlDelM.containsMouse ? Theme.alpha("#EF4444", 0.25) : "transparent"
                                    Text { anchors.centerIn: parent; text: "󰅖"; color: nlDelM.containsMouse ? "#EF4444" : Theme.fgSurfaceVariant; font.family: Theme.fontMono; font.pixelSize: 11 }
                                    MouseArea {
                                        id: nlDelM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: ShellState.removeNightLightStop(nlStopRow.index)
                                    }
                                }
                            }
                        }
                    }

                    // Simple "+ Add schedule" button
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 34
                        Layout.topMargin: 4
                        radius: 12
                        color: nlAddM.containsMouse ? Theme.primaryContainer : Theme.surfaceContainerHigh
                        Behavior on color { ColorAnimation { duration: Motion.fast } }

                        Text {
                            anchors.centerIn: parent
                            text: "+ Add schedule"
                            color: nlAddM.containsMouse ? Theme.fgPrimaryContainer : Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            font.weight: Font.Medium
                        }

                        MouseArea {
                            id: nlAddM
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ShellState.addNightLightStop("21:00", 50)
                        }
                    }
                }
            }
        }
    }

    // Floating tooltip pill rendered outside `card` so it is never clipped by `card`'s bounds
    Rectangle {
        id: floatingTooltip
        readonly property bool shown: qsWin.isOpen && qsWin.activeTooltipTarget !== null && qsWin.activeTooltipText.length > 0
        readonly property real targetW: floatingTipTxt.implicitWidth + 14
        readonly property real targetX: Math.max(8, Math.min(qsWin.width - targetW - 8, Math.round(qsWin.activeTooltipX - targetW / 2)))
        property real slideOffset: shown ? 0 : -5

        visible: opacity > 0.01
        opacity: shown ? 1.0 : 0.0
        scale: shown ? 1.0 : 0.86
        transformOrigin: Item.Top
        z: 200
        height: 22
        width: targetW
        x: targetX
        y: Math.round(qsWin.activeTooltipY + slideOffset)
        radius: 8
        color: Theme.surfaceContainerHighest
        border.width: 1
        border.color: Theme.glassBorder
        clip: true

        Behavior on opacity { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
        Behavior on scale { SpringAnimation { spring: Motion.popSpring; damping: Motion.popDamping; epsilon: 0.005 } }
        Behavior on slideOffset { SpringAnimation { spring: Motion.popSpring; damping: Motion.popDamping; epsilon: 0.2 } }
        Behavior on x { enabled: qsWin.tooltipSlideEnabled; SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping; epsilon: 0.5 } }
        Behavior on width { enabled: qsWin.tooltipSlideEnabled; SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping; epsilon: 0.5 } }

        Text {
            id: floatingTipTxt
            anchors.centerIn: parent
            text: qsWin.displayedTooltipText
            color: Theme.fgSurface
            font.family: Theme.fontSans
            font.pixelSize: 10
            font.weight: Font.Medium
        }
    }
}
