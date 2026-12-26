import QtQuick
import QtQuick.Layouts
import "../../theme"

// Renders a single top-bar plugin slot (`"plugin:<pluginId>:<slotId>"`):
// - Missing/disabled/invalid plugin: silently hidden (`barShown: false`).
// - Custom QML `entry`: loaded safely inside `Loader` with error fallback badge.
// - Data-only slot (no `entry`): built-in M3E pill template driven by `api.data` (+ optional `onClick`).
// - Optional `popupEntry`: routed through the shell's shared `TopMorphShade` for identical chrome,
//   spring animations, and seamless morphing with built-in shades.
Item {
    id: root

    required property string slotRef
    required property var topBarRef

    readonly property var parsed: {
        const s = String(slotRef || "");
        if (!s.startsWith("plugin:")) return { pluginId: "", slotId: "" };
        const parts = s.slice(7).split(":");
        if (parts.length !== 2) return { pluginId: "", slotId: "" };
        return { pluginId: parts[0], slotId: parts[1] };
    }

    readonly property bool isDataTemplate: host.isAvailable && host.entryUrl.length === 0
    readonly property bool hasCustomEntry: host.isAvailable && host.entryUrl.length > 0
    readonly property bool hasPopup: host.isAvailable && host.popupUrl.length > 0
    readonly property bool dataVisible: {
        const d = host.api.data;
        return (d && d.visible !== undefined) ? Boolean(d.visible) : true;
    }
    readonly property bool barShown: host.isAvailable && (hasCustomEntry ? true : dataVisible)
    readonly property bool loadFailed: hasCustomEntry && customLoader.status === Loader.Error
    readonly property bool isBottomBar: Boolean(topBarRef && topBarRef.isBottomBar)
    readonly property bool popupOpen: Boolean(topBarRef && topBarRef.activeOverlay === slotRef)

    property string _loadError: ""

    function anchorCenterX() {
        const pt = root.mapToItem(null, root.width / 2, 0);
        return pt.x;
    }

    function showTooltip(text) {
        if (!root.topBarRef || root.popupOpen) return;
        const msg = String(text || "");
        if (msg.length === 0) {
            root.hideTooltip(true);
            return;
        }
        root.topBarRef.tooltipRequested(
            msg,
            root.anchorCenterX(),
            root.isBottomBar,
            Math.max(Number(root.topBarRef.height || 0), Number(root.topBarRef.barHeight || 34))
        );
    }

    function hideTooltip(immediate) {
        if (!root.topBarRef) return;
        root.topBarRef.tooltipDismissed(Boolean(immediate));
    }

    function openPopup() {
        root.hideTooltip(true);
        if (!root.hasPopup || !root.topBarRef) return;
        root.topBarRef.openPluginPopup(root.slotRef, host.popupUrl, host.api, root.anchorCenterX(), host.reloadSeq);
    }

    function togglePopup() {
        root.hideTooltip(true);
        if (!root.hasPopup || !root.topBarRef) return;
        root.topBarRef.togglePluginPopup(root.slotRef, host.popupUrl, host.api, root.anchorCenterX(), host.reloadSeq);
    }

    function closePopup() {
        if (root.topBarRef && root.topBarRef.activeOverlay === root.slotRef) {
            root.topBarRef.closeOverlay();
        }
    }

    function runTemplateClick() {
        if (root.hasPopup) {
            root.togglePopup();
            return;
        }
        if (host.onClickArgs && host.onClickArgs.length > 0) {
            host.api.run(host.onClickArgs);
        }
    }

    function toneBg(tone) {
        switch (String(tone || "default")) {
        case "primary": return Theme.primaryContainer;
        case "secondary": return Theme.secondaryContainer;
        case "tertiary": return Theme.alpha(Theme.tertiary, 0.24);
        case "error": return Theme.alpha(Theme.error, 0.24);
        default: return Theme.alpha(Theme.surfaceContainer, Theme.darkMode ? 0.62 : 0.74);
        }
    }

    function toneFg(tone) {
        switch (String(tone || "default")) {
        case "primary": return Theme.fgPrimaryContainer;
        case "secondary": return Theme.fgSecondaryContainer;
        case "tertiary": return Theme.tertiary;
        case "error": return Theme.error;
        default: return Theme.fgSurface;
        }
    }

    readonly property bool contentReady: barShown && (loadFailed || !hasCustomEntry || Boolean(customLoader.item))
    readonly property real targetWidth: !barShown
        ? 0
        : (loadFailed
            ? errorPill.implicitWidth
            : (hasCustomEntry
                ? (customLoader.item ? Math.max(0, customLoader.item.implicitWidth) : 0)
                : templatePill.implicitWidth))

    Layout.preferredHeight: 26
    Layout.preferredWidth: targetWidth
    implicitWidth: targetWidth
    implicitHeight: 26
    opacity: contentReady ? 1.0 : 0.0
    scale: contentReady ? 1.0 : 0.85
    clip: !contentReady || Math.abs(width - targetWidth) > 1

    Behavior on Layout.preferredWidth { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping; epsilon: 0.5 } }
    Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
    Behavior on scale { SpringAnimation { spring: Motion.popSpring; damping: Motion.popDamping; epsilon: 0.01 } }

    PluginHost {
        id: host
        pluginId: root.parsed.pluginId
        slotId: root.parsed.slotId
        slotType: "bar"
        instanceId: root.slotRef
        barPosition: root.isBottomBar ? "bottom" : "top"
        barHeight: root.topBarRef ? Number(root.topBarRef.barHeight || 34) : 34
        surfaceMode: root.topBarRef ? String(root.topBarRef.barPillSurfaceMode || "default") : "default"
        pillRadius: root.topBarRef ? Number(root.topBarRef.barPillRadius || Theme.radiusPill) : Theme.radiusPill
        popupOpen: root.popupOpen
        popupOpenFn: function() { root.openPopup(); }
        popupCloseFn: function() { root.closePopup(); }
        tooltipShowFn: function(text) { root.showTooltip(text); }
        tooltipHideFn: function(immediate) { root.hideTooltip(immediate); }
    }

    function reloadCustomEntry() {
        if (!root.hasCustomEntry) {
            customLoader.source = "";
            root._loadError = "";
        } else {
            root._loadError = "";
            customLoader.setSource(host.entryUrl + "?r=" + host.reloadSeq, { api: host.api });
        }
        if (root.hasPopup && root.popupOpen) {
            root.openPopup();
        }
    }

    Connections {
        target: host
        function onEntryUrlChanged() { root.reloadCustomEntry(); }
        function onPopupUrlChanged() { root.reloadCustomEntry(); }
        function onReloadSeqChanged() { root.reloadCustomEntry(); }
        function onIsAvailableChanged() {
            if (!host.isAvailable && root.popupOpen) root.closePopup();
            root.reloadCustomEntry();
        }
    }

    Component.onCompleted: reloadCustomEntry()

    Loader {
        id: customLoader
        asynchronous: true
        anchors.fill: parent
        visible: root.hasCustomEntry && !root.loadFailed
        onStatusChanged: {
            if (status === Loader.Error) {
                const msg = sourceComponent ? sourceComponent.errorString() : "QML load error";
                root._loadError = msg || "QML load error";
                console.warn("Plugin bar load failed (" + root.slotRef + "):", root._loadError);
            }
        }
    }

    // Built-in M3E pill template for data-only plugins
    Rectangle {
        id: templatePill
        anchors.verticalCenter: parent.verticalCenter
        visible: root.isDataTemplate && root.dataVisible
        height: 26
        implicitWidth: tplRow.implicitWidth + 16
        width: implicitWidth
        radius: root.topBarRef ? root.topBarRef.barPillRadius : Theme.radiusPill
        readonly property string tone: host.api.error.length > 0
            ? "error"
            : String((host.api.data && host.api.data.tone) || "default")
        readonly property bool clickable: root.hasPopup || (host.onClickArgs && host.onClickArgs.length > 0)
        color: root.topBarRef
            ? root.topBarRef.pillBgColor(root.slotRef, root.toneBg(tone), "filled")
            : root.toneBg(tone)
        border.width: root.topBarRef ? root.topBarRef.pillBorderWidth(root.slotRef, "filled") : 1
        border.color: root.topBarRef
            ? root.topBarRef.pillBorderColor(root.slotRef, Theme.glassBorder, "filled")
            : Theme.glassBorder
        Behavior on color { ColorAnimation { duration: Motion.fast } }

        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: root.toneFg(templatePill.tone)
            opacity: (templatePill.clickable && tplHover.hovered) ? 0.10 : 0.0
            Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
        }

        RowLayout {
            id: tplRow
            anchors.centerIn: parent
            spacing: 6

            Text {
                visible: host.api.error.length > 0 || String((host.api.data && host.api.data.icon) || "").length > 0
                text: host.api.error.length > 0 ? "󰀦" : String((host.api.data && host.api.data.icon) || "")
                color: root.toneFg(templatePill.tone)
                font.family: Theme.fontMono
                font.pixelSize: 12
            }

            Text {
                text: {
                    const d = host.api.data || {};
                    if (d.text !== undefined && String(d.text).length > 0) return String(d.text);
                    return String(host.api.meta.slotName || host.api.meta.name || root.parsed.pluginId);
                }
                color: root.topBarRef
                    ? root.topBarRef.pillFgColor(root.slotRef, root.toneFg(templatePill.tone), "filled")
                    : root.toneFg(templatePill.tone)
                font.family: Theme.fontSans
                font.pixelSize: 12
                font.weight: Font.DemiBold
            }
        }

        MouseArea {
            anchors.fill: parent
            enabled: templatePill.clickable
            cursorShape: templatePill.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.runTemplateClick()
        }

        HoverHandler {
            id: tplHover
            onHoveredChanged: {
                if (hovered && !root.popupOpen) {
                    const msg = host.api.error.length > 0
                        ? (host.api.meta.name + ": " + host.api.error)
                        : String((host.api.data && host.api.data.tooltip) || "");
                    if (msg.length > 0) root.showTooltip(msg);
                } else {
                    root.hideTooltip(false);
                }
            }
        }
    }

    // Error fallback badge when custom QML fails to load
    Rectangle {
        id: errorPill
        anchors.verticalCenter: parent.verticalCenter
        visible: root.loadFailed
        height: 26
        implicitWidth: errRow.implicitWidth + 14
        width: implicitWidth
        radius: root.topBarRef ? root.topBarRef.barPillRadius : Theme.radiusPill
        color: Theme.alpha(Theme.error, 0.22)
        border.width: 1
        border.color: Theme.alpha(Theme.error, 0.65)

        RowLayout {
            id: errRow
            anchors.centerIn: parent
            spacing: 5
            Text { text: "󰀦"; color: Theme.error; font.family: Theme.fontMono; font.pixelSize: 12 }
            Text {
                text: host.api.meta.name || root.parsed.pluginId
                color: Theme.error
                font.family: Theme.fontSans
                font.pixelSize: 11
                font.weight: Font.DemiBold
            }
        }

        HoverHandler {
            id: errHover
            onHoveredChanged: {
                if (hovered && root._loadError.length > 0) root.showTooltip(root._loadError);
                else root.hideTooltip(false);
            }
        }
    }
}
