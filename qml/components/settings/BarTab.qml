import QtQuick
import QtQuick.Layouts
import ".."
import "../../theme"

ColumnLayout {
    id: root
    spacing: 16

    readonly property var cfg: Core.config || ({})
    readonly property var topBarLeft: cfg.topBarLeft || ["clock"]
    readonly property var topBarCenter: cfg.topBarCenter || ["workspaces"]
    readonly property var topBarRight: cfg.topBarRight || ["media", "tray", "keyboard", "notifications", "status"]

    readonly property var builtInBarMeta: ({
        clock: { label: "Clock & Date", desc: "Time, date, and calendar toggle" },
        pss: { label: "Memory (PSS)", desc: "Shell memory footprint badge" },
        workspaces: { label: "Workspaces", desc: "Workspace dots, active apps, scratchpads" },
        media: { label: "Media pill", desc: "Active player controls and visualizer" },
        tray: { label: "System tray", desc: "StatusNotifier app icons" },
        keyboard: { label: "Keyboard layout", desc: "Shown when multiple layouts are active" },
        notifications: { label: "Notifications", desc: "Bell icon, unread badge, and DND state" },
        status: { label: "Status cluster", desc: "Audio, network, Bluetooth, and battery" }
    })

    readonly property var pluginBarEntries: {
        const out = [];
        const items = (Core.plugins && Core.plugins.items) ? Core.plugins.items : null;
        if (!items) return out;
        for (const pid in items) {
            const rec = items[pid];
            if (!rec || rec.status !== "ok" || !rec.barSlots) continue;
            for (let i = 0; i < rec.barSlots.length; i++) {
                const slot = rec.barSlots[i];
                const fullId = "plugin:" + pid + ":" + String(slot.id || "");
                out.push({
                    id: fullId,
                    label: String(slot.name || slot.id || pid),
                    desc: String(rec.name || pid) + " plugin"
                });
            }
        }
        out.sort((a, b) => a.label.localeCompare(b.label));
        return out;
    }

    readonly property var topBarMeta: {
        const m = Object.assign({}, builtInBarMeta);
        for (let i = 0; i < pluginBarEntries.length; i++) {
            const e = pluginBarEntries[i];
            m[e.id] = { label: e.label, desc: e.desc };
        }
        return m;
    }

    function barSectionList(sectionId) {
        if (sectionId === "left") return topBarLeft.slice();
        if (sectionId === "center") return topBarCenter.slice();
        return topBarRight.slice();
    }

    function commitBarSections(left, center, right) {
        Core.dispatch("config.set", {
            topBarLeft: left,
            topBarCenter: center,
            topBarRight: right
        });
    }

    function moveBarItem(itemId, fromSection, toSection) {
        if (fromSection === toSection) return;
        const left = topBarLeft.filter(id => id !== itemId);
        const center = topBarCenter.filter(id => id !== itemId);
        const right = topBarRight.filter(id => id !== itemId);
        if (toSection === "left") left.push(itemId);
        else if (toSection === "center") center.push(itemId);
        else right.push(itemId);
        commitBarSections(left, center, right);
    }

    function reorderBarItem(sectionId, index, delta) {
        const left = topBarLeft.slice();
        const center = topBarCenter.slice();
        const right = topBarRight.slice();
        const target = sectionId === "left" ? left : (sectionId === "center" ? center : right);
        const nextIdx = index + delta;
        if (nextIdx < 0 || nextIdx >= target.length) return;
        const tmp = target[index];
        target[index] = target[nextIdx];
        target[nextIdx] = tmp;
        commitBarSections(left, center, right);
    }

    readonly property var allTopBarIds: {
        const out = ["clock", "pss", "workspaces", "media", "tray", "keyboard", "notifications", "status"];
        for (let i = 0; i < pluginBarEntries.length; i++) {
            out.push(pluginBarEntries[i].id);
        }
        return out;
    }
    readonly property var hiddenTopBarItems: {
        const used = {};
        for (const id of topBarLeft) used[id] = true;
        for (const id of topBarCenter) used[id] = true;
        for (const id of topBarRight) used[id] = true;
        return allTopBarIds.filter(id => !used[id]);
    }

    function addBarItem(itemId, toSection) {
        const left = topBarLeft.filter(id => id !== itemId);
        const center = topBarCenter.filter(id => id !== itemId);
        const right = topBarRight.filter(id => id !== itemId);
        if (toSection === "left") left.push(itemId);
        else if (toSection === "center") center.push(itemId);
        else right.push(itemId);
        commitBarSections(left, center, right);
    }

    function removeBarItem(itemId) {
        const left = topBarLeft.filter(id => id !== itemId);
        const center = topBarCenter.filter(id => id !== itemId);
        const right = topBarRight.filter(id => id !== itemId);
        commitBarSections(left, center, right);
    }

    function resetBarLayout() {
        commitBarSections(
            ["clock"],
            ["workspaces"],
            ["media", "tray", "keyboard", "notifications", "status"]
        );
    }

    component SettingCard: Rectangle {
        default property alias body: col.data
        Layout.fillWidth: true
        radius: 18
        color: Theme.surfaceContainerLow
        border.width: 1
        border.color: Theme.alpha(Theme.outlineVariant, 0.35)
        implicitHeight: col.implicitHeight + 28
        clip: true
        Behavior on implicitHeight { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        ColumnLayout {
            id: col
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 14
            spacing: 12
        }
    }

    ColumnLayout {
        spacing: 2
        Text {
            text: "Top Bar"
            color: Theme.fgSurface
            font.family: Theme.fontSans
            font.pixelSize: 22
            font.weight: Font.DemiBold
        }
        Text {
            text: "Top bar layout, geometry, surface style, and per-module options"
            color: Theme.fgSurfaceVariant
            font.family: Theme.fontSans
            font.pixelSize: 12
        }
    }

    SettingCard {
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1
                Text {
                    Layout.fillWidth: true
                    text: "Top bar layout"
                    color: Theme.fgSurface
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
                Text {
                    Layout.fillWidth: true
                    text: "Add, remove, reorder, and align items to the left, center, or right"
                    color: Theme.fgSurfaceVariant
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                }
            }
            Rectangle {
                Layout.preferredHeight: 28
                Layout.preferredWidth: resetTxt.implicitWidth + 20
                radius: 14
                color: resetM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                Behavior on color { ColorAnimation { duration: Motion.fast } }
                Text {
                    id: resetTxt
                    anchors.centerIn: parent
                    text: "Reset"
                    color: Theme.fgSurfaceVariant
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    font.weight: Font.Medium
                }
                MouseArea {
                    id: resetM
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.resetBarLayout()
                }
            }
        }

        Item {
            id: barLayoutCanvas
            Layout.fillWidth: true
            implicitHeight: layoutData.totalHeight
            property bool ready: false
            property string lastMovedId: ""

            Timer {
                id: movedZTimer
                interval: 480
                repeat: false
                onTriggered: barLayoutCanvas.lastMovedId = ""
            }

            function markMoved(id) {
                lastMovedId = id;
                movedZTimer.restart();
            }

            Component.onCompleted: Qt.callLater(function() { barLayoutCanvas.ready = true; })

            readonly property int rowH: 46
            readonly property int rowGap: 6
            readonly property int secGap: 10
            readonly property int headerH: 30
            readonly property int emptyH: 22

            readonly property var layoutData: {
                let y = 0;
                const headers = {};
                const empties = {};
                const items = {};
                const secs = [
                    { id: "left", list: root.topBarLeft },
                    { id: "center", list: root.topBarCenter },
                    { id: "right", list: root.topBarRight }
                ];

                for (let s = 0; s < secs.length; s++) {
                    if (s > 0) y += secGap;
                    const secId = secs[s].id;
                    const list = secs[s].list;
                    headers[secId] = { y: y, count: list.length };
                    y += headerH;
                    if (list.length === 0) {
                        empties[secId] = y;
                        y += emptyH;
                    } else {
                        empties[secId] = y;
                        for (let i = 0; i < list.length; i++) {
                            const id = String(list[i]);
                            items[id] = { y: y, section: secId, index: i, count: list.length };
                            y += rowH + (i < list.length - 1 ? rowGap : 0);
                        }
                    }
                }

                const hidden = root.hiddenTopBarItems;
                if (hidden.length > 0) {
                    y += secGap;
                    headers["add"] = { y: y, count: hidden.length, visible: true };
                    y += headerH;
                    for (let i = 0; i < hidden.length; i++) {
                        const id = String(hidden[i]);
                        items[id] = { y: y, section: "add", index: i, count: hidden.length };
                        y += rowH + (i < hidden.length - 1 ? rowGap : 0);
                    }
                } else {
                    headers["add"] = { y: y, count: 0, visible: false };
                }

                return {
                    headers: headers,
                    empties: empties,
                    items: items,
                    totalHeight: y
                };
            }

            // Sliding section headers: Left, Center, Right, Add items
            Repeater {
                model: [
                    { id: "left", label: "LEFT", isAdd: false },
                    { id: "center", label: "CENTER", isAdd: false },
                    { id: "right", label: "RIGHT", isAdd: false },
                    { id: "add", label: "ADD ITEMS", isAdd: true }
                ]

                delegate: Column {
                    id: secHdr
                    required property var modelData
                    readonly property var info: barLayoutCanvas.layoutData.headers[modelData.id] || { y: 0, count: 0, visible: true }
                    readonly property bool shown: modelData.isAdd ? Boolean(info.visible) : true

                    width: barLayoutCanvas.width
                    y: info.y
                    spacing: 8
                    opacity: shown ? 1.0 : 0.0
                    visible: opacity > 0.01

                    Behavior on y {
                        enabled: barLayoutCanvas.ready
                        SpringAnimation {
                            spring: Motion.morphSpring
                            damping: Motion.morphDamping
                            epsilon: 0.5
                        }
                    }
                    Behavior on opacity {
                        NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic }
                    }

                    Rectangle {
                        width: parent.width
                        height: 1
                        color: Theme.alpha(Theme.outlineVariant, 0.28)
                    }

                    Row {
                        spacing: 6
                        Text {
                            text: secHdr.modelData.label
                            color: secHdr.modelData.isAdd ? Theme.fgSurfaceVariant : Theme.primary
                            font.family: Theme.fontSans
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            font.letterSpacing: 0.6
                        }
                        Text {
                            text: "(" + secHdr.info.count + ")"
                            color: Theme.fgSurfaceVariant
                            font.family: Theme.fontSans
                            font.pixelSize: 10
                        }
                    }
                }
            }

            // Empty section hints (fade/slide cleanly)
            Repeater {
                model: ["left", "center", "right"]

                delegate: Text {
                    required property string modelData
                    readonly property var hdr: barLayoutCanvas.layoutData.headers[modelData] || { count: 0 }
                    readonly property bool empty: hdr.count === 0
                    x: 4
                    y: (barLayoutCanvas.layoutData.empties[modelData] || 0) + 2
                    text: "No items in this section"
                    color: Theme.alpha(Theme.fgSurfaceVariant, 0.65)
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    font.italic: true
                    opacity: empty ? 1.0 : 0.0
                    visible: opacity > 0.01

                    Behavior on y {
                        enabled: barLayoutCanvas.ready
                        SpringAnimation {
                            spring: Motion.morphSpring
                            damping: Motion.morphDamping
                            epsilon: 0.5
                        }
                    }
                    Behavior on opacity {
                        NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic }
                    }
                }
            }

            // Persistent spring-sliding rows for all 8 top bar items
            Repeater {
                model: root.allTopBarIds

                delegate: Rectangle {
                    id: barItemRow
                    required property string modelData
                    readonly property var meta: root.topBarMeta[modelData] || { label: modelData, desc: "" }
                    readonly property var slot: barLayoutCanvas.layoutData.items[modelData] || { y: 0, section: "add", index: 0, count: 1 }
                    readonly property bool isHidden: slot.section === "add"
                    readonly property bool canUp: !isHidden && slot.index > 0
                    readonly property bool canDown: !isHidden && slot.index < slot.count - 1
                    readonly property bool isMoved: barLayoutCanvas.lastMovedId === modelData

                    width: barLayoutCanvas.width
                    height: barLayoutCanvas.rowH
                    y: slot.y
                    z: isMoved ? 10 : 1
                    radius: 12
                    color: isMoved
                        ? Theme.surfaceContainerHighest
                        : Theme.surfaceContainerHigh
                    opacity: isHidden ? 0.85 : 1.0
                    scale: isMoved ? 1.012 : 1.0

                    Behavior on y {
                        enabled: barLayoutCanvas.ready
                        SpringAnimation {
                            spring: Motion.morphSpring
                            damping: Motion.morphDamping
                            epsilon: 0.5
                        }
                    }
                    Behavior on scale {
                        SpringAnimation {
                            spring: Motion.popSpring
                            damping: Motion.popDamping
                            epsilon: 0.005
                        }
                    }
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 8
                        spacing: 8

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Text {
                                text: barItemRow.meta.label
                                color: Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                            Text {
                                text: barItemRow.meta.desc
                                color: Theme.fgSurfaceVariant
                                font.family: Theme.fontSans
                                font.pixelSize: 10
                                elide: Text.ElideRight
                                Layout.fillWidth: true
                            }
                        }

                        // Crossfading right-side control slot (active vs hidden)
                        Item {
                            Layout.preferredHeight: 26
                            Layout.preferredWidth: barItemRow.isHidden ? addControls.implicitWidth : activeControls.implicitWidth
                            Behavior on Layout.preferredWidth { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }

                            // Active controls (L/C/R + up/down + remove)
                            RowLayout {
                                id: activeControls
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 6
                                visible: opacity > 0.01
                                opacity: barItemRow.isHidden ? 0.0 : 1.0
                                enabled: !barItemRow.isHidden
                                Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }

                            Rectangle {
                                Layout.preferredHeight: 26
                                Layout.preferredWidth: alignRow.implicitWidth + 4
                                radius: 13
                                color: Theme.surfaceContainerLow

                                RowLayout {
                                    id: alignRow
                                    anchors.centerIn: parent
                                    spacing: 2

                                    Repeater {
                                        model: [
                                            { id: "left", label: "L" },
                                            { id: "center", label: "C" },
                                            { id: "right", label: "R" }
                                        ]

                                        delegate: Rectangle {
                                            required property var modelData
                                            readonly property bool sel: barItemRow.slot.section === modelData.id
                                            Layout.preferredWidth: 24
                                            Layout.preferredHeight: 22
                                            radius: 11
                                            color: sel
                                                ? Theme.primaryContainer
                                                : (segM.containsMouse ? Theme.alpha(Theme.fgSurface, 0.08) : Theme.alpha(Theme.fgSurface, 0.0))
                                            Behavior on color { ColorAnimation { duration: Motion.fast } }

                                            Text {
                                                anchors.centerIn: parent
                                                text: modelData.label
                                                color: sel ? Theme.fgPrimaryContainer : Theme.fgSurfaceVariant
                                                font.family: Theme.fontSans
                                                font.pixelSize: 10
                                                font.weight: sel ? Font.Bold : Font.Medium
                                            }

                                            MouseArea {
                                                id: segM
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    if (!sel) {
                                                        barLayoutCanvas.markMoved(barItemRow.modelData);
                                                        root.moveBarItem(barItemRow.modelData, barItemRow.slot.section, modelData.id);
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                Layout.preferredWidth: 24
                                Layout.preferredHeight: 24
                                radius: 12
                                color: barItemRow.canUp && upM.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                                opacity: barItemRow.canUp ? 1.0 : 0.3

                                Text {
                                    anchors.centerIn: parent
                                    text: "↑"
                                    color: Theme.fgSurface
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                }

                                MouseArea {
                                    id: upM
                                    anchors.fill: parent
                                    enabled: barItemRow.canUp
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        barLayoutCanvas.markMoved(barItemRow.modelData);
                                        root.reorderBarItem(barItemRow.slot.section, barItemRow.slot.index, -1);
                                    }
                                }
                            }

                            Rectangle {
                                Layout.preferredWidth: 24
                                Layout.preferredHeight: 24
                                radius: 12
                                color: barItemRow.canDown && dnM.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                                opacity: barItemRow.canDown ? 1.0 : 0.3

                                Text {
                                    anchors.centerIn: parent
                                    text: "↓"
                                    color: Theme.fgSurface
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                }

                                MouseArea {
                                    id: dnM
                                    anchors.fill: parent
                                    enabled: barItemRow.canDown
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        barLayoutCanvas.markMoved(barItemRow.modelData);
                                        root.reorderBarItem(barItemRow.slot.section, barItemRow.slot.index, 1);
                                    }
                                }
                            }

                            Rectangle {
                                Layout.preferredWidth: 24
                                Layout.preferredHeight: 24
                                radius: 12
                                color: rmBarM.containsMouse ? Theme.alpha(Theme.error, 0.18) : Theme.alpha(Theme.error, 0.0)
                                Behavior on color { ColorAnimation { duration: Motion.fast } }

                                VectorIcon {
                                    anchors.centerIn: parent
                                    name: "close"
                                    iconSize: 10
                                    color: rmBarM.containsMouse ? Theme.error : Theme.fgSurfaceVariant
                                }

                                MouseArea {
                                    id: rmBarM
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        barLayoutCanvas.markMoved(barItemRow.modelData);
                                        root.removeBarItem(barItemRow.modelData);
                                    }
                                }
                            }
                        }

                            // Hidden controls (+ L / + C / + R)
                            RowLayout {
                                id: addControls
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 4
                                visible: opacity > 0.01
                                opacity: barItemRow.isHidden ? 1.0 : 0.0
                                enabled: barItemRow.isHidden
                                Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }

                                Repeater {
                                    model: [
                                        { id: "left", label: "+ L" },
                                        { id: "center", label: "+ C" },
                                        { id: "right", label: "+ R" }
                                    ]

                                    delegate: Rectangle {
                                        required property var modelData
                                        Layout.preferredHeight: 24
                                        Layout.preferredWidth: addTxt.implicitWidth + 14
                                        radius: 12
                                        color: Theme.surfaceContainerLow

                                        Rectangle {
                                            anchors.fill: parent
                                            radius: parent.radius
                                            color: Theme.primaryContainer
                                            opacity: addM.containsMouse ? 1.0 : 0.0
                                            Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
                                        }

                                        Text {
                                            id: addTxt
                                            anchors.centerIn: parent
                                            text: modelData.label
                                            color: addM.containsMouse ? Theme.fgPrimaryContainer : Theme.fgSurfaceVariant
                                            font.family: Theme.fontSans
                                            font.pixelSize: 10
                                            font.weight: Font.DemiBold
                                        }

                                        MouseArea {
                                            id: addM
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                barLayoutCanvas.markMoved(barItemRow.modelData);
                                                root.addBarItem(barItemRow.modelData, modelData.id);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }


    // ── Bar Geometry & Surface ───────────────────────────────────────────
    property string expandedModule: "clock"

    component BarToggle: Rectangle {
        id: bt
        property bool checked: false
        signal toggled()
        Layout.preferredWidth: 44
        Layout.preferredHeight: 24
        radius: 12
        color: checked ? Theme.primary : Theme.surfaceContainerHighest
        border.width: checked ? 0 : 1
        border.color: Theme.outline
        Behavior on color { ColorAnimation { duration: 150 } }
        Rectangle {
            width: bt.checked ? 18 : 14
            height: width
            radius: width / 2
            y: (parent.height - height) / 2
            x: bt.checked ? parent.width - width - 3 : 5
            color: bt.checked ? Theme.fgPrimary : Theme.outline
            Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: bt.toggled()
        }
    }

    component ResetBtn: Rectangle {
        id: rb
        property bool shown: false
        signal clicked()
        opacity: shown ? 1.0 : 0.0
        enabled: shown
        Layout.preferredWidth: 22
        Layout.preferredHeight: 22
        radius: 11
        color: (shown && rbM.containsMouse) ? Theme.alpha(Theme.primary, 0.16) : Theme.alpha(Theme.primary, 0.0)
        Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: 120 } }
        VectorIcon {
            anchors.centerIn: parent
            name: "refresh"
            iconSize: 12
            color: rbM.containsMouse ? Theme.primary : Theme.fgSurfaceVariant
        }
        MouseArea {
            id: rbM
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: rb.shown ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: if (rb.shown) rb.clicked()
        }
    }

    component BarToggleRow: RowLayout {
        id: btr
        property string label: ""
        property string desc: ""
        property bool checked: false
        property bool isModified: false
        signal toggled()
        signal resetRequested()
        Layout.fillWidth: true
        spacing: 10
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1
            Text { text: btr.label; color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.Medium; Layout.fillWidth: true }
            Text { visible: btr.desc.length > 0; text: btr.desc; color: Theme.fgSurfaceVariant; font.family: Theme.fontSans; font.pixelSize: 11; wrapMode: Text.WordWrap; Layout.fillWidth: true }
        }
        ResetBtn {
            shown: btr.isModified
            onClicked: btr.resetRequested()
        }
        BarToggle {
            checked: btr.checked
            onToggled: btr.toggled()
        }
    }

    component BarSliderRow: ColumnLayout {
        id: bsr
        property string label: ""
        property string valueText: ""
        property real from: 0
        property real to: 100
        property real stepSize: 1
        property real value: 0
        property bool isModified: false
        property bool commitOnRelease: false
        property real _pendingValue: 0
        property bool _hasPending: false
        signal valueEdited(real val)
        signal resetRequested()
        Layout.fillWidth: true
        spacing: 2
        Timer {
            id: commitTimer
            interval: 60
            repeat: false
            onTriggered: {
                if (bsr._hasPending) {
                    bsr._hasPending = false;
                    bsr.valueEdited(bsr._pendingValue);
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Text { text: bsr.label; color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.Medium }
            Item { Layout.fillWidth: true }
            ResetBtn {
                shown: bsr.isModified
                onClicked: {
                    commitTimer.stop();
                    bsr._hasPending = false;
                    bsr.resetRequested();
                    bsrSlider.value = Qt.binding(function() { return bsr.value; });
                }
            }
            Text {
                text: bsr._hasPending
                    ? (bsr.valueText.endsWith("%") ? (Math.round(bsr._pendingValue) + "%") : (Math.round(bsr._pendingValue) + " px"))
                    : bsr.valueText
                color: Theme.primary
                font.family: Theme.fontMono
                font.pixelSize: 11
                font.weight: Font.DemiBold
            }
        }
        M3ESlider {
            id: bsrSlider
            from: bsr.from
            to: bsr.to
            stepSize: bsr.stepSize
            value: bsr.value
            onMoved: {
                bsr._pendingValue = value;
                bsr._hasPending = true;
                if (!bsr.commitOnRelease) {
                    commitTimer.restart();
                }
            }
            onDragFinished: {
                commitTimer.stop();
                if (bsr._hasPending) {
                    bsr._hasPending = false;
                    bsr.valueEdited(bsr._pendingValue);
                }
            }
        }
    }

    component BarChoiceRow: RowLayout {
        id: bcr
        property string label: ""
        property string current: ""
        property var options: []
        property bool isModified: false
        signal picked(string id)
        signal resetRequested()
        Layout.fillWidth: true
        spacing: 8
        Text {
            Layout.fillWidth: true
            text: bcr.label
            color: Theme.fgSurface
            font.family: Theme.fontSans
            font.pixelSize: 12
            font.weight: Font.Medium
        }
        ResetBtn {
            shown: bcr.isModified
            onClicked: bcr.resetRequested()
        }
        RowLayout {
            spacing: 4
            Repeater {
                model: bcr.options
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool sel: bcr.current === String(modelData.id)
                    Layout.preferredHeight: 26
                    Layout.preferredWidth: chTxt.implicitWidth + 18
                    radius: 13
                    color: sel ? Theme.primaryContainer : Theme.surfaceContainerHigh
                    border.width: sel ? 0 : 1
                    border.color: Theme.alpha(Theme.outlineVariant, 0.45)
                    Text {
                        id: chTxt
                        anchors.centerIn: parent
                        text: String(modelData.label)
                        color: parent.sel ? Theme.fgPrimaryContainer : Theme.fgSurfaceVariant
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: parent.sel ? Font.DemiBold : Font.Medium
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: bcr.picked(String(modelData.id))
                    }
                }
            }
        }
    }

    SettingCard {
        Text {
            text: "Bar Geometry & Surface"
            color: Theme.fgSurface
            font.family: Theme.fontSans
            font.pixelSize: 14
            font.weight: Font.DemiBold
        }

        BarChoiceRow {
            label: "Position"
            current: String(root.cfg.barPosition || "top")
            isModified: current !== "top"
            options: [{ id: "top", label: "Top" }, { id: "bottom", label: "Bottom" }]
            onPicked: id => Core.dispatch("config.set", { barPosition: id })
            onResetRequested: Core.dispatch("config.set", { barPosition: "top" })
        }

        BarChoiceRow {
            label: "Background"
            current: String(root.cfg.barBgStyle || "gradient")
            isModified: current !== "gradient"
            options: [
                { id: "gradient", label: "Gradient" },
                { id: "solid", label: "Solid" },
                { id: "floating", label: "Floating" },
                { id: "transparent", label: "None" }
            ]
            onPicked: id => Core.dispatch("config.set", { barBgStyle: id })
            onResetRequested: Core.dispatch("config.set", { barBgStyle: "gradient" })
        }

        BarSliderRow {
            label: "Bar height"
            from: 26; to: 56; stepSize: 1
            commitOnRelease: true
            value: root.cfg.barHeight !== undefined ? Number(root.cfg.barHeight) : 34
            isModified: Math.round(value) !== 34
            valueText: Math.round(value) + " px"
            onValueEdited: v => Core.dispatch("config.set", { barHeight: Math.round(v) })
            onResetRequested: Core.dispatch("config.set", { barHeight: 34 })
        }

        BarSliderRow {
            label: "Horizontal edge margin"
            from: 0; to: 48; stepSize: 1
            value: root.cfg.barEdgeMargin !== undefined ? Number(root.cfg.barEdgeMargin) : 14
            isModified: Math.round(value) !== 14
            valueText: Math.round(value) + " px"
            onValueEdited: v => Core.dispatch("config.set", { barEdgeMargin: Math.round(v) })
            onResetRequested: Core.dispatch("config.set", { barEdgeMargin: 14 })
        }

        BarSliderRow {
            label: "Spacing between pills"
            from: 0; to: 24; stepSize: 1
            value: root.cfg.barSectionSpacing !== undefined ? Number(root.cfg.barSectionSpacing) : 8
            isModified: Math.round(value) !== 8
            valueText: Math.round(value) + " px"
            onValueEdited: v => Core.dispatch("config.set", { barSectionSpacing: Math.round(v) })
            onResetRequested: Core.dispatch("config.set", { barSectionSpacing: 8 })
        }

        BarSliderRow {
            label: "Background opacity"
            from: 0; to: 100; stepSize: 5
            value: Math.round((root.cfg.barBgOpacity !== undefined ? Number(root.cfg.barBgOpacity) : 0.80) * 100)
            isModified: Math.round(value) !== 80
            valueText: Math.round(value) + "%"
            onValueEdited: v => Core.dispatch("config.set", { barBgOpacity: v / 100.0 })
            onResetRequested: Core.dispatch("config.set", { barBgOpacity: 0.80 })
        }

        BarSliderRow {
            label: "Pill opacity"
            from: 0; to: 100; stepSize: 5
            value: Math.round((root.cfg.barPillOpacity !== undefined ? Number(root.cfg.barPillOpacity) : 1.0) * 100)
            isModified: Math.round(value) !== 100
            valueText: Math.round(value) + "%"
            onValueEdited: v => Core.dispatch("config.set", { barPillOpacity: v / 100.0 })
            onResetRequested: Core.dispatch("config.set", { barPillOpacity: 1.0 })
        }

        BarSliderRow {
            label: "Pill corner radius"
            from: 0; to: 24; stepSize: 1
            value: (root.cfg.barPillRadius !== undefined && Number(root.cfg.barPillRadius) >= 0) ? Number(root.cfg.barPillRadius) : 18
            isModified: root.cfg.barPillRadius !== undefined && Number(root.cfg.barPillRadius) >= 0
            valueText: isModified ? (Math.round(value) + " px") : "Auto"
            onValueEdited: v => Core.dispatch("config.set", { barPillRadius: Math.round(v) })
            onResetRequested: Core.dispatch("config.set", { barPillRadius: -1 })
        }

        BarSliderRow {
            label: "Pill border width"
            from: 0; to: 6; stepSize: 1
            value: root.cfg.barPillBorderWidth !== undefined ? Number(root.cfg.barPillBorderWidth) : 1
            isModified: Math.round(value) !== 1
            valueText: Math.round(value) === 0 ? "Off" : (Math.round(value) + " px")
            onValueEdited: v => Core.dispatch("config.set", { barPillBorderWidth: Math.round(v) })
            onResetRequested: Core.dispatch("config.set", { barPillBorderWidth: 1 })
        }

        BarChoiceRow {
            label: "Pill style"
            current: String(root.cfg.barPillSurfaceMode || "default")
            isModified: current !== "default"
            options: [
                { id: "default", label: "Default" },
                { id: "filled", label: "All filled" },
                { id: "border", label: "Border only" }
            ]
            onPicked: id => Core.dispatch("config.set", { barPillSurfaceMode: id })
            onResetRequested: Core.dispatch("config.set", { barPillSurfaceMode: "default" })
        }
    }

    component PillOverrideBlock: ColumnLayout {
        id: pob
        property string pillId: ""
        property string heading: "Pill style override"
        readonly property var overridesMap: (root.cfg.barPillOverrides && typeof root.cfg.barPillOverrides === "object") ? root.cfg.barPillOverrides : ({})
        readonly property var cur: (overridesMap && overridesMap[pillId]) ? overridesMap[pillId] : ({})
        readonly property string curSurface: cur.surface ? String(cur.surface) : ""
        readonly property int curBorderWidth: (cur.border_width !== undefined) ? Number(cur.border_width) : -1
        readonly property string curBgTone: cur.bg_tone ? String(cur.bg_tone) : ""

        function setField(patch) {
            const payload = Object.assign({ id: pob.pillId }, patch);
            Core.dispatch("config.set", { barPillOverrideSet: payload });
        }

        Layout.fillWidth: true
        spacing: 8

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            Layout.topMargin: 4
            color: Theme.alpha(Theme.outlineVariant, 0.35)
        }

        Text {
            text: pob.heading
            color: Theme.fgSurfaceVariant
            font.family: Theme.fontSans
            font.pixelSize: 11
            font.weight: Font.DemiBold
        }

        BarChoiceRow {
            label: "Surface"
            current: pob.curSurface
            isModified: current !== ""
            options: [
                { id: "", label: "Default" },
                { id: "none", label: "None" },
                { id: "filled", label: "Filled" },
                { id: "border", label: "Border" }
            ]
            onPicked: id => pob.setField({ surface: id })
            onResetRequested: pob.setField({ surface: "" })
        }

        BarSliderRow {
            label: "Border width override"
            from: -1; to: 6; stepSize: 1
            value: pob.curBorderWidth
            isModified: Math.round(value) !== -1
            valueText: Math.round(value) < 0 ? "Default" : (Math.round(value) === 0 ? "Off" : (Math.round(value) + " px"))
            onValueEdited: v => pob.setField({ borderWidth: Math.round(v) })
            onResetRequested: pob.setField({ borderWidth: -1 })
        }

        BarChoiceRow {
            label: "Color tone"
            current: pob.curBgTone
            isModified: current !== ""
            options: [
                { id: "", label: "Default" },
                { id: "surface", label: "Surface" },
                { id: "primary", label: "Primary" },
                { id: "primaryContainer", label: "P.Cont" },
                { id: "secondary", label: "Sec" },
                { id: "tertiary", label: "Tert" }
            ]
            onPicked: id => pob.setField({ bgTone: id })
            onResetRequested: pob.setField({ bgTone: "" })
        }
    }

    // ── Per-Module Customization (Collapsible) ───────────────────────────
    SettingCard {
        Text {
            text: "Module Customization"
            color: Theme.fgSurface
            font.family: Theme.fontSans
            font.pixelSize: 14
            font.weight: Font.DemiBold
        }

        // Section selector chips
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: [
                    { id: "clock", label: "Clock" },
                    { id: "workspaces", label: "Workspaces" },
                    { id: "media", label: "Media" },
                    { id: "status", label: "Status" },
                    { id: "other", label: "Tray / Bell / KB" }
                ]
                delegate: Rectangle {
                    required property var modelData
                    readonly property bool active: root.expandedModule === String(modelData.id)
                    Layout.preferredHeight: 28
                    Layout.preferredWidth: modChipTxt.implicitWidth + 20
                    radius: 14
                    color: active ? Theme.primary : Theme.surfaceContainerHigh
                    Text {
                        id: modChipTxt
                        anchors.centerIn: parent
                        text: String(modelData.label)
                        color: parent.active ? Theme.fgPrimary : Theme.fgSurfaceVariant
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: parent.active ? Font.DemiBold : Font.Medium
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.expandedModule = String(modelData.id)
                    }
                }
            }
        }

        // Clock options
        ColumnLayout {
            visible: root.expandedModule === "clock"
            Layout.fillWidth: true
            spacing: 10
            BarToggleRow {
                label: "24-hour clock"
                desc: "Show 18:30 instead of 6:30 PM"
                checked: Boolean(root.cfg.use24hClock)
                isModified: checked !== false
                onToggled: Core.dispatch("config.set", { use24hClock: !checked })
                onResetRequested: Core.dispatch("config.set", { use24hClock: false })
            }
            BarToggleRow {
                label: "Show seconds"
                desc: "Display live seconds (e.g. 16:08:42)"
                checked: Boolean(root.cfg.clockShowSeconds)
                isModified: checked !== false
                onToggled: Core.dispatch("config.set", { clockShowSeconds: !checked })
                onResetRequested: Core.dispatch("config.set", { clockShowSeconds: false })
            }
            BarToggleRow {
                label: "Show date"
                desc: "Display the date next to the clock"
                checked: root.cfg.clockShowDate !== undefined ? Boolean(root.cfg.clockShowDate) : true
                isModified: checked !== true
                onToggled: Core.dispatch("config.set", { clockShowDate: !checked })
                onResetRequested: Core.dispatch("config.set", { clockShowDate: true })
            }
            BarChoiceRow {
                label: "Date format"
                current: String(root.cfg.clockDateFormat || "short")
                isModified: current !== "short"
                options: [
                    { id: "short", label: "Wed, Dec 23" },
                    { id: "numeric", label: "23/12/2026" },
                    { id: "iso", label: "2026-12-23" },
                    { id: "weekday", label: "Wed" },
                    { id: "custom", label: "strftime" }
                ]
                onPicked: id => Core.dispatch("config.set", { clockDateFormat: id })
                onResetRequested: Core.dispatch("config.set", { clockDateFormat: "short" })
            }
            ColumnLayout {
                visible: String(root.cfg.clockDateFormat || "short") === "custom"
                Layout.fillWidth: true
                spacing: 4
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Text {
                        text: "strftime format"
                        color: Theme.fgSurface
                        font.family: Theme.fontSans
                        font.pixelSize: 12
                        font.weight: Font.Medium
                    }
                    Item { Layout.fillWidth: true }
                    ResetBtn {
                        shown: String(root.cfg.clockStrftime || "") !== ""
                        onClicked: {
                            strftimeInput.text = "";
                            Core.dispatch("config.set", { clockStrftime: "" });
                        }
                    }
                    Rectangle {
                        Layout.preferredWidth: 200
                        Layout.preferredHeight: 30
                        radius: 10
                        color: Theme.surfaceContainerHigh
                        border.width: strftimeInput.activeFocus ? 1.5 : 1
                        border.color: strftimeInput.activeFocus ? Theme.primary : Theme.alpha(Theme.outlineVariant, 0.45)
                        TextInput {
                            id: strftimeInput
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            verticalAlignment: TextInput.AlignVCenter
                            color: Theme.fgSurface
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                            selectByMouse: true
                            text: String(root.cfg.clockStrftime || "")
                            onTextEdited: Core.dispatch("config.set", { clockStrftime: text })
                            Text {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                visible: strftimeInput.text.length === 0
                                text: "%a, %b %d  or  %H:%M"
                                color: Theme.alpha(Theme.fgSurfaceVariant, 0.55)
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                            }
                        }
                    }
                }
                Text {
                    text: "Supports %Y %y %m %d %e %H %I %k %l %M %S %p %P %a %A %b %B %F %T %R %r %j %w %u %%. Including time tokens (%H/%I/%M/%S/%T/%R/%r) replaces the whole clock."
                    color: Theme.fgSurfaceVariant
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }
            }
            PillOverrideBlock { pillId: "clock" }
        }

        // Workspaces options
        ColumnLayout {
            visible: root.expandedModule === "workspaces"
            Layout.fillWidth: true
            spacing: 10
            BarToggleRow {
                label: "Hide empty workspaces"
                desc: "Only display the active workspace and occupied ones"
                checked: Boolean(root.cfg.wsHideEmpty)
                isModified: checked !== false
                onToggled: Core.dispatch("config.set", { wsHideEmpty: !checked })
                onResetRequested: Core.dispatch("config.set", { wsHideEmpty: false })
            }
            BarToggleRow {
                label: "Show scratchpads"
                desc: "Include scratchpad pills inside the workspace capsule"
                checked: root.cfg.wsShowScratchpads !== undefined ? Boolean(root.cfg.wsShowScratchpads) : true
                isModified: checked !== true
                onToggled: Core.dispatch("config.set", { wsShowScratchpads: !checked })
                onResetRequested: Core.dispatch("config.set", { wsShowScratchpads: true })
            }
            BarToggleRow {
                label: "Scroll wheel switches workspaces"
                desc: "Scroll up/down over the workspace pill to cycle workspaces"
                checked: root.cfg.wsScrollSwitch !== undefined ? Boolean(root.cfg.wsScrollSwitch) : true
                isModified: checked !== true
                onToggled: Core.dispatch("config.set", { wsScrollSwitch: !checked })
                onResetRequested: Core.dispatch("config.set", { wsScrollSwitch: true })
            }
            PillOverrideBlock { pillId: "workspaces" }
        }

        // Media options
        ColumnLayout {
            visible: root.expandedModule === "media"
            Layout.fillWidth: true
            spacing: 10
            BarToggleRow {
                label: "Show when idle"
                desc: "Keep the media pill visible when nothing is playing"
                checked: Boolean(root.cfg.mediaAlwaysShow)
                isModified: checked !== false
                onToggled: Core.dispatch("config.set", { mediaAlwaysShow: !checked })
                onResetRequested: Core.dispatch("config.set", { mediaAlwaysShow: false })
            }
            BarToggleRow {
                label: "Show artist name"
                desc: "Prefix the track title with the artist name"
                checked: Boolean(root.cfg.mediaShowArtist)
                isModified: checked !== false
                onToggled: Core.dispatch("config.set", { mediaShowArtist: !checked })
                onResetRequested: Core.dispatch("config.set", { mediaShowArtist: false })
            }
            BarToggleRow {
                label: "Show play/pause on hover"
                desc: "Morph the player icon into a clickable play/pause button"
                checked: root.cfg.mediaShowPlayControls !== undefined ? Boolean(root.cfg.mediaShowPlayControls) : true
                isModified: checked !== true
                onToggled: Core.dispatch("config.set", { mediaShowPlayControls: !checked })
                onResetRequested: Core.dispatch("config.set", { mediaShowPlayControls: true })
            }
            BarToggleRow {
                label: "Dynamic playing color"
                desc: "Shift the media pill to primary container color while playing"
                checked: root.cfg.mediaDynamicColor !== undefined ? Boolean(root.cfg.mediaDynamicColor) : true
                isModified: checked !== true
                onToggled: Core.dispatch("config.set", { mediaDynamicColor: !checked })
                onResetRequested: Core.dispatch("config.set", { mediaDynamicColor: true })
            }
            BarToggleRow {
                label: "Audio visualizer"
                desc: "Show live FFT spectrum bars inside the media pill"
                checked: root.cfg.visualizerEnabled !== undefined ? Boolean(root.cfg.visualizerEnabled) : true
                isModified: checked !== true
                onToggled: Core.dispatch("media.setVisualizer", { enabled: !checked })
                onResetRequested: Core.dispatch("media.setVisualizer", { enabled: true })
            }
            BarSliderRow {
                label: "Max pill width"
                from: 100; to: 360; stepSize: 4
                value: root.cfg.mediaMaxWidth !== undefined ? Number(root.cfg.mediaMaxWidth) : 184
                isModified: Math.round(value) !== 184
                valueText: Math.round(value) + " px"
                onValueEdited: v => Core.dispatch("config.set", { mediaMaxWidth: Math.round(v) })
                onResetRequested: Core.dispatch("config.set", { mediaMaxWidth: 184 })
            }
            PillOverrideBlock { pillId: "media" }
        }

        // Status options
        ColumnLayout {
            visible: root.expandedModule === "status"
            Layout.fillWidth: true
            spacing: 10
            BarToggleRow {
                label: "Network icon"
                checked: root.cfg.statusShowNetwork !== undefined ? Boolean(root.cfg.statusShowNetwork) : true
                isModified: checked !== true
                onToggled: Core.dispatch("config.set", { statusShowNetwork: !checked })
                onResetRequested: Core.dispatch("config.set", { statusShowNetwork: true })
            }
            BarToggleRow {
                label: "Bluetooth icon"
                checked: root.cfg.statusShowBluetooth !== undefined ? Boolean(root.cfg.statusShowBluetooth) : true
                isModified: checked !== true
                onToggled: Core.dispatch("config.set", { statusShowBluetooth: !checked })
                onResetRequested: Core.dispatch("config.set", { statusShowBluetooth: true })
            }
            BarToggleRow {
                label: "Audio & mic icons"
                checked: root.cfg.statusShowAudio !== undefined ? Boolean(root.cfg.statusShowAudio) : true
                isModified: checked !== true
                onToggled: Core.dispatch("config.set", { statusShowAudio: !checked })
                onResetRequested: Core.dispatch("config.set", { statusShowAudio: true })
            }
            BarToggleRow {
                label: "Show volume %"
                desc: "Display volume percentage inline next to the speaker icon"
                checked: Boolean(root.cfg.statusShowVolumePct)
                isModified: checked !== false
                onToggled: Core.dispatch("config.set", { statusShowVolumePct: !checked })
                onResetRequested: Core.dispatch("config.set", { statusShowVolumePct: false })
            }
            BarToggleRow {
                label: "Battery icon"
                checked: root.cfg.statusShowBattery !== undefined ? Boolean(root.cfg.statusShowBattery) : true
                isModified: checked !== true
                onToggled: Core.dispatch("config.set", { statusShowBattery: !checked })
                onResetRequested: Core.dispatch("config.set", { statusShowBattery: true })
            }
            BarToggleRow {
                label: "Show battery %"
                desc: "Display battery percentage inline next to the battery capsule"
                checked: Boolean(root.cfg.statusShowBatteryPct)
                isModified: checked !== false
                onToggled: Core.dispatch("config.set", { statusShowBatteryPct: !checked })
                onResetRequested: Core.dispatch("config.set", { statusShowBatteryPct: false })
            }
            PillOverrideBlock { pillId: "status" }
        }

        // Tray / Notifications / Keyboard options
        ColumnLayout {
            visible: root.expandedModule === "other"
            Layout.fillWidth: true
            spacing: 10
            BarSliderRow {
                label: "System tray icon size"
                from: 12; to: 24; stepSize: 1
                value: root.cfg.trayIconSize !== undefined ? Number(root.cfg.trayIconSize) : 16
                isModified: Math.round(value) !== 15
                valueText: Math.round(value) + " px"
                onValueEdited: v => Core.dispatch("config.set", { trayIconSize: Math.round(v) })
                onResetRequested: Core.dispatch("config.set", { trayIconSize: 16 })
            }
            BarToggleRow {
                label: "Show unread notification badge"
                desc: "Highlight the bell icon when there are unread notifications"
                checked: root.cfg.notifShowBadge !== undefined ? Boolean(root.cfg.notifShowBadge) : true
                isModified: checked !== true
                onToggled: Core.dispatch("config.set", { notifShowBadge: !checked })
                onResetRequested: Core.dispatch("config.set", { notifShowBadge: true })
            }
            BarToggleRow {
                label: "Hide bell when empty"
                desc: "Hide the notifications icon unless there are unread items or DND is on"
                checked: Boolean(root.cfg.notifHideWhenEmpty)
                isModified: checked !== false
                onToggled: Core.dispatch("config.set", { notifHideWhenEmpty: !checked })
                onResetRequested: Core.dispatch("config.set", { notifHideWhenEmpty: false })
            }
            BarToggleRow {
                label: "Always show keyboard layout"
                desc: "Keep the layout badge visible even with a single keyboard layout"
                checked: Boolean(root.cfg.kbAlwaysShow)
                isModified: checked !== false
                onToggled: Core.dispatch("config.set", { kbAlwaysShow: !checked })
                onResetRequested: Core.dispatch("config.set", { kbAlwaysShow: false })
            }
            PillOverrideBlock {
                pillId: "notifications"
                heading: "Notifications pill style override"
            }
            PillOverrideBlock {
                pillId: "keyboard"
                heading: "Keyboard pill style override"
            }
        }
    }
}
