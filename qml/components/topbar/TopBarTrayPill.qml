import QtQuick
import QtQuick.Layouts
import "../../theme"

Row {
    id: trayRow
    property var topBarRef: null
    readonly property var cfg: Core.config || ({})
    readonly property int trayIconSize: cfg.trayIconSize !== undefined ? Number(cfg.trayIconSize) : 16
    readonly property bool barShown: trayModel.count > 0

    ListModel { id: trayModel }

    function syncTray() {
        const list = Core.tray || [];
        const nextKeys = {};
        for (let i = 0; i < list.length; i++) {
            nextKeys[String(list[i].key)] = true;
        }
        for (let i = trayModel.count - 1; i >= 0; i--) {
            if (!nextKeys[trayModel.get(i).itemKey]) {
                trayModel.remove(i);
            }
        }
        for (let target = 0; target < list.length; target++) {
            const it = list[target];
            const key = String(it.key || "");
            const src = it.hasPixmap
                ? ("image://expressive/tray/" + encodeURIComponent(key))
                : (it.iconName ? ("image://expressive/icon/" + encodeURIComponent(String(it.iconName))) : "");
            const label = String(it.title || "").trim()
                || String(it.id || "").trim()
                || String(it.service || "").trim();
            let cur = -1;
            for (let j = target; j < trayModel.count; j++) {
                if (trayModel.get(j).itemKey === key) {
                    cur = j;
                    break;
                }
            }
            if (cur === -1) {
                trayModel.insert(target, {
                    itemKey: key,
                    service: String(it.service || ""),
                    objectPath: String(it.objectPath || ""),
                    menuPath: String(it.menuPath || ""),
                    iconSource: src,
                    label: label
                });
            } else {
                if (cur !== target) trayModel.move(cur, target, 1);
                if (trayModel.get(target).iconSource !== src) {
                    trayModel.setProperty(target, "iconSource", src);
                }
                if (trayModel.get(target).label !== label) {
                    trayModel.setProperty(target, "label", label);
                }
            }
        }
    }

    Connections {
        target: Core
        function onTrayChanged() { trayRow.syncTray(); }
    }
    Component.onCompleted: syncTray()

    readonly property bool shown: trayModel.count > 0
    visible: opacity > 0.01 || Layout.preferredWidth > 1
    opacity: shown ? 1.0 : 0.0
    scale: shown ? 1.0 : 0.75
    Layout.preferredWidth: shown ? implicitWidth : 0
    clip: true
    spacing: 0
    Layout.alignment: Qt.AlignVCenter

    Behavior on Layout.preferredWidth { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping; epsilon: 0.5 } }
    Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
    Behavior on scale { SpringAnimation { spring: Motion.popSpring; damping: Motion.popDamping; epsilon: 0.01 } }
    move: Transition {
        NumberAnimation { properties: "x"; duration: Motion.medium; easing.type: Easing.OutCubic }
    }

    Repeater {
        model: trayModel

        delegate: Item {
            id: traySlot
            required property string itemKey
            required property string service
            required property string objectPath
            required property string menuPath
            required property string iconSource
            required property string label

            property bool entered: false
            Component.onCompleted: entered = true

            visible: opacity > 0.01 || width > 0.5
            width: entered ? (trayRow.trayIconSize + 11) : 0
            height: Math.max(22, trayRow.trayIconSize + 7)
            opacity: entered ? 1.0 : 0.0
            scale: entered ? 1.0 : 0.5
            clip: true

            Behavior on width { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping; epsilon: 0.5 } }
            Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
            Behavior on scale { SpringAnimation { spring: Motion.popSpring; damping: Motion.popDamping; epsilon: 0.01 } }

            Rectangle {
                id: trayBtn
                anchors.centerIn: parent
                width: Math.max(22, trayRow.trayIconSize + 6)
                height: Math.max(22, trayRow.trayIconSize + 6)
                radius: height / 2
                color: trayM.containsMouse ? Theme.alpha(Theme.surfaceContainerHigh, 0.75) : Theme.alpha(Theme.surfaceContainerHigh, 0.0)
                Behavior on color { ColorAnimation { duration: Motion.fast } }

                Image {
                    x: Math.round((parent.width - width) / 2)
                    y: Math.round((parent.height - height) / 2)
                    width: trayRow.trayIconSize
                    height: trayRow.trayIconSize
                    sourceSize.width: Math.max(1, Math.round(trayRow.trayIconSize * Screen.devicePixelRatio))
                    sourceSize.height: Math.max(1, Math.round(trayRow.trayIconSize * Screen.devicePixelRatio))
                    smooth: true
                    mipmap: true
                    source: traySlot.iconSource
                }

                MouseArea {
                    id: trayM
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onContainsMouseChanged: {
                        if (!trayRow.topBarRef) return;
                        if (containsMouse && traySlot.label.length > 0) {
                            const pt = trayBtn.mapToItem(null, trayBtn.width / 2, 0);
                            trayRow.topBarRef.tooltipRequested(
                                traySlot.label,
                                pt.x,
                                Boolean(trayRow.topBarRef.isBottomBar),
                                Math.max(Number(trayRow.topBarRef.height || 0), Number(trayRow.topBarRef.barHeight || 34))
                            );
                        } else {
                            trayRow.topBarRef.tooltipDismissed(false);
                        }
                    }
                    onClicked: mouse => {
                        if (trayRow.topBarRef) trayRow.topBarRef.tooltipDismissed(true);
                        if (mouse.button === Qt.RightButton && traySlot.menuPath.length > 0) {
                            const pt = trayBtn.mapToItem(null, trayBtn.width / 2, trayBtn.height);
                            Core.dispatch("tray.fetchMenu", {
                                key: traySlot.itemKey,
                                service: traySlot.service,
                                menuPath: traySlot.menuPath,
                                x: pt.x
                            });
                        } else {
                            Core.dispatch("tray.activate", {
                                service: traySlot.service,
                                objectPath: traySlot.objectPath
                            });
                        }
                    }
                }
            }
        }
    }
}
