import QtQuick
import Expressive 1.0
import "../theme"
import "desktopwidgets"

// M3 Expressive Desktop Widgets on the wallpaper layer:
// - Normal mode: ONE shared bottom-layer LayerWindow with multi-rect input mask
//   (cuts GPU/QQuickWindow/atlas overhead dramatically vs 1 window per widget).
// - Edit mode: fullscreen overlay editor with snap grid & floating toolbar.
QtObject {
    id: root

    // Emitted when the empty desktop is right-clicked (coordinates in the desktop layer's space)
    signal desktopMenuRequested(real x, real y)

    property bool editing: false
    readonly property var widgetsList: (Core.config && Core.config.desktopWidgets) ? Core.config.desktopWidgets : []
    readonly property bool widgetsVisible: Boolean(Core.config && Core.config.desktopWidgetsVisible)
    readonly property bool needsSysmon: {
        if (!widgetsVisible && !editing) return false;
        for (let i = 0; i < widgetsList.length; i++) {
            const t = String(widgetsList[i].type || "");
            if (t === "sysmon" || t === "storage") return true;
        }
        return false;
    }

    property bool _bootReady: false
    property bool _widgetsMounted: false
    property bool _sysmonRunning: false

    property Timer bootMountTimer: Timer {
        interval: 120
        running: true
        repeat: false
        onTriggered: {
            root._bootReady = true;
            if (root.widgetsVisible) root._widgetsMounted = true;
        }
    }

    function pluginWidgetSize(wType) {
        const s = String(wType || "");
        if (!s.startsWith("plugin:")) return null;
        const parts = s.slice(7).split(":");
        if (parts.length !== 2) return { w: 0, h: 0 };
        const items = (Core.plugins && Core.plugins.items) ? Core.plugins.items : null;
        const rec = items ? items[parts[0]] : null;
        if (!rec || rec.status !== "ok" || !rec.widgetSlots) return { w: 0, h: 0 };
        for (let i = 0; i < rec.widgetSlots.length; i++) {
            const ws = rec.widgetSlots[i];
            if (String(ws.id || "") === parts[1]) {
                return {
                    w: Math.max(80, Number(ws.width || 244)),
                    h: Math.max(60, Number(ws.height || 136))
                };
            }
        }
        return { w: 0, h: 0 };
    }

    function widgetSize(wType) {
        const ps = pluginWidgetSize(wType);
        if (ps !== null) return ps;
        const w = (wType === "mediacard") ? 340
            : ((wType === "notifications" || wType === "quicktoggles") ? 286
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

    readonly property var inputMaskRects: {
        if (!widgetsVisible || editing) return [];
        const out = [];
        for (let i = 0; i < widgetsList.length; i++) {
            const w = widgetsList[i];
            if (!w) continue;
            const sz = widgetSize(String(w.type || "clock"));
            if (sz.w <= 0 || sz.h <= 0) continue;
            out.push({
                x: Math.round(Number(w.x || 24)),
                y: Math.round(Number(w.y || 52)),
                width: sz.w,
                height: sz.h
            });
        }
        return out;
    }

    function startEditing() {
        if (!widgetsVisible) {
            Core.dispatch("config.set", { desktopWidgetsVisible: true });
        }
        editing = true;
    }

    function hitsWidget(px, py) {
        const rects = inputMaskRects;
        for (let i = 0; i < rects.length; i++) {
            const r = rects[i];
            if (px >= r.x && px <= r.x + r.width && py >= r.y && py <= r.y + r.height) return true;
        }
        return false;
    }

    onWidgetsVisibleChanged: {
        if (widgetsVisible) {
            unmountTimer.stop();
            if (_bootReady) _widgetsMounted = true;
            heapTrimTimer.restart();
        } else {
            editing = false;
            unmountTimer.restart();
            heapTrimTimer.restart();
        }
    }

    onEditingChanged: {
        if (editing && !_widgetsMounted && widgetsVisible) {
            bootMountTimer.stop();
            _bootReady = true;
            _widgetsMounted = true;
        }
        if (!editing) heapTrimTimer.restart();
    }

    onNeedsSysmonChanged: {
        if (needsSysmon && !_sysmonRunning) {
            _sysmonRunning = true;
            Core.dispatch("sysmon.widgetsStart");
        } else if (!needsSysmon && _sysmonRunning) {
            _sysmonRunning = false;
            Core.dispatch("sysmon.widgetsStop");
        }
    }

    Component.onCompleted: {
        if (needsSysmon) {
            _sysmonRunning = true;
            Core.dispatch("sysmon.widgetsStart");
        }
        heapTrimTimer.restart();
    }

    property Timer heapTrimTimer: Timer {
        interval: 1500
        repeat: false
        onTriggered: Core.trimHeap()
    }

    Component.onDestruction: {
        if (_sysmonRunning) {
            Core.dispatch("sysmon.widgetsStop");
        }
    }

    property Timer unmountTimer: Timer {
        interval: 220
        onTriggered: {
            if (!root.widgetsVisible) root._widgetsMounted = false;
        }
    }

    // One fullscreen bottom-layer surface: hosts all widgets and catches desktop right-clicks.
    property var hostWin: LayerWindow {
        id: sharedWin
        layerVisible: true
        anchorTop: true
        anchorBottom: true
        anchorLeft: true
        anchorRight: true
        exclusiveZone: 0
        layer: "bottom"
        keyboardFocus: "none"
        scope: "expressive-widget"

        MouseArea {
            anchors.fill: parent
            z: -1
            acceptedButtons: Qt.RightButton
            onClicked: mouse => {
                if (!root.hitsWidget(mouse.x, mouse.y)) {
                    root.desktopMenuRequested(mouse.x, mouse.y);
                }
            }
        }

        Repeater {
            model: (root._widgetsMounted && !root.editing) ? root.widgetsList : []

            delegate: WidgetBody {
                id: body
                required property var modelData
                required property int index

                property bool _entered: false
                property bool _animReady: false
                property bool _barsRevealed: false
                readonly property bool _showing: root.widgetsVisible && _entered
                property real slideY: _showing ? 0 : 14

                widgetData: modelData
                editMode: false
                barsRevealed: _barsRevealed
                x: Math.round(Number(modelData.x || 24))
                y: Math.round(Number(modelData.y || 52)) + slideY
                z: index
                opacity: _showing ? 1.0 : 0.0
                scale: _showing ? 1.0 : 0.88
                transformOrigin: Item.Center
                onRequestEdit: root.editing = true

                on_ShowingChanged: {
                    if (_showing) {
                        barsRevealTimer.restart();
                    } else {
                        barsRevealTimer.stop();
                        _barsRevealed = false;
                    }
                }

                Component.onCompleted: {
                    _animReady = true;
                    enterTimer.start();
                }

                Timer {
                    id: enterTimer
                    interval: 24 + Math.min(body.index, 6) * 38
                    running: false
                    onTriggered: body._entered = true
                }

                Timer {
                    id: barsRevealTimer
                    interval: 110
                    running: false
                    onTriggered: if (body._showing) body._barsRevealed = true
                }

                Behavior on opacity {
                    enabled: body._animReady
                    NumberAnimation {
                        duration: body._showing ? 220 : 150
                        easing.type: body._showing ? Easing.OutCubic : Easing.InQuad
                    }
                }
                Behavior on scale {
                    enabled: body._animReady
                    SpringAnimation {
                        spring: Motion.popSpring
                        damping: Motion.popDamping
                    }
                }
                Behavior on slideY {
                    enabled: body._animReady
                    SpringAnimation {
                        spring: Motion.popSpring
                        damping: Motion.popDamping
                    }
                }
            }
        }
    }

    property var editorLoader: Loader {
        active: root.widgetsVisible && root.editing
        sourceComponent: Component {
            DesktopWidgetEditor {
                active: true
                onDoneRequested: root.editing = false
            }
        }
    }
}
