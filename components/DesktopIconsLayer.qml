import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import "../theme"
import "../services"

// M3 Expressive Desktop Icons on the wallpaper layer
// - Fullscreen WlrLayer.Bottom canvas: supports drag-anywhere & wiggly rubber-band multi-select
Scope {
    id: root
    required property var modelData

    property var selectedNames: []
    property bool menuOpen: false
    property bool menuWindowVisible: false
    property var menuItem: null
    property real menuX: 0
    property real menuY: 0

    property bool overflowOpen: false
    property bool overflowWindowVisible: false
    property var overflowItems: []
    property var displacedNames: []

    // Active drag-over-folder state for Move / Copy tooltip
    property string dropFolderName: ""
    property string dropActionLabel: ""
    property real dropTipX: 0
    property real dropTipY: 0

    readonly property real iconScale: ShellState.desktopIconScale || 1.0
    readonly property int gridOriginX: 10
    readonly property int gridOriginY: 8
    readonly property int cellW: Math.round(88 * iconScale)
    readonly property int cellH: Math.round(96 * iconScale)
    readonly property int gridStepX: Math.round(94 * iconScale)
    readonly property int gridStepY: Math.round(102 * iconScale)
    readonly property int imgSize: Math.round(46 * iconScale)
    readonly property int labelSize: Math.max(9, Math.round(11 * Math.min(1.2, iconScale)))

    function widgetSizeFor(wType) {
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

    function addWidgetOccupiedCells(occupied, originX, originY, maxCol, maxRow) {
        if (!ShellState.desktopWidgetsVisible || !ShellState.desktopIconsAvoidWidgets) return;
        const widgets = ShellState.desktopWidgets || [];
        for (let i = 0; i < widgets.length; i++) {
            const w = widgets[i];
            const wx = Number(w.x || 24);
            const wy = Number(w.y || 52);
            const sz = widgetSizeFor(w.type || "clock");
            for (let c = 0; c <= maxCol; c++) {
                const cx = originX + c * gridStepX;
                if (cx + cellW <= wx || cx >= wx + sz.w) continue;
                for (let r = 0; r <= maxRow; r++) {
                    const cy = originY + r * gridStepY;
                    if (cy + cellH <= wy || cy >= wy + sz.h) continue;
                    occupied.add(c + "," + r);
                }
            }
        }

    }

    function snapIconPosFree(rawX, rawY, excludeNames, extraOccupied) {
        const sw = desktopWin.width > 0 ? desktopWin.width : (root.modelData ? root.modelData.width : 1920);
        const sh = desktopWin.height > 0 ? desktopWin.height : (root.modelData ? root.modelData.height : 1080);
        const maxX = Math.max(gridOriginX, sw - cellW - 8);
        const maxY = Math.max(gridOriginY, sh - cellH - 8);
        if (!ShellState.desktopIconsSnapGrid) {
            return {
                x: Math.max(8, Math.min(maxX, Math.round(rawX))),
                y: Math.max(4, Math.min(maxY, Math.round(rawY)))
            };
        }

        const originX = gridOriginX;
        const originY = gridOriginY;
        const minCol = 0;
        const maxCol = Math.max(0, Math.floor((maxX - originX) / gridStepX));
        const minRow = 0;
        const maxRow = Math.max(0, Math.floor((maxY - originY) / gridStepY));

        function clampCol(c) { return Math.max(minCol, Math.min(maxCol, c)); }
        function clampRow(r) { return Math.max(minRow, Math.min(maxRow, r)); }
        function keyOf(c, r) { return c + "," + r; }
        function coordsOf(c, r) {
            return {
                x: Math.max(8, Math.min(maxX, originX + c * gridStepX)),
                y: Math.max(4, Math.min(maxY, originY + r * gridStepY))
            };
        }

        const occupied = new Set(extraOccupied || []);
        addWidgetOccupiedCells(occupied, originX, originY, maxCol, maxRow);
        if (desktopWin.overflowCount > 0) {
            const ovc = clampCol(Math.round((desktopWin.overflowX - originX) / gridStepX));
            const ovr = clampRow(Math.round((desktopWin.overflowY - originY) / gridStepY));
            occupied.add(keyOf(ovc, ovr));
        }
        const excl = excludeNames || [];
        for (let i = 0; i < iconModel.count; i++) {
            const row = iconModel.get(i);
            if (excl.indexOf(row.name) !== -1) continue;
            const oc = clampCol(Math.round((row.ix - originX) / gridStepX));
            const orow = clampRow(Math.round((row.iy - originY) / gridStepY));
            occupied.add(keyOf(oc, orow));
        }

        const startC = clampCol(Math.round((rawX - originX) / gridStepX));
        const startR = clampRow(Math.round((rawY - originY) / gridStepY));
        if (!occupied.has(keyOf(startC, startR))) {
            return coordsOf(startC, startR);
        }

        const maxRadius = Math.max(maxCol - minCol, maxRow - minRow) + 2;
        for (let rad = 1; rad <= maxRadius; rad++) {
            let best = null;
            let bestDist = 1e9;
            for (let dc = -rad; dc <= rad; dc++) {
                for (let dr = -rad; dr <= rad; dr++) {
                    if (Math.abs(dc) !== rad && Math.abs(dr) !== rad) continue;
                    const c = startC + dc;
                    const r = startR + dr;
                    if (c < minCol || c > maxCol || r < minRow || r > maxRow) continue;
                    if (occupied.has(keyOf(c, r))) continue;
                    const d = dc * dc + dr * dr;
                    if (d < bestDist) {
                        bestDist = d;
                        best = { c: c, r: r };
                    }
                }
            }
            if (best) return coordsOf(best.c, best.r);
        }
        return coordsOf(startC, startR);
    }

    function isSelected(name) {
        return selectedNames.indexOf(name) !== -1;
    }

    function defaultPos(idx) {
        const sw = desktopWin.width > 0 ? desktopWin.width : (root.modelData ? root.modelData.width : 1920);
        const sh = desktopWin.height > 0 ? desktopWin.height : (root.modelData ? root.modelData.height : 1080);
        const usableH = Math.max(200, sh - 140);
        const rowsPerCol = Math.max(1, Math.floor(usableH / gridStepY));
        const col = Math.floor(idx / rowsPerCol);
        const row = idx % rowsPerCol;
        return {
            x: Math.min(Math.max(gridOriginX, sw - cellW - 8), gridOriginX + col * gridStepX),
            y: gridOriginY + row * gridStepY
        };
    }

    function posFor(name, idx) {
        const saved = ShellState.desktopIconPositions ? ShellState.desktopIconPositions[name] : null;
        if (saved && typeof saved.x === "number" && typeof saved.y === "number") {
            return { x: saved.x, y: saved.y };
        }
        const sw = desktopWin.width > 0 ? desktopWin.width : (root.modelData ? root.modelData.width : 1920);
        const sh = desktopWin.height > 0 ? desktopWin.height : (root.modelData ? root.modelData.height : 1080);
        const maxX = Math.max(gridOriginX, sw - cellW - 8);
        const maxY = Math.max(gridOriginY, sh - cellH - 8);
        const maxCol = Math.max(0, Math.floor((maxX - gridOriginX) / gridStepX));
        const maxRow = Math.max(0, Math.floor((maxY - gridOriginY) / gridStepY));
        const occupied = new Set();
        addWidgetOccupiedCells(occupied, gridOriginX, gridOriginY, maxCol, maxRow);
        for (let i = 0; i < iconModel.count; i++) {
            const row = iconModel.get(i);
            if (row.name === name) continue;
            const oc = Math.max(0, Math.min(maxCol, Math.round((row.ix - gridOriginX) / gridStepX)));
            const orow = Math.max(0, Math.min(maxRow, Math.round((row.iy - gridOriginY) / gridStepY)));
            occupied.add(oc + "," + orow);
        }
        let seenFree = 0;
        for (let c = 0; c <= maxCol; c++) {
            for (let r = 0; r <= maxRow; r++) {
                if (occupied.has(c + "," + r)) continue;
                if (seenFree === 0 || (c * (maxRow + 1) + r) >= idx) {
                    return {
                        x: Math.min(maxX, gridOriginX + c * gridStepX),
                        y: Math.min(maxY, gridOriginY + r * gridStepY)
                    };
                }
                seenFree++;
            }
        }
        return defaultPos(idx);
    }

    function openContextMenu(item, mx, my) {
        menuCloseTimer.stop();
        menuItem = item;
        menuX = mx;
        menuY = my;
        menuWindowVisible = true;
        menuOpen = true;
    }

    function closeContextMenu() {
        menuOpen = false;
        menuCloseTimer.restart();
    }

    function openOverflowMenu() {
        overflowCloseTimer.stop();
        overflowWindowVisible = true;
        overflowOpen = true;
    }

    function closeOverflowMenu() {
        overflowOpen = false;
        overflowCloseTimer.restart();
    }

    Timer {
        id: overflowCloseTimer
        interval: 150
        onTriggered: {
            if (!root.overflowOpen) root.overflowWindowVisible = false;
        }
    }

    Timer {
        id: menuCloseTimer
        interval: 150
        onTriggered: {
            if (!root.menuOpen) root.menuWindowVisible = false;
        }
    }

    PanelWindow {
        id: desktopWin
        screen: root.modelData
        visible: ShellState.ready

        anchors { top: true; bottom: true; left: true; right: true }
        exclusiveZone: 0
        color: "transparent"

        WlrLayershell.namespace: "expressive-desktop-icon"
        WlrLayershell.layer: WlrLayer.Bottom

        // Incremental ListModel so position updates never destroy/twitch delegates
        ListModel { id: iconModel }
        property real lastScale: root.iconScale
        property int overflowCount: 0
        property real overflowX: 0
        property real overflowY: 0

        function computeFreeSlots() {
            const sw = desktopWin.width > 0 ? desktopWin.width : (root.modelData ? root.modelData.width : 1920);
            const sh = desktopWin.height > 0 ? desktopWin.height : (root.modelData ? root.modelData.height : 1080);
            const maxX = Math.max(root.gridOriginX, sw - root.cellW - 8);
            const maxY = Math.max(root.gridOriginY, sh - root.cellH - 8);
            const maxCol = Math.max(0, Math.floor((maxX - root.gridOriginX) / root.gridStepX));
            const maxRow = Math.max(0, Math.floor((maxY - root.gridOriginY) / root.gridStepY));
            const widgetOcc = new Set();
            root.addWidgetOccupiedCells(widgetOcc, root.gridOriginX, root.gridOriginY, maxCol, maxRow);
            const slots = [];
            for (let c = 0; c <= maxCol; c++) {
                for (let r = 0; r <= maxRow; r++) {
                    if (widgetOcc.has(c + "," + r)) continue;
                    slots.push({
                        x: Math.min(maxX, root.gridOriginX + c * root.gridStepX),
                        y: Math.min(maxY, root.gridOriginY + r * root.gridStepY)
                    });
                }
            }
            return slots;
        }

        function syncModel() {
            const prevOverflowSet = new Set((root.overflowItems || []).map(x => x.name));
            const rawAll = DesktopIcons.items || [];
            const savedMap = ShellState.desktopIconPositions || {};
            // Keep explicitly placed items prioritized and displaced items at the end
            // so swapping an overflow item onto an icon swaps only those two
            const dispSet = new Set(root.displacedNames || []);
            const placed = [];
            const unplaced = [];
            const displaced = [];
            for (let i = 0; i < rawAll.length; i++) {
                const it = rawAll[i];
                if (savedMap[it.name]) placed.push(it);
                else if (dispSet.has(it.name)) displaced.push(it);
                else unplaced.push(it);
            }
            const all = placed.concat(unplaced).concat(displaced);

            const slots = computeFreeSlots();
            let cap = all.length;
            if (slots.length > 0 && all.length > slots.length) {
                cap = Math.max(0, slots.length - 1);
                overflowCount = all.length - cap;
                overflowX = slots[slots.length - 1].x;
                overflowY = slots[slots.length - 1].y;
                root.overflowItems = all.slice(cap);
            } else {
                overflowCount = 0;
                root.overflowItems = [];
            }
            const list = all.slice(0, cap);
            const nextNames = new Set(list.map(it => it.name));
            for (let i = iconModel.count - 1; i >= 0; i--) {
                if (!nextNames.has(iconModel.get(i).name)) {
                    iconModel.remove(i);
                }
            }
            for (let target = 0; target < list.length; target++) {
                const it = list[target];
                const p = root.posFor(it.name, target);
                let cur = -1;
                for (let j = target; j < iconModel.count; j++) {
                    if (iconModel.get(j).name === it.name) { cur = j; break; }
                }
                if (cur === -1) {
                    iconModel.insert(target, {
                        name: it.name,
                        label: it.label,
                        path: it.path,
                        isDir: Boolean(it.isDir),
                        isDesktop: Boolean(it.isDesktop),
                        iconSource: it.iconSource || "",
                        isThumb: Boolean(it.isThumb),
                        execCmd: it.execCmd || "",
                        ix: p.x,
                        iy: p.y,
                        fromOverflow: prevOverflowSet.has(it.name),
                        ovStartX: overflowX,
                        ovStartY: overflowY
                    });
                } else {
                    if (cur !== target) iconModel.move(cur, target, 1);
                    const row = iconModel.get(target);
                    if (row.label !== it.label) iconModel.setProperty(target, "label", it.label);
                    if (row.iconSource !== (it.iconSource || "")) iconModel.setProperty(target, "iconSource", it.iconSource || "");
                    if (savedMap[it.name]) {
                        if (row.ix !== p.x) iconModel.setProperty(target, "ix", p.x);
                        if (row.iy !== p.y) iconModel.setProperty(target, "iy", p.y);
                    }
                }
            }
        }

        function snapAllIconsToGrid() {
            if (!ShellState.desktopIconsSnapGrid || iconModel.count === 0) return;
            const allNames = [];
            for (let i = 0; i < iconModel.count; i++) allNames.push(iconModel.get(i).name);
            const claimed = [];
            const updates = {};
            for (let i = 0; i < iconModel.count; i++) {
                const row = iconModel.get(i);
                const snapped = root.snapIconPosFree(row.ix, row.iy, allNames, claimed);
                updates[row.name] = snapped;
                const cc = Math.round((snapped.x - root.gridOriginX) / root.gridStepX);
                const cr = Math.round((snapped.y - root.gridOriginY) / root.gridStepY);
                claimed.push(cc + "," + cr);
            }
            ShellState.setDesktopIconPositions(updates);
        }

        function rescaleGridSlots() {
            const prevStepX = Math.max(1, Math.round(94 * lastScale));
            const prevStepY = Math.max(1, Math.round(102 * lastScale));
            lastScale = root.iconScale;
            if (!ShellState.desktopIconsSnapGrid || iconModel.count === 0) return;

            const sw = desktopWin.width > 0 ? desktopWin.width : (root.modelData ? root.modelData.width : 1920);
            const sh = desktopWin.height > 0 ? desktopWin.height : (root.modelData ? root.modelData.height : 1080);
            const maxX = Math.max(root.gridOriginX, sw - root.cellW - 8);
            const maxY = Math.max(root.gridOriginY, sh - root.cellH - 8);
            const allNames = [];
            for (let i = 0; i < iconModel.count; i++) allNames.push(iconModel.get(i).name);
            const claimed = [];
            const updates = {};
            for (let i = 0; i < iconModel.count; i++) {
                const row = iconModel.get(i);
                const col = Math.max(0, Math.round((row.ix - root.gridOriginX) / prevStepX));
                const rowIdx = Math.max(0, Math.round((row.iy - root.gridOriginY) / prevStepY));
                const targetX = Math.min(maxX, root.gridOriginX + col * root.gridStepX);
                const targetY = Math.min(maxY, root.gridOriginY + rowIdx * root.gridStepY);
                const snapped = root.snapIconPosFree(targetX, targetY, allNames, claimed);
                updates[row.name] = snapped;
                const cc = Math.round((snapped.x - root.gridOriginX) / root.gridStepX);
                const cr = Math.round((snapped.y - root.gridOriginY) / root.gridStepY);
                claimed.push(cc + "," + cr);
            }
            ShellState.setDesktopIconPositions(updates);
            function onWidthChanged() { desktopWin.syncModel(); }
            function onHeightChanged() { desktopWin.syncModel(); }
        }

        Connections {
            target: DesktopIcons
            function onItemsChanged() { desktopWin.syncModel(); }
        }
        Connections {
            target: ShellState
            function onDesktopIconPositionsChanged() { desktopWin.syncModel(); }
            function onDesktopIconsSnapGridChanged() {
                if (ShellState.desktopIconsSnapGrid) desktopWin.snapAllIconsToGrid();
            }
            function onDesktopIconsAvoidWidgetsChanged() {
                if (ShellState.desktopIconsAvoidWidgets && ShellState.desktopIconsSnapGrid) {
                    desktopWin.snapAllIconsToGrid();
                } else {
                    desktopWin.syncModel();
                }
            }
            function onDesktopIconScaleChanged() {
                desktopWin.rescaleGridSlots();
            }
            function onReadyChanged() { if (ShellState.ready) desktopWin.syncModel(); }
        }
        Component.onCompleted: syncModel()

        // Rubber-band selection state (wiggly spring matching ScreenshotOverlay)
        property bool selecting: false
        property real selStartX: 0
        property real selStartY: 0
        property real selX: 0
        property real selY: 0
        property real selW: 0
        property real selH: 0
        property real visX: selX
        property real visY: selY
        property real visW: selW
        property real visH: selH
        property bool selSpringEnabled: false

        Behavior on visX { enabled: desktopWin.selSpringEnabled; SpringAnimation { spring: 10.8; damping: 0.37; epsilon: 0.45 } }
        Behavior on visY { enabled: desktopWin.selSpringEnabled; SpringAnimation { spring: 10.8; damping: 0.37; epsilon: 0.45 } }
        Behavior on visW { enabled: desktopWin.selSpringEnabled; SpringAnimation { spring: 10.8; damping: 0.37; epsilon: 0.45 } }
        Behavior on visH { enabled: desktopWin.selSpringEnabled; SpringAnimation { spring: 10.8; damping: 0.37; epsilon: 0.45 } }

        // Background mouse area for drag-to-select & right-click
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton

            onPressed: mouse => {
                if (root.menuOpen) root.closeContextMenu();
                if (mouse.button === Qt.RightButton) {
                    root.selectedNames = [];
                    root.openContextMenu(null, mouse.x, mouse.y);
                    return;
                }
                if (!ShellState.desktopIconsVisible) return;
                desktopWin.selSpringEnabled = false;
                desktopWin.selStartX = mouse.x;
                desktopWin.selStartY = mouse.y;
                desktopWin.selX = mouse.x;
                desktopWin.selY = mouse.y;
                desktopWin.selW = 0;
                desktopWin.selH = 0;
                desktopWin.selecting = true;
                desktopWin.selSpringEnabled = true;
                if (!(mouse.modifiers & Qt.ControlModifier)) {
                    root.selectedNames = [];
                }
            }

            onPositionChanged: mouse => {
                if (!desktopWin.selecting) return;
                const x1 = Math.min(desktopWin.selStartX, mouse.x);
                const y1 = Math.min(desktopWin.selStartY, mouse.y);
                const x2 = Math.max(desktopWin.selStartX, mouse.x);
                const y2 = Math.max(desktopWin.selStartY, mouse.y);
                desktopWin.selX = x1;
                desktopWin.selY = y1;
                desktopWin.selW = x2 - x1;
                desktopWin.selH = y2 - y1;

                if (desktopWin.selW > 4 || desktopWin.selH > 4) {
                    const hits = [];
                    for (let i = 0; i < iconModel.count; i++) {
                        const row = iconModel.get(i);
                        const rx = row.ix;
                        const ry = row.iy;
                        if (rx < x2 && rx + root.cellW > x1 && ry < y2 && ry + root.cellH > y1) {
                            hits.push(row.name);
                        }
                    }
                    root.selectedNames = hits;
                }
            }

            onReleased: {
                desktopWin.selecting = false;
            }
        }

        // Wiggly rubber-band selection box
        Rectangle {
            visible: desktopWin.selecting && (desktopWin.visW > 2 || desktopWin.visH > 2)
            x: desktopWin.visX
            y: desktopWin.visY
            width: desktopWin.visW
            height: desktopWin.visH
            radius: 12
            color: Theme.alpha(Theme.primary, 0.16)
            border.width: 1.5
            border.color: Theme.primary
        }

        // Overflow indicator tile (styled like a normal desktop icon; clicking opens overflow list)
        Rectangle {
            visible: ShellState.desktopIconsVisible && desktopWin.overflowCount > 0
            x: desktopWin.overflowX
            y: desktopWin.overflowY
            width: root.cellW
            height: root.cellH
            z: 5
            radius: Theme.radiusMedium
            color: ovM.containsMouse ? Theme.alpha(Theme.surfaceContainerHigh, 0.52) : "transparent"
            scale: ovM.pressed ? 0.94 : 1.0
            Behavior on color { ColorAnimation { duration: Motion.fast } }
            Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }

            Column {
                anchors.fill: parent
                anchors.margins: 6
                spacing: 5

                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: root.imgSize
                    height: root.imgSize

                    Text {
                        anchors.centerIn: parent
                        text: "󰉋"
                        color: Theme.primary
                        font.family: Theme.fontMono
                        font.pixelSize: Math.round(38 * root.iconScale)
                    }

                    Rectangle {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: Math.max(15, Math.round(16 * root.iconScale))
                        width: ovBadgeTxt.implicitWidth + 8
                        radius: height / 2
                        color: Theme.primaryContainer
                        Text {
                            id: ovBadgeTxt
                            anchors.centerIn: parent
                            text: "+" + desktopWin.overflowCount
                            color: Theme.fgPrimaryContainer
                            font.family: Theme.fontSans
                            font.pixelSize: Math.max(9, Math.round(10 * root.iconScale))
                            font.weight: Font.Bold
                        }
                    }
                }

                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: "+" + desktopWin.overflowCount + " more"
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    color: "#FFFFFF"
                    font.family: Theme.fontSans
                    font.pixelSize: root.labelSize
                    font.weight: Font.Medium
                    style: Text.Outline
                    styleColor: Qt.rgba(0, 0, 0, 0.55)
                }
            }

            MouseArea {
                id: ovM
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    if (root.overflowOpen) root.closeOverflowMenu();
                    else root.openOverflowMenu();
                }
            }
        }

        // Desktop Icons
        Repeater {
            id: iconRepeater
            model: ShellState.desktopIconsVisible ? iconModel : []

            delegate: Item {
                id: iconDelegate
                required property string name
                required property string label
                required property string path
                required property bool isDir
                required property bool isDesktop
                required property string iconSource
                required property bool isThumb
                required property string execCmd
                required property real ix
                required property real iy
                required property bool fromOverflow
                required property real ovStartX
                required property real ovStartY
                required property int index

                readonly property bool isSel: root.selectedNames.indexOf(name) !== -1
                property alias targetX: iconBox.targetX
                property alias targetY: iconBox.targetY
                property alias dragging: iconBox.dragging
                property alias absorbed: iconBox.absorbed
                property alias smoothMove: iconBox.smoothMove

                readonly property var snapTarget: iconBox.dragging
                    ? root.snapIconPosFree(iconBox.targetX, iconBox.targetY, [iconDelegate.name], [])
                    : ({ x: iconBox.targetX, y: iconBox.targetY })

                // Translucent snap-target ghost preview while dragging with grid lock on
                Rectangle {
                    id: ghostTile
                    visible: iconBox.dragging && ShellState.desktopIconsSnapGrid
                    x: iconDelegate.snapTarget.x
                    y: iconDelegate.snapTarget.y
                    width: root.cellW
                    height: root.cellH
                    z: 0
                    radius: Theme.radiusMedium
                    color: Theme.alpha(Theme.primaryContainer, 0.28)
                    border.width: 1
                    border.color: Theme.alpha(Theme.primary, 0.45)
                    opacity: 0.42
                    scale: 0.94

                    Behavior on x { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping; epsilon: 0.5 } }
                    Behavior on y { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping; epsilon: 0.5 } }

                    Column {
                        anchors.fill: parent
                        anchors.margins: 6
                        spacing: 5

                        ClippingRectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: root.imgSize
                            height: root.imgSize
                            radius: iconDelegate.isThumb ? 10 : 12
                            color: iconDelegate.isThumb ? Theme.surfaceContainer : "transparent"

                            Image {
                                anchors.fill: parent
                                source: iconDelegate.iconSource
                                fillMode: iconDelegate.isThumb ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                                asynchronous: true
                                smooth: true
                                mipmap: true
                            }
                        }

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: iconDelegate.label
                            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            color: "#FFFFFF"
                            font.family: Theme.fontSans
                            font.pixelSize: root.labelSize
                            font.weight: Font.Medium
                        }
                    }
                }

                Item {
                    id: iconBox
                    readonly property string name: iconDelegate.name
                    readonly property string label: iconDelegate.label
                    readonly property string path: iconDelegate.path
                    readonly property bool isDir: iconDelegate.isDir
                    readonly property bool isDesktop: iconDelegate.isDesktop
                    readonly property string iconSource: iconDelegate.iconSource
                    readonly property bool isThumb: iconDelegate.isThumb
                    readonly property string execCmd: iconDelegate.execCmd
                    readonly property bool isSel: iconDelegate.isSel

                    property real targetX: iconDelegate.fromOverflow ? iconDelegate.ovStartX : iconDelegate.ix
                    property real targetY: iconDelegate.fromOverflow ? iconDelegate.ovStartY : iconDelegate.iy
                    property bool dragging: false
                    property bool absorbed: false
                    property bool smoothMove: iconDelegate.fromOverflow

                    Component.onCompleted: {
                        if (iconDelegate.fromOverflow) {
                            Qt.callLater(() => {
                                if (!iconBox.dragging) {
                                    iconBox.targetX = iconDelegate.ix;
                                    iconBox.targetY = iconDelegate.iy;
                                }
                            });
                        }
                    }

                    Connections {
                        target: iconDelegate
                        function onIxChanged() { if (!iconBox.dragging) iconBox.targetX = iconDelegate.ix; }
                        function onIyChanged() { if (!iconBox.dragging) iconBox.targetY = iconDelegate.iy; }
                    }

                    // Wiggly jelly spring on icon position (matches ScreenshotOverlay)
                    x: targetX
                    y: targetY
                    width: root.cellW
                    height: root.cellH
                    z: dragging ? 20 : (isSel ? 10 : 1)

                Behavior on x {
                    SpringAnimation {
                        id: xSpring
                        spring: iconBox.smoothMove ? 8.5 : 10.8
                        damping: iconBox.smoothMove ? 0.85 : 0.37
                        epsilon: 0.45
                        onRunningChanged: {
                            if (!running && iconBox.smoothMove && !ySpring.running) {
                                iconBox.smoothMove = false;
                            }
                        }
                    }
                }
                Behavior on y {
                    SpringAnimation {
                        id: ySpring
                        spring: iconBox.smoothMove ? 8.5 : 10.8
                        damping: iconBox.smoothMove ? 0.85 : 0.37
                        epsilon: 0.45
                        onRunningChanged: {
                            if (!running && iconBox.smoothMove && !xSpring.running) {
                                iconBox.smoothMove = false;
                            }
                        }
                    }
                }

                Rectangle {
                    id: tile
                    readonly property bool isDropTarget: root.dropFolderName === iconBox.name
                    anchors.fill: parent
                    radius: Theme.radiusMedium
                    color: isDropTarget
                        ? Theme.alpha(Theme.primaryContainer, 0.85)
                        : (iconBox.isSel
                            ? Theme.alpha(Theme.primaryContainer, 0.72)
                            : (iconM.containsMouse ? Theme.alpha(Theme.surfaceContainerHigh, 0.52) : "transparent"))
                    border.width: (iconBox.isSel || isDropTarget) ? 1.5 : 0
                    border.color: isDropTarget ? Theme.primary : Theme.alpha(Theme.primary, 0.65)
                    opacity: iconBox.absorbed ? 0.0 : 1.0
                    scale: iconBox.absorbed ? 0.42 : (isDropTarget ? 1.06 : (iconBox.dragging ? 1.04 : (iconM.pressed ? 0.94 : 1.0)))

                    Behavior on opacity { NumberAnimation { duration: 130; easing.type: Easing.OutQuad } }
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }

                    Column {
                        anchors.fill: parent
                        anchors.margins: 6
                        spacing: 5

                        ClippingRectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: root.imgSize
                            height: root.imgSize
                            radius: iconBox.isThumb ? 10 : 12
                            color: iconBox.isThumb ? Theme.surfaceContainer : "transparent"

                            Image {
                                id: iconImg
                                anchors.fill: parent
                                source: iconBox.iconSource
                                fillMode: iconBox.isThumb ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                                asynchronous: true
                                smooth: true
                                mipmap: true
                            }

                            Text {
                                anchors.centerIn: parent
                                visible: iconImg.status !== Image.Ready
                                text: iconBox.isDir ? "󰉋" : (iconBox.isDesktop ? "󰀻" : "󰈔")
                                color: Theme.fgSurface
                                font.family: Theme.fontMono
                                font.pixelSize: Math.round(28 * root.iconScale)
                            }
                        }

                        Text {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: iconBox.label
                            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            color: iconBox.isSel ? Theme.fgPrimaryContainer : "#FFFFFF"
                            font.family: Theme.fontSans
                            font.pixelSize: root.labelSize
                            font.weight: iconBox.isSel ? Font.DemiBold : Font.Medium
                            style: Text.Outline
                            styleColor: Qt.rgba(0, 0, 0, 0.55)
                        }
                    }

                    MouseArea {
                        id: iconM
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: iconBox.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                        acceptedButtons: Qt.LeftButton | Qt.RightButton

                        property real pressX: 0
                        property real pressY: 0
                        property var startPositions: ({})
                        property bool moved: false

                        onPressed: mouse => {
                            if (root.menuOpen) root.closeContextMenu();
                            const pt = mapToItem(desktopWin.contentItem, mouse.x, mouse.y);
                            pressX = pt.x;
                            pressY = pt.y;
                            moved = false;

                            if (mouse.button === Qt.RightButton) {
                                if (!root.isSelected(iconBox.name)) {
                                    root.selectedNames = [iconBox.name];
                                }
                                root.openContextMenu({
                                    name: iconBox.name,
                                    label: iconBox.label,
                                    path: iconBox.path,
                                    isDir: iconBox.isDir,
                                    isDesktop: iconBox.isDesktop,
                                    execCmd: iconBox.execCmd
                                }, pt.x, pt.y);
                                return;
                            }

                            if (mouse.modifiers & Qt.ControlModifier) {
                                if (root.isSelected(iconBox.name)) {
                                    root.selectedNames = root.selectedNames.filter(n => n !== iconBox.name);
                                } else {
                                    root.selectedNames = [...root.selectedNames, iconBox.name];
                                }
                            } else if (!root.isSelected(iconBox.name)) {
                                root.selectedNames = [iconBox.name];
                            }

                            // Snapshot start positions for all selected icons so multi-drag moves together
                            const snap = {};
                            for (let i = 0; i < iconRepeater.count; i++) {
                                const it = iconRepeater.itemAt(i);
                                if (it && root.isSelected(it.name)) {
                                    snap[it.name] = { x: it.targetX, y: it.targetY };
                                }
                            }
                            startPositions = snap;
                        }

                        onPositionChanged: mouse => {
                            if (!(mouse.buttons & Qt.LeftButton)) return;
                            const pt = mapToItem(desktopWin.contentItem, mouse.x, mouse.y);
                            const dx = pt.x - pressX;
                            const dy = pt.y - pressY;
                            if (!moved && Math.hypot(dx, dy) < 5) return;
                            moved = true;

                            const maxX = Math.max(24, desktopWin.width - root.cellW - 8);
                            const maxY = Math.max(8, desktopWin.height - root.cellH - 8);
                            for (let i = 0; i < iconRepeater.count; i++) {
                                const it = iconRepeater.itemAt(i);
                                if (it && startPositions[it.name]) {
                                    it.dragging = true;
                                    it.targetX = Math.max(8, Math.min(maxX, startPositions[it.name].x + dx));
                                    it.targetY = Math.max(4, Math.min(maxY, startPositions[it.name].y + dy));
                                }
                            }

                            // Detect hover over a folder (unless Alt is held to swap instead)
                            const altHeld = Boolean(mouse.modifiers & Qt.AltModifier);
                            const shiftHeld = Boolean(mouse.modifiers & Qt.ShiftModifier);
                            let folderHit = null;
                            if (!altHeld) {
                                for (let i = 0; i < iconRepeater.count; i++) {
                                    const it = iconRepeater.itemAt(i);
                                    if (!it || !it.isDir || startPositions[it.name]) continue;
                                    if (pt.x >= it.targetX && pt.x <= it.targetX + root.cellW &&
                                        pt.y >= it.targetY && pt.y <= it.targetY + root.cellH) {
                                        folderHit = it;
                                        break;
                                    }
                                }
                            }
                            if (folderHit) {
                                root.dropFolderName = folderHit.name;
                                root.dropActionLabel = shiftHeld ? "Copy" : "Move";
                                root.dropTipX = folderHit.targetX + root.cellW / 2;
                                root.dropTipY = folderHit.targetY - 28;
                            } else {
                                root.dropFolderName = "";
                                root.dropActionLabel = "";
                            }
                        }

                        onReleased: mouse => {
                            root.dropFolderName = "";
                            root.dropActionLabel = "";
                            if (!moved) return;

                            const pt = mapToItem(desktopWin.contentItem, mouse.x, mouse.y);
                            const altHeld = Boolean(mouse.modifiers & Qt.AltModifier);
                            const shiftHeld = Boolean(mouse.modifiers & Qt.ShiftModifier);

                            const draggedItems = [];
                            const draggedNames = [];
                            for (let i = 0; i < iconRepeater.count; i++) {
                                const it = iconRepeater.itemAt(i);
                                if (it && it.dragging) {
                                    draggedItems.push(it);
                                    draggedNames.push(it.name);
                                }
                            }

                            // 1. Check if dropped onto another icon / folder
                            let hitTarget = null;
                            for (let i = 0; i < iconRepeater.count; i++) {
                                const it = iconRepeater.itemAt(i);
                                if (!it || startPositions[it.name]) continue;
                                if (pt.x >= it.targetX && pt.x <= it.targetX + root.cellW &&
                                    pt.y >= it.targetY && pt.y <= it.targetY + root.cellH) {
                                    hitTarget = it;
                                    break;
                                }
                            }

                            // Folder Move / Copy (when dropped on a folder without Alt)
                            if (hitTarget && hitTarget.isDir && !altHeld) {
                                const paths = draggedItems.map(it => it.path);
                                const dest = hitTarget.path;
                                if (shiftHeld) {
                                    for (const it of draggedItems) {
                                        it.dragging = false;
                                        it.smoothMove = true;
                                        if (startPositions[it.name]) {
                                            it.targetX = startPositions[it.name].x;
                                            it.targetY = startPositions[it.name].y;
                                        }
                                    }
                                    DesktopIcons.copyItemsToFolder(paths, dest);
                                } else {
                                    for (const it of draggedItems) {
                                        it.dragging = false;
                                        it.targetX = hitTarget.targetX;
                                        it.targetY = hitTarget.targetY;
                                        it.absorbed = true;
                                    }
                                    DesktopIcons.moveItemsToFolder(paths, dest);
                                }
                                return;
                            }

                            // 2. Single-icon swap when dropped onto another icon (or folder with Alt)
                            if (draggedItems.length === 1 && hitTarget) {
                                const src = draggedItems[0];
                                const srcStart = startPositions[src.name];
                                const dstX = hitTarget.targetX;
                                const dstY = hitTarget.targetY;
                                src.dragging = false;
                                src.smoothMove = true;
                                hitTarget.smoothMove = true;
                                src.targetX = dstX;
                                src.targetY = dstY;
                                hitTarget.targetX = srcStart.x;
                                hitTarget.targetY = srcStart.y;
                                const updates = {};
                                updates[src.name] = { x: dstX, y: dstY };
                                updates[hitTarget.name] = { x: srcStart.x, y: srcStart.y };
                                ShellState.setDesktopIconPositions(updates);
                                return;
                            }

                            // 3. Normal drop (grid-snapped or free)
                            const updates = {};
                            const claimed = [];
                            for (let i = 0; i < draggedItems.length; i++) {
                                const it = draggedItems[i];
                                it.dragging = false;
                                it.smoothMove = true;
                                const snapped = root.snapIconPosFree(it.targetX, it.targetY, draggedNames, claimed);
                                it.targetX = snapped.x;
                                it.targetY = snapped.y;
                                updates[it.name] = snapped;
                                const cc = Math.round((snapped.x - root.gridOriginX) / root.gridStepX);
                                const cr = Math.round((snapped.y - root.gridOriginY) / root.gridStepY);
                                claimed.push(cc + "," + cr);
                            }
                            ShellState.setDesktopIconPositions(updates);
                        }

                        onDoubleClicked: mouse => {
                            if (mouse.button === Qt.LeftButton) {
                                DesktopIcons.openItem({
                                    path: iconBox.path,
                                    isDesktop: iconBox.isDesktop,
                                    execCmd: iconBox.execCmd
                                });
                            }
                        }
                    }
                }
                }
            }
        }

        // Small "Move" / "Copy" tooltip pill when dragging over a folder
        Rectangle {
            z: 40
            visible: root.dropFolderName.length > 0 && root.dropActionLabel.length > 0
            x: Math.max(8, Math.min(desktopWin.width - width - 8, root.dropTipX - width / 2))
            y: Math.max(4, root.dropTipY)
            height: 24
            width: dropTipTxt.implicitWidth + 16
            radius: 12
            color: Theme.primary
            border.width: 1
            border.color: Theme.glassBorder

            Text {
                id: dropTipTxt
                anchors.centerIn: parent
                text: root.dropActionLabel
                color: Theme.fgPrimary
                font.family: Theme.fontSans
                font.pixelSize: 11
                font.weight: Font.DemiBold
            }
        }
    }

    // Animated M3E right-click context menu
    PanelWindow {
        id: ctxWin
        screen: root.modelData
        visible: root.menuWindowVisible

        anchors { top: true; bottom: true; left: true; right: true }
        exclusiveZone: 0
        color: "transparent"

        WlrLayershell.namespace: "expressive-shade"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.menuOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        MouseArea {
            anchors.fill: parent
            onClicked: root.closeContextMenu()
        }

        Rectangle {
            id: ctxCard
            readonly property bool openLeft: (root.menuX + width + 10) > ctxWin.width
            readonly property bool openUp: (root.menuY + height + 10) > ctxWin.height

            x: openLeft
                ? Math.max(10, root.menuX - width)
                : Math.min(ctxWin.width - width - 10, root.menuX)
            y: openUp
                ? Math.max(42, root.menuY - height)
                : Math.min(ctxWin.height - height - 10, root.menuY)
            width: 224
            height: ctxCol.implicitHeight + 12
            radius: 18
            color: Theme.glassSurfaceHigh
            border.width: 1
            border.color: Theme.glassBorder
            clip: true

            transformOrigin: openLeft
                ? (openUp ? Item.BottomRight : Item.TopRight)
                : (openUp ? Item.BottomLeft : Item.TopLeft)
            state: root.menuOpen ? "open" : "closed"
            opacity: 0.0
            scale: 0.88
            transform: Translate { id: ctxTranslate; y: ctxCard.openUp ? 8 : -8 }

            states: [
                State {
                    name: "open"
                    PropertyChanges { target: ctxCard; opacity: 1.0; scale: 1.0 }
                    PropertyChanges { target: ctxTranslate; y: 0 }
                },
                State {
                    name: "closed"
                    PropertyChanges { target: ctxCard; opacity: 0.0; scale: 0.88 }
                    PropertyChanges { target: ctxTranslate; y: ctxCard.openUp ? 8 : -8 }
                }
            ]

            transitions: [
                Transition {
                    from: "closed"; to: "open"
                    ParallelAnimation {
                        NumberAnimation { target: ctxCard; property: "opacity"; from: 0.0; to: 1.0; duration: 45; easing.type: Easing.OutQuad }
                        SpringAnimation { target: ctxCard; property: "scale"; spring: 8.5; damping: 0.42; epsilon: 0.004 }
                        SpringAnimation { target: ctxTranslate; property: "y"; spring: 8.5; damping: 0.42; epsilon: 0.004 }
                    }
                },
                Transition {
                    from: "open"; to: "closed"
                    ParallelAnimation {
                        NumberAnimation { target: ctxCard; property: "opacity"; duration: 100; easing.type: Easing.OutQuad }
                        NumberAnimation { target: ctxCard; property: "scale"; duration: 110; easing.type: Easing.InCubic }
                        NumberAnimation { target: ctxTranslate; property: "y"; duration: 110; easing.type: Easing.InCubic }
                    }
                }
            ]

            focus: root.menuOpen
            Keys.onEscapePressed: root.closeContextMenu()

            MouseArea { anchors.fill: parent }

            Column {
                id: ctxCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 6
                spacing: 2

                Repeater {
                    model: root.menuItem ? [
                        { id: "open",    icon: "󰏌", label: root.selectedNames.length > 1 ? ("Open (" + root.selectedNames.length + ")") : "Open", danger: false, checked: false },
                        { id: "folder",  icon: "󰉋", label: "Open Desktop folder", danger: false, checked: false },
                        { id: "refresh", icon: "󰑐", label: "Refresh", danger: false, checked: false },
                        { id: "trash",   icon: "󰆴", label: root.selectedNames.length > 1 ? ("Move to Trash (" + root.selectedNames.length + ")") : "Move to Trash", danger: true, checked: false }
                    ] : [
                        { id: "folder",      icon: "󰉋", label: "Open Desktop folder", danger: false, checked: false },
                        { id: "refresh",     icon: "󰑐", label: "Refresh", danger: false, checked: false },
                        { id: "toggleIcons", icon: "󰀻", label: "Show desktop icons", danger: false, checked: ShellState.desktopIconsVisible },
                        { id: "toggleGrid",  icon: "󰋁", label: "Snap icons to grid", danger: false, checked: ShellState.desktopIconsSnapGrid },
                        { id: "editWidgets", icon: "󰖲", label: ShellState.editingDesktopWidgets ? "Done editing widgets" : "Edit desktop widgets", danger: false, checked: ShellState.editingDesktopWidgets }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        width: ctxCol.width
                        height: 36
                        radius: 12
                        color: rowM.containsMouse
                            ? (modelData.danger ? Theme.error : Theme.surfaceContainerHighest)
                            : "transparent"
                        Behavior on color { ColorAnimation { duration: Motion.fast } }

                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 10
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.icon
                                color: rowM.containsMouse && modelData.danger ? Theme.fgError : (modelData.danger ? Theme.error : Theme.fgSurface)
                                font.family: Theme.fontMono
                                font.pixelSize: 15
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                            }
                            Text {
                                width: parent.width - 46
                                elide: Text.ElideRight
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.label
                                color: rowM.containsMouse && modelData.danger ? Theme.fgError : Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                font.weight: Font.Medium
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                            }
                            Text {
                                visible: modelData.checked
                                anchors.verticalCenter: parent.verticalCenter
                                text: "󰄬"
                                color: Theme.primary
                                font.family: Theme.fontMono
                                font.pixelSize: 14
                            }
                        }

                        MouseArea {
                            id: rowM
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                const it = root.menuItem;
                                const sel = root.selectedNames.slice();
                                root.closeContextMenu();
                                if (modelData.id === "open") {
                                    const targets = (DesktopIcons.items || []).filter(x => sel.indexOf(x.name) !== -1);
                                    for (const t of (targets.length > 0 ? targets : [it])) DesktopIcons.openItem(t);
                                } else if (modelData.id === "folder") {
                                    DesktopIcons.openDesktopFolder();
                                } else if (modelData.id === "refresh") {
                                    DesktopIcons.refresh();
                                } else if (modelData.id === "toggleIcons") {
                                    ShellState.desktopIconsVisible = !ShellState.desktopIconsVisible;
                                } else if (modelData.id === "toggleGrid") {
                                    ShellState.desktopIconsSnapGrid = !ShellState.desktopIconsSnapGrid;
                                } else if (modelData.id === "editWidgets") {
                                    if (!ShellState.desktopWidgetsVisible) ShellState.desktopWidgetsVisible = true;
                                    ShellState.editingDesktopWidgets = !ShellState.editingDesktopWidgets;
                                } else if (modelData.id === "trash") {
                                    const targets = (DesktopIcons.items || []).filter(x => sel.indexOf(x.name) !== -1);
                                    for (const t of (targets.length > 0 ? targets : [it])) DesktopIcons.trashItem(t);
                                    root.selectedNames = [];
                                }
                            }
                        }
                    }
                }
            }
        }

    }

    // Animated Overflow Files Popup (click to open, or drag any item onto the desktop)
    PanelWindow {
        id: ovWin
        screen: root.modelData
        visible: root.overflowWindowVisible

        anchors { top: true; bottom: true; left: true; right: true }
        exclusiveZone: 0
        color: "transparent"

        WlrLayershell.namespace: "expressive-shade"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.overflowOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        property var draggingItem: null
        property real dragGhostX: 0
        property real dragGhostY: 0

        MouseArea {
            anchors.fill: parent
            onClicked: root.closeOverflowMenu()
        }

        Rectangle {
            id: ovCard
            readonly property real targetX: Math.max(12, Math.min(ovWin.width - width - 12, desktopWin.overflowX - width + root.cellW))
            readonly property real targetY: Math.max(42, Math.min(ovWin.height - height - 12, desktopWin.overflowY - height - 8))
            x: targetX
            y: targetY
            width: 248
            height: Math.min(340, ovCol.implicitHeight + 16)
            radius: 18
            color: Theme.glassSurfaceHigh
            border.width: 1
            border.color: Theme.glassBorder
            clip: true

            transformOrigin: Item.BottomRight
            state: root.overflowOpen ? "open" : "closed"
            opacity: 0.0
            scale: 0.88
            transform: Translate { id: ovTranslate; y: 8 }

            states: [
                State {
                    name: "open"
                    PropertyChanges { target: ovCard; opacity: ovWin.draggingItem ? 0.25 : 1.0; scale: 1.0 }
                    PropertyChanges { target: ovTranslate; y: 0 }
                },
                State {
                    name: "closed"
                    PropertyChanges { target: ovCard; opacity: 0.0; scale: 0.88 }
                    PropertyChanges { target: ovTranslate; y: 8 }
                }
            ]

            transitions: [
                Transition {
                    from: "closed"; to: "open"
                    ParallelAnimation {
                        NumberAnimation { target: ovCard; property: "opacity"; from: 0.0; to: 1.0; duration: 45; easing.type: Easing.OutQuad }
                        SpringAnimation { target: ovCard; property: "scale"; spring: 8.5; damping: 0.42; epsilon: 0.004 }
                        SpringAnimation { target: ovTranslate; property: "y"; spring: 8.5; damping: 0.42; epsilon: 0.004 }
                    }
                },
                Transition {
                    from: "open"; to: "closed"
                    ParallelAnimation {
                        NumberAnimation { target: ovCard; property: "opacity"; duration: 100; easing.type: Easing.OutQuad }
                        NumberAnimation { target: ovCard; property: "scale"; duration: 110; easing.type: Easing.InCubic }
                        NumberAnimation { target: ovTranslate; property: "y"; duration: 110; easing.type: Easing.InCubic }
                    }
                }
            ]

            focus: root.overflowOpen
            Keys.onEscapePressed: root.closeOverflowMenu()

            MouseArea { anchors.fill: parent }

            Column {
                id: ovCol
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 8
                spacing: 6

                Row {
                    width: parent.width
                    spacing: 6
                    Text {
                        width: parent.width - openDirBtn.width - 6
                        anchors.verticalCenter: parent.verticalCenter
                        text: desktopWin.overflowCount + " hidden on desktop"
                        color: Theme.fgSurfaceVariant
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: Font.DemiBold
                    }
                    Rectangle {
                        id: openDirBtn
                        height: 22; width: openDirTxt.implicitWidth + 12; radius: 11
                        color: odM.containsMouse ? Theme.primary : Theme.surfaceContainerHighest
                        Behavior on color { ColorAnimation { duration: Motion.fast } }
                        Text { id: openDirTxt; anchors.centerIn: parent; text: "Folder"; color: odM.containsMouse ? Theme.fgPrimary : Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 10; font.weight: Font.Medium }
                        MouseArea { id: odM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.closeOverflowMenu(); DesktopIcons.openDesktopFolder(); } }
                    }
                }

                ListView {
                    id: ovListView
                    width: parent.width
                    height: Math.min(280, contentHeight)
                    clip: true
                    spacing: 3
                    model: root.overflowItems
                    interactive: false
                    boundsBehavior: Flickable.StopAtBounds

                    WheelHandler {
                        onWheel: event => {
                            const maxY = Math.max(0, ovListView.contentHeight - ovListView.height);
                            ovListView.contentY = Math.max(0, Math.min(maxY, ovListView.contentY - event.angleDelta.y * 0.6));
                        }
                    }

                    delegate: Rectangle {
                        id: ovRow
                        required property var modelData
                        width: ListView.view.width
                        height: 36
                        radius: 10
                        color: ovRowM.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                        Behavior on color { ColorAnimation { duration: Motion.fast } }

                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 8

                            Image {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 22; height: 22
                                source: modelData.iconSource || ""
                                fillMode: modelData.isThumb ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                                smooth: true
                            }

                            Text {
                                width: parent.width - 36
                                anchors.verticalCenter: parent.verticalCenter
                                elide: Text.ElideRight
                                text: modelData.label
                                color: Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                font.weight: Font.Medium
                            }
                        }

                        MouseArea {
                            id: ovRowM
                            anchors.fill: parent
                            hoverEnabled: true
                            preventStealing: true
                            cursorShape: ovWin.draggingItem === modelData ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                            property real pressX: 0
                            property real pressY: 0
                            property bool moved: false

                            onPressed: mouse => {
                                const pt = mapToItem(ovWin.contentItem, mouse.x, mouse.y);
                                pressX = pt.x; pressY = pt.y;
                                moved = false;
                            }
                            onPositionChanged: mouse => {
                                if (!pressed) return;
                                const pt = mapToItem(ovWin.contentItem, mouse.x, mouse.y);
                                if (!moved && Math.hypot(pt.x - pressX, pt.y - pressY) < 6) return;
                                moved = true;
                                ovWin.draggingItem = modelData;
                                ovWin.dragGhostX = pt.x - root.cellW / 2;
                                ovWin.dragGhostY = pt.y - root.cellH / 2;
                            }
                            onReleased: mouse => {
                                if (moved && ovWin.draggingItem) {
                                    const pt = mapToItem(ovWin.contentItem, mouse.x, mouse.y);
                                    const dropX = pt.x - root.cellW / 2;
                                    const dropY = pt.y - root.cellH / 2;
                                    const item = ovWin.draggingItem;
                                    ovWin.draggingItem = null;
                                    root.closeOverflowMenu();

                                    // Place into target slot (if slot is occupied, displace that icon into overflow)
                                    const maxX = Math.max(root.gridOriginX, desktopWin.width - root.cellW - 8);
                                    const maxY = Math.max(root.gridOriginY, desktopWin.height - root.cellH - 8);
                                    let nx = Math.max(8, Math.min(maxX, Math.round(dropX)));
                                    let ny = Math.max(4, Math.min(maxY, Math.round(dropY)));
                                    if (ShellState.desktopIconsSnapGrid) {
                                        const c = Math.max(0, Math.round((nx - root.gridOriginX) / root.gridStepX));
                                        const r = Math.max(0, Math.round((ny - root.gridOriginY) / root.gridStepY));
                                        nx = Math.min(maxX, root.gridOriginX + c * root.gridStepX);
                                        ny = Math.min(maxY, root.gridOriginY + r * root.gridStepY);
                                        for (let i = 0; i < iconModel.count; i++) {
                                            const row = iconModel.get(i);
                                            if (Math.abs(row.ix - nx) < root.gridStepX * 0.5 && Math.abs(row.iy - ny) < root.gridStepY * 0.5) {
                                                ShellState.removeDesktopIconPos(row.name);
                                                if (root.displacedNames.indexOf(row.name) === -1) {
                                                    root.displacedNames = [...root.displacedNames, row.name];
                                                }
                                                break;
                                            }
                                        }
                                    }
                                    root.displacedNames = root.displacedNames.filter(n => n !== item.name);
                                    ShellState.setDesktopIconPos(item.name, nx, ny);
                                    root.selectedNames = [item.name];
                                    return;
                                }
                                ovWin.draggingItem = null;
                            }
                            onDoubleClicked: {
                                root.closeOverflowMenu();
                                DesktopIcons.openItem(modelData);
                            }
                        }
                    }
                }
            }
        }

        // Wiggly drag ghost when dragging an item out of the overflow list onto the desktop
        Rectangle {
            visible: ovWin.draggingItem !== null
            x: ovWin.dragGhostX
            y: ovWin.dragGhostY
            width: root.cellW
            height: root.cellH
            radius: Theme.radiusMedium
            color: Theme.alpha(Theme.primaryContainer, 0.72)
            border.width: 1
            border.color: Theme.primary

            Behavior on x { SpringAnimation { spring: 10.8; damping: 0.37; epsilon: 0.45 } }
            Behavior on y { SpringAnimation { spring: 10.8; damping: 0.37; epsilon: 0.45 } }

            Column {
                anchors.fill: parent
                anchors.margins: 6
                spacing: 5
                Image {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: root.imgSize; height: root.imgSize
                    source: ovWin.draggingItem ? (ovWin.draggingItem.iconSource || "") : ""
                    fillMode: (ovWin.draggingItem && ovWin.draggingItem.isThumb) ? Image.PreserveAspectCrop : Image.PreserveAspectFit
                    smooth: true
                }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    text: ovWin.draggingItem ? ovWin.draggingItem.label : ""
                    color: "#FFFFFF"
                    font.family: Theme.fontSans
                    font.pixelSize: root.labelSize
                    font.weight: Font.Medium
                }
            }
        }

    }
}
