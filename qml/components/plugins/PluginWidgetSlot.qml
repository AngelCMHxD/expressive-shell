import QtQuick
import QtQuick.Layouts
import "../../theme"

// Renders a single desktop widget plugin slot (`type: "plugin:<pluginId>:<slotId>"`).
// Supports custom QML `entry` (error-isolated inside Loader) and built-in M3E `"card"` template.
Item {
    id: root

    required property string slotTypeRef
    required property string instanceUid
    property bool editMode: false

    readonly property var parsed: {
        const s = String(slotTypeRef || "");
        if (!s.startsWith("plugin:")) return { pluginId: "", slotId: "" };
        const parts = s.slice(7).split(":");
        if (parts.length !== 2) return { pluginId: "", slotId: "" };
        return { pluginId: parts[0], slotId: parts[1] };
    }

    readonly property bool isAvailable: host.isAvailable
    readonly property bool hasCustomEntry: host.isAvailable && host.entryUrl.length > 0
    readonly property bool loadFailed: hasCustomEntry && customLoader.status === Loader.Error
    readonly property int slotWidth: (host.slotRecord && host.slotRecord.width) ? Number(host.slotRecord.width) : 244
    readonly property int slotHeight: (host.slotRecord && host.slotRecord.height) ? Number(host.slotRecord.height) : 136
    readonly property bool hasOnClick: Boolean(host.onClickArgs && host.onClickArgs.length > 0)

    property string _loadError: ""

    function toneAccent(tone) {
        switch (String(tone || "default")) {
        case "primary": return Theme.primary;
        case "secondary": return Theme.secondary;
        case "tertiary": return Theme.tertiary;
        case "error": return Theme.error;
        default: return Theme.primary;
        }
    }

    PluginHost {
        id: host
        pluginId: root.parsed.pluginId
        slotId: root.parsed.slotId
        slotType: "widget"
        instanceId: root.instanceUid
        widgetWidth: root.slotWidth
        widgetHeight: root.slotHeight
    }

    function reloadCustomEntry() {
        if (!root.hasCustomEntry) {
            customLoader.source = "";
            root._loadError = "";
            return;
        }
        root._loadError = "";
        const url = host.entryUrl + "?r=" + host.reloadSeq;
        customLoader.setSource(url, { api: host.api });
    }

    Connections {
        target: host
        function onEntryUrlChanged() { root.reloadCustomEntry(); }
        function onReloadSeqChanged() { root.reloadCustomEntry(); }
        function onIsAvailableChanged() { root.reloadCustomEntry(); }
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
                console.warn("Plugin widget load failed (" + root.slotTypeRef + "):", root._loadError);
            }
        }
    }

    // Built-in M3E card template for data-only plugins
    ColumnLayout {
        id: tplCard
        anchors.fill: parent
        anchors.margins: 16
        spacing: 8
        visible: host.isAvailable && !root.hasCustomEntry

        readonly property var d: host.api.data || ({})
        readonly property string tone: host.api.error.length > 0 ? "error" : String(d.tone || "default")

        RowLayout {
            Layout.fillWidth: true
            spacing: 6

            Text {
                visible: host.api.error.length > 0 || String(tplCard.d.icon || "").length > 0
                text: host.api.error.length > 0 ? "󰀦" : String(tplCard.d.icon || "")
                color: root.toneAccent(tplCard.tone)
                font.family: Theme.fontMono
                font.pixelSize: 14
            }

            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: String(host.api.meta.slotName || host.api.meta.name || root.parsed.pluginId)
                color: Theme.fgSurfaceVariant
                font.family: Theme.fontSans
                font.pixelSize: 12
                font.weight: Font.DemiBold
            }
        }

        Text {
            Layout.fillWidth: true
            elide: Text.ElideRight
            visible: String(tplCard.d.text || "").length > 0
            text: String(tplCard.d.text || "")
            color: host.api.error.length > 0 ? Theme.error : Theme.fgSurface
            font.family: Theme.fontSans
            font.pixelSize: 22
            font.weight: Font.DemiBold
        }

        Text {
            Layout.fillWidth: true
            elide: Text.ElideRight
            visible: String(tplCard.d.subtext || "").length > 0
            text: String(tplCard.d.subtext || "")
            color: Theme.fgSurfaceVariant
            font.family: Theme.fontSans
            font.pixelSize: 12
        }

        Repeater {
            model: (tplCard.d.items !== undefined && tplCard.d.items !== null) ? tplCard.d.items : []
            delegate: RowLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: 8
                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: String(modelData.label || "")
                    color: Theme.fgSurfaceVariant
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                }
                Text {
                    text: String(modelData.value || "")
                    color: Theme.fgSurface
                    font.family: Theme.fontSans
                    font.pixelSize: 11
                    font.weight: Font.DemiBold
                }
            }
        }

        Text {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            elide: Text.ElideRight
            visible: host.api.error.length > 0
            text: host.api.error
            color: Theme.error
            font.family: Theme.fontSans
            font.pixelSize: 10
        }

        Item { Layout.fillHeight: true }
    }

    MouseArea {
        anchors.fill: parent
        visible: host.isAvailable && !root.hasCustomEntry && root.hasOnClick && !root.editMode
        enabled: visible
        cursorShape: Qt.PointingHandCursor
        onClicked: host.api.run(host.onClickArgs)
    }

    // Error fallback card when custom QML fails to load
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 6
        visible: root.loadFailed

        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Text { text: "󰀦"; color: Theme.error; font.family: Theme.fontMono; font.pixelSize: 14 }
            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: String(host.api.meta.name || root.parsed.pluginId)
                color: Theme.error
                font.family: Theme.fontSans
                font.pixelSize: 12
                font.weight: Font.DemiBold
            }
        }

        Text {
            Layout.fillWidth: true
            Layout.fillHeight: true
            wrapMode: Text.WordWrap
            elide: Text.ElideRight
            text: root._loadError
            color: Theme.fgSurfaceVariant
            font.family: Theme.fontMono
            font.pixelSize: 10
        }
    }
}
