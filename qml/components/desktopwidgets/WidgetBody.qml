import QtQuick
import "../../theme"
import ".."

ClippingRect {
    id: card
    required property var widgetData
    property bool editMode: false
    property bool selected: false
    property bool barsRevealed: true
    signal requestEdit()

    readonly property string wUid: widgetData.uid || ""
    readonly property string wType: widgetData.type || "clock"
    readonly property bool isPluginWidget: String(wType).startsWith("plugin:")
    readonly property var pluginSlotInfo: {
        if (!isPluginWidget) return null;
        const parts = String(wType).slice(7).split(":");
        if (parts.length !== 2) return { available: false, width: 0, height: 0 };
        const items = (Core.plugins && Core.plugins.items) ? Core.plugins.items : null;
        const rec = items ? items[parts[0]] : null;
        if (!rec || rec.status !== "ok" || !rec.widgetSlots) return { available: false, width: 0, height: 0 };
        for (let i = 0; i < rec.widgetSlots.length; i++) {
            const ws = rec.widgetSlots[i];
            if (String(ws.id || "") === parts[1]) {
                return {
                    available: true,
                    width: Math.max(80, Number(ws.width || 244)),
                    height: Math.max(60, Number(ws.height || 136))
                };
            }
        }
        return { available: false, width: 0, height: 0 };
    }
    readonly property bool isAvailable: !isPluginWidget || Boolean(pluginSlotInfo && pluginSlotInfo.available)

    readonly property var sm: Core.sysmon || ({})
    readonly property var bat: Core.battery || ({})
    readonly property var pwr: Core.power || ({})
    readonly property var net: Core.network || ({})
    readonly property var bt: Core.bluetooth || ({})
    readonly property var aud: Core.audio || ({})
    readonly property var notif: Core.notifications || ({})
    readonly property var cal: Core.calendar || ({})
    readonly property int warnPct: (Core.config && Core.config.batteryWarnThreshold !== undefined) ? Number(Core.config.batteryWarnThreshold) : 20

    function formatRate(kbps) {
        const v = Number(kbps || 0);
        if (v >= 1024) return (v / 1024).toFixed(1) + " MB/s";
        return v.toFixed(1) + " kB/s";
    }

    function todayEvents() {
        const now = new Date();
        const key = now.getFullYear() + "-" + String(now.getMonth() + 1).padStart(2, "0") + "-" + String(now.getDate()).padStart(2, "0");
        const list = (cal && cal.events) ? cal.events : [];
        const out = [];
        for (let i = 0; i < list.length && out.length < 3; i++) {
            if (list[i].date === key) out.push(list[i]);
        }
        return out;
    }

    function sourceForType(t) {
        if (String(t || "").startsWith("plugin:")) return "../plugins/PluginWidgetSlot.qml";
        switch (t) {
        case "clock": return "ClockActionsWidget.qml";
        case "sysmon": return "SysmonWidget.qml";
        case "media": return "NowPlayingWidget.qml";
        case "agenda": return "AgendaWidget.qml";
        case "battery": return "BatteryWidget.qml";
        case "quicktoggles": return "QuickTogglesWidget.qml";
        case "storage": return "StorageWidget.qml";
        case "audio": return "AudioWidget.qml";
        case "mediacard": return "StylizedMediaWidget.qml";
        case "calendar": return "FullCalendarWidget.qml";
        case "clock_digital": return "DigitalClockWidget.qml";
        case "clock_analog": return "AnalogClockWidget.qml";
        case "notifications": return "NotificationsFeedWidget.qml";
        default: return "ClockActionsWidget.qml";
        }
    }

    function propsForType(t) {
        if (String(t || "").startsWith("plugin:")) {
            return { slotTypeRef: card.wType, instanceUid: card.wUid, editMode: card.editMode };
        }
        switch (t) {
        case "clock":
        case "media":
        case "calendar":
            return { editMode: card.editMode };
        case "mediacard":
            return { editMode: card.editMode, barsRevealed: card.barsRevealed, cardVisible: card.visible };
        case "clock_analog":
            return { cardVisible: card.visible };
        case "notifications":
            return { active: true, editMode: card.editMode };
        default:
            return { card: card };
        }
    }

    function mountBody() {
        bodyLoader.setSource(card.sourceForType(card.wType), card.propsForType(card.wType));
    }

    function syncBodyProps() {
        const it = bodyLoader.item;
        if (!it) return;
        if (it.editMode !== undefined) it.editMode = card.editMode;
        if (it.barsRevealed !== undefined) it.barsRevealed = card.barsRevealed;
        if (it.cardVisible !== undefined) it.cardVisible = card.visible;
    }

    onWTypeChanged: mountBody()
    onEditModeChanged: syncBodyProps()
    onBarsRevealedChanged: syncBodyProps()
    onVisibleChanged: syncBodyProps()
    Component.onCompleted: mountBody()

    visible: isAvailable
    width: isPluginWidget
        ? (pluginSlotInfo ? pluginSlotInfo.width : 0)
        : (wType === "mediacard" ? 340
            : ((wType === "notifications" || wType === "quicktoggles") ? 286
                : ((wType === "media" || wType === "calendar") ? 268
                    : (wType === "clock_analog" ? 208 : 244))))
    height: isPluginWidget
        ? (pluginSlotInfo ? pluginSlotInfo.height : 0)
        : (wType === "clock" ? 286
            : (wType === "calendar" ? 266
                : (wType === "notifications" ? 216
                    : (wType === "clock_analog" ? 208
                        : (wType === "agenda" ? 186
                            : (wType === "mediacard" ? 174
                                : (wType === "sysmon" ? 148
                                    : ((wType === "storage" || wType === "quicktoggles") ? 144
                                        : (wType === "battery" ? 112
                                            : (wType === "clock_digital" ? 124 : 136))))))))))
    radius: Theme.radiusExtraLarge
    color: Theme.glassSurface
    border.width: editMode ? (selected ? 2 : 1.2) : 1
    border.color: editMode ? (selected ? Theme.primary : Theme.alpha(Theme.primary, 0.45)) : Theme.glassBorder
    contentUnderBorder: false
    Behavior on color { ColorAnimation { duration: Motion.medium } }
    Behavior on border.color { ColorAnimation { duration: Motion.fast } }

    TapHandler {
        enabled: !card.editMode
        acceptedButtons: Qt.RightButton
        onTapped: card.requestEdit()
    }

    // Single on-demand Loader: parses and instantiates ONLY this widget's QML file.
    Loader {
        id: bodyLoader
        anchors.fill: parent
        onLoaded: card.syncBodyProps()
    }
}
