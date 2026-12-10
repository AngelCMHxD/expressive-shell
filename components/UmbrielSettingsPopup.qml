import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import "../theme"
import "../services"

// Centered M3 Expressive Umbriel Compositor Configurator with Left Category Sidebar
PanelWindow {
    id: umbWin

    required property var modelData
    screen: modelData

    readonly property bool isOpen: ShellState.activeOverlay === "umbriel" && Umbriel.isOverlayOutput(modelData)
    property bool windowVisible: false
    property string activeCategory: "layout"
    property string displayedCategory: "layout"
    property int tabSlideDir: 1

    function switchCategory(nextId) {
        if (searchInput.text.length > 0) {
            searchInput.text = "";
            contentFlick.contentY = 0;
        }
        if (nextId === activeCategory) return;
        let oldIdx = 0, newIdx = 0;
        for (let i = 0; i < categories.length; i++) {
            if (categories[i].id === activeCategory) oldIdx = i;
            if (categories[i].id === nextId) newIdx = i;
        }
        tabSlideDir = newIdx >= oldIdx ? 1 : -1;
        activeCategory = nextId;
        pageSwitchAnim.restart();
    }

    readonly property var categories: [
        { id: "layout",   icon: "󰕰", label: "Layout" },
        { id: "looks",    icon: "󰏘", label: "Appearance" },
        { id: "effects",  icon: "󰂵", label: "Effects & Anim" },
        { id: "overview", icon: "󰕕", label: "Overview" },
        { id: "input",    icon: "󰌌", label: "Input & Focus" },
        { id: "binds",    icon: "󰌏", label: "Keybinds" },
        { id: "outputs",  icon: "󰍹", label: "Displays" },
        { id: "system",   icon: "󰒓", label: "System" }
    ]

    visible: windowVisible

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    margins {
        top: 34
        bottom: ShellState.dockMode === "off" ? 0 : (ShellState.dockMode === "popup" ? 74 : 54)
    }

    exclusiveZone: 0
    color: "transparent"

    WlrLayershell.namespace: "expressive-launcher"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: isOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Timer {
        id: closeHideTimer
        interval: 170
        onTriggered: {
            if (!umbWin.isOpen) umbWin.windowVisible = false;
        }
    }

    Timer {
        id: focusSearchTimer
        interval: 30
        repeat: false
        onTriggered: if (umbWin.isOpen) searchInput.forceActiveFocus()
    }

    onIsOpenChanged: {
        if (isOpen) {
            closeHideTimer.stop();
            windowVisible = true;
            card.state = "open";
            umbSettings.reload();
            searchInput.forceActiveFocus();
            focusSearchTimer.restart();
        } else {
            searchInput.text = "";
            card.state = "closed";
            closeHideTimer.restart();
        }
    }

    Item {
        id: rootFocus
        anchors.fill: parent
        focus: umbWin.isOpen
        Keys.onPressed: event => {
            if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_F && !umbSettings.recordingKeys) {
                searchInput.forceActiveFocus();
                searchInput.selectAll();
                event.accepted = true;
            }
        }
        Keys.onEscapePressed: {
            if (umbSettings.recordingKeys) {
                umbSettings.recordingKeys = false;
            } else if (searchInput.text.length > 0) {
                searchInput.text = "";
                searchInput.forceActiveFocus();
            } else {
                ShellState.closeOverlay();
            }
        }

        // Subtle scrim + click outside to close
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, umbWin.isOpen ? 0.34 : 0.0)
            Behavior on color { ColorAnimation { duration: Motion.fast } }
            MouseArea {
                anchors.fill: parent
                onClicked: ShellState.closeOverlay()
            }
        }

        // Centered M3 Expressive Settings Window
        ClippingRectangle {
            id: card
            anchors.centerIn: parent
            width: Math.min(820, parent.width - 80)
            height: Math.min(580, parent.height - 96)
            radius: 28
            color: Theme.glassSurface
            border.width: 1
            border.color: Theme.glassBorder

            state: "closed"
            states: [
                State {
                    name: "closed"
                    PropertyChanges { target: card; opacity: 0.0; scale: 0.94 }
                    PropertyChanges { target: cardTranslate; y: 14 }
                },
                State {
                    name: "open"
                    PropertyChanges { target: card; opacity: 1.0; scale: 1.0 }
                    PropertyChanges { target: cardTranslate; y: 0 }
                }
            ]

            transitions: [
                Transition {
                    to: "open"
                    ParallelAnimation {
                        NumberAnimation { target: card; property: "opacity"; duration: Motion.fast; easing.type: Easing.OutCubic }
                        SpringAnimation { target: card; property: "scale"; spring: 8.5; damping: 0.62; epsilon: 0.004 }
                        SpringAnimation { target: cardTranslate; property: "y"; spring: 8.5; damping: 0.62; epsilon: 0.2 }
                    }
                },
                Transition {
                    to: "closed"
                    ParallelAnimation {
                        NumberAnimation { target: card; property: "opacity"; duration: 130; easing.type: Easing.InCubic }
                        NumberAnimation { target: card; property: "scale"; duration: 140; easing.type: Easing.InCubic }
                        NumberAnimation { target: cardTranslate; property: "y"; duration: 140; easing.type: Easing.InCubic }
                    }
                }
            ]

            transform: Translate { id: cardTranslate; y: 14 }

            // Block click-through to backdrop
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
            }

            RowLayout {
                anchors.fill: parent
                spacing: 0

                // === LEFT CATEGORY SIDEBAR ===
                Rectangle {
                    Layout.preferredWidth: 204
                    Layout.fillHeight: true
                    topLeftRadius: 27
                    bottomLeftRadius: 27
                    topRightRadius: 0
                    bottomRightRadius: 0
                    color: Theme.alpha(Theme.surfaceContainerLow, 0.72)

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 10

                        // Sidebar title
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            Rectangle {
                                width: 34
                                height: 34
                                radius: 12
                                color: Theme.primaryContainer
                                Text {
                                    anchors.centerIn: parent
                                    text: "󰖲"
                                    color: Theme.fgPrimaryContainer
                                    font.family: Theme.fontMono
                                    font.pixelSize: 17
                                }
                            }

                            Column {
                                Layout.fillWidth: true
                                spacing: 0
                                Text {
                                    text: "Umbriel"
                                    color: Theme.fgSurface
                                    font.family: Theme.fontSans
                                    font.pixelSize: 14
                                    font.weight: Font.Bold
                                }
                                Text {
                                    text: "Compositor"
                                    color: Theme.fgSurfaceVariant
                                    font.family: Theme.fontSans
                                    font.pixelSize: 10
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            height: 1
                            color: Theme.alpha(Theme.outlineVariant, 0.45)
                        }

                        // Category list with gliding active pill
                        Item {
                            id: navList
                            Layout.fillWidth: true
                            implicitHeight: navCol.implicitHeight

                            readonly property int activeIndex: {
                                for (let i = 0; i < umbWin.categories.length; i++) {
                                    if (umbWin.categories[i].id === umbWin.activeCategory) return i;
                                }
                                return 0;
                            }
                            readonly property var activeItem: (navRep.count > activeIndex && navCol.height > 0)
                                ? navRep.itemAt(activeIndex)
                                : null

                            Rectangle {
                                x: 0
                                y: navList.activeItem ? navList.activeItem.y : 0
                                width: navList.width
                                height: navList.activeItem ? navList.activeItem.height : 38
                                radius: 14
                                color: Theme.primaryContainer
                                visible: navList.activeItem !== null

                                Behavior on y {
                                    enabled: umbWin.windowVisible
                                    SpringAnimation { spring: 10.0; damping: 0.70; epsilon: 0.4 }
                                }
                            }

                            Column {
                                id: navCol
                                width: parent.width
                                spacing: 4

                                Repeater {
                                    id: navRep
                                    model: umbWin.categories
                                    delegate: Rectangle {
                                        required property var modelData
                                        readonly property bool active: umbWin.activeCategory === modelData.id
                                        width: navCol.width
                                        height: 38
                                        radius: 14
                                        color: (!active && navM.containsMouse)
                                            ? Theme.alpha(Theme.surfaceContainerHighest, 0.65)
                                            : "transparent"
                                        Behavior on color { ColorAnimation { duration: Motion.fast } }

                                        RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 10
                                            spacing: 10

                                            Text {
                                                text: modelData.icon
                                                color: active ? Theme.fgPrimaryContainer : Theme.fgSurfaceVariant
                                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                                                font.family: Theme.fontMono
                                                font.pixelSize: 15
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                elide: Text.ElideRight
                                                text: modelData.label
                                                color: active ? Theme.fgPrimaryContainer : Theme.fgSurface
                                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                                                font.family: Theme.fontSans
                                                font.pixelSize: 12
                                                font.weight: active ? Font.DemiBold : Font.Medium
                                            }
                                        }

                                        MouseArea {
                                            id: navM
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: umbWin.switchCategory(modelData.id)
                                        }
                                    }
                                }
                            }
                        }

                        Item { Layout.fillHeight: true }

                        // Bottom sidebar utility
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 32
                            radius: 12
                            color: rawM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                            Row {
                                anchors.centerIn: parent
                                spacing: 6
                                Text { text: "󰈔"; color: Theme.fgSurface; font.family: Theme.fontMono; font.pixelSize: 13 }
                                Text { text: "Open config"; color: Theme.fgSurface; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.Medium }
                            }
                            MouseArea {
                                id: rawM
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: ShellState.execApp(["xdg-open", ShellState.homeDir + "/.config/umbriel/config.toml"])
                            }
                        }
                    }
                }

                // Vertical divider
                Rectangle {
                    Layout.preferredWidth: 1
                    Layout.fillHeight: true
                    color: Theme.alpha(Theme.outlineVariant, 0.45)
                }

                // === RIGHT CONTENT PANE ===
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 0

                    // Top bar with active category name & close button
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.margins: 16
                        Layout.bottomMargin: 10
                        spacing: 10

                        Text {
                            Layout.fillWidth: true
                            text: {
                                if (umbSettings.searching) return "Search results";
                                for (let i = 0; i < umbWin.categories.length; i++) {
                                    if (umbWin.categories[i].id === umbWin.activeCategory) return umbWin.categories[i].label;
                                }
                                return "Umbriel";
                            }
                            color: Theme.fgSurface
                            font.family: Theme.fontSans
                            font.pixelSize: 16
                            font.weight: Font.Bold
                        }

                        // Global settings search bar
                        Rectangle {
                            Layout.preferredWidth: 220
                            Layout.preferredHeight: 32
                            radius: 16
                            color: Theme.surfaceContainerHigh
                            border.width: searchInput.activeFocus ? 1.5 : 1
                            border.color: searchInput.activeFocus ? Theme.primary : Theme.glassBorder
                            Behavior on border.color { ColorAnimation { duration: Motion.fast } }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 11
                                anchors.rightMargin: 8
                                spacing: 6

                                Text {
                                    text: "󰍉"
                                    color: searchInput.activeFocus ? Theme.primary : Theme.fgSurfaceVariant
                                    font.family: Theme.fontMono
                                    font.pixelSize: 13
                                }

                                TextInput {
                                    id: searchInput
                                    Layout.fillWidth: true
                                    color: Theme.fgSurface
                                    selectionColor: Theme.primaryContainer
                                    selectedTextColor: Theme.fgPrimaryContainer
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    clip: true
                                    selectByMouse: true
                                    onTextChanged: contentFlick.contentY = 0
                                    Keys.onEscapePressed: {
                                        if (text.length > 0) {
                                            text = "";
                                            searchInput.forceActiveFocus();
                                        } else {
                                            ShellState.closeOverlay();
                                        }
                                    }

                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: searchInput.text.length === 0
                                        text: "Search settings..."
                                        color: Theme.fgSurfaceVariant
                                        font.family: Theme.fontSans
                                        font.pixelSize: 12
                                    }
                                }

                                Rectangle {
                                    visible: searchInput.text.length > 0
                                    Layout.preferredWidth: 18
                                    Layout.preferredHeight: 18
                                    radius: 9
                                    color: clearSearchM.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                                    Text {
                                        anchors.centerIn: parent
                                        text: "󰅖"
                                        color: Theme.fgSurfaceVariant
                                        font.family: Theme.fontMono
                                        font.pixelSize: 10
                                    }
                                    MouseArea {
                                        id: clearSearchM
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            searchInput.text = "";
                                            searchInput.forceActiveFocus();
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            width: 30
                            height: 30
                            radius: 15
                            color: closeBtnM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                            Text {
                                anchors.centerIn: parent
                                text: "󰅖"
                                color: Theme.fgSurface
                                font.family: Theme.fontMono
                                font.pixelSize: 13
                            }
                            MouseArea {
                                id: closeBtnM
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: ShellState.closeOverlay()
                            }
                        }
                    }

                    Flickable {
                        id: contentFlick
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.leftMargin: 16
                        Layout.rightMargin: 16
                        Layout.bottomMargin: 16
                        contentWidth: width
                        contentHeight: umbSettings.implicitHeight
                        interactive: !umbSettings.draggingMonitor
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        ScrollBar.vertical: ScrollBar {
                            policy: ScrollBar.AsNeeded
                        }

                        UmbrielSettingsView {
                            id: umbSettings
                            width: contentFlick.width
                            showTabBar: false
                            currentTab: umbWin.displayedCategory
                            searchQuery: searchInput.text
                            transform: Translate { id: pageSlide; y: 0 }

                            SequentialAnimation {
                                id: pageSwitchAnim
                                ParallelAnimation {
                                    NumberAnimation { target: umbSettings; property: "opacity"; to: 0.0; duration: 90; easing.type: Easing.InCubic }
                                    NumberAnimation { target: pageSlide; property: "y"; to: -umbWin.tabSlideDir * 16; duration: 90; easing.type: Easing.InCubic }
                                }
                                ScriptAction {
                                    script: {
                                        umbWin.displayedCategory = umbWin.activeCategory;
                                        contentFlick.contentY = 0;
                                        pageSlide.y = umbWin.tabSlideDir * 18;
                                    }
                                }
                                ParallelAnimation {
                                    NumberAnimation { target: umbSettings; property: "opacity"; to: 1.0; duration: 170; easing.type: Easing.OutCubic }
                                    SpringAnimation { target: pageSlide; property: "y"; to: 0; spring: 10.0; damping: 0.72; epsilon: 0.3 }
                                }
                            }
                        }
                    }
                }
            }

            // Floating zero-layout-shift status / error toast pill
            Rectangle {
                id: statusToast
                z: 30
                readonly property bool shown: umbSettings.statusMsg.length > 0
                visible: opacity > 0.01
                opacity: shown ? 1.0 : 0.0
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.rightMargin: 18
                anchors.bottomMargin: 16
                width: Math.min(440, toastRow.implicitWidth + 24)
                implicitHeight: toastRow.implicitHeight + 14
                radius: 16
                color: umbSettings.statusIsError ? Theme.error : Theme.primaryContainer
                border.width: 1
                border.color: umbSettings.statusIsError
                    ? Theme.alpha(Theme.fgError, 0.25)
                    : Theme.alpha(Theme.primary, 0.45)

                transform: Translate {
                    y: statusToast.shown ? 0 : 12
                    Behavior on y { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping; epsilon: 0.3 } }
                }
                Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }

                RowLayout {
                    id: toastRow
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 8

                    Text {
                        text: umbSettings.statusIsError ? "󰀪" : "󰄬"
                        color: umbSettings.statusIsError ? Theme.fgError : Theme.fgPrimaryContainer
                        font.family: Theme.fontMono
                        font.pixelSize: 13
                    }
                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: umbSettings.statusMsg
                        color: umbSettings.statusIsError ? Theme.fgError : Theme.fgPrimaryContainer
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }
                }
            }
        }
    }
}
