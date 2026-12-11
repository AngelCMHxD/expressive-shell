import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../theme"
import "../services"

// Windows-style M3 Expressive Emoji Picker (Win + .)
PanelWindow {
    id: emojiWin

    required property var modelData
    screen: modelData

    readonly property string focusedWindowOutput: {
        const wins = Umbriel.windows || [];
        for (let i = 0; i < wins.length; i++) {
            if (wins[i] && (wins[i].focused || wins[i].active) && wins[i].output) {
                return wins[i].output;
            }
        }
        return "";
    }
    readonly property bool isOpen: ShellState.activeOverlay === "emoji" && (focusedWindowOutput ? (modelData && modelData.name === focusedWindowOutput) : Umbriel.isOverlayOutput(modelData))
    property bool windowVisible: false
    property string query: ""
    property int selectedIdx: 0
    property string sessionBuffer: ""
    property bool hasWtype: false
    property bool yieldingFocus: false
    property bool closeAfterPaste: false
    property string pendingTypeEmoji: ""

    visible: windowVisible

    Process {
        id: wtypeCheckProc
        command: ["sh", "-c", "command -v wtype >/dev/null 2>&1 && echo 1 || echo 0"]
        running: true
        stdout: SplitParser {
            onRead: line => { emojiWin.hasWtype = line.trim() === "1"; }
        }
    }

    Timer {
        id: typeSendTimer
        interval: 40
        repeat: false
        onTriggered: {
            Quickshell.execDetached(["wtype", "-M", "ctrl", "-k", "v", "-m", "ctrl"]);
            focusRestoreTimer.restart();
        }
    }

    Timer {
        id: focusRestoreTimer
        interval: 35
        repeat: false
        onTriggered: {
            emojiWin.yieldingFocus = false;
            if (emojiWin.closeAfterPaste) {
                emojiWin.closeAfterPaste = false;
                ShellState.closeOverlay();
            } else if (emojiWin.isOpen) {
                searchInput.forceActiveFocus();
            }
        }
    }

    Timer { id: openTrigger; interval: 16; onTriggered: emojiCard.state = "open" }
    Timer { id: closeHideTimer; interval: 170; onTriggered: if (!emojiWin.isOpen) emojiWin.windowVisible = false }

    onIsOpenChanged: {
        if (isOpen) {
            closeHideTimer.stop();
            query = "";
            searchInput.text = "";
            selectedIdx = 0;
            sessionBuffer = "";
            emojiCard.dragOffX = 0;
            emojiCard.dragOffY = 0;
            emojiCard.state = "closed";
            windowVisible = true;
            openTrigger.restart();
            searchInput.forceActiveFocus();
        } else {
            openTrigger.stop();
            emojiCard.state = "closed";
            closeHideTimer.restart();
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
    WlrLayershell.keyboardFocus: (isOpen && !yieldingFocus) ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    property var allEmojis: []

    readonly property var emojiAliases: ({
        "😭": "sob cry",
        "😢": "cry",
        "😂": "joy laugh lol xd",
        "🤣": "rofl laugh xd",
        "😅": "sweat_smile",
        "😊": "blush smile",
        "😍": "heart_eyes love",
        "🥰": "smiling_face_with_3_hearts love",
        "😘": "kissing_heart kiss",
        "😎": "sunglasses cool",
        "🤔": "thinking think hmm",
        "🥺": "pleading",
        "🤯": "exploding_head mindblown",
        "💀": "skull dead rip",
        "🔥": "fire lit",
        "✨": "sparkles",
        "❤️": "heart love",
        "💔": "broken_heart",
        "👍": "thumbsup +1 yes ok like",
        "👎": "thumbsdown -1 no dislike",
        "🙏": "pray please thanks",
        "👏": "clap",
        "🎉": "tada party",
        "💯": "100",
        "👀": "eyes",
        "✅": "white_check_mark check done",
        "❌": "x cross no",
        "🚀": "rocket",
        "🗿": "moyai moai"
    })

    FileView {
        id: emojiDataFile
        path: Qt.resolvedUrl("../data/emojis.json").toString().replace("file://", "")
        onLoaded: {
            try {
                const arr = JSON.parse(text());
                if (Array.isArray(arr) && arr.length > 0) {
                    for (let i = 0; i < arr.length; i++) {
                        const alias = emojiWin.emojiAliases[arr[i].ch];
                        if (alias) arr[i].kw = alias + " " + arr[i].kw;
                    }
                    emojiWin.allEmojis = arr;
                }
            } catch (e) {}
        }
    }

    readonly property var filteredEmojis: {
        const q = query.trim().toLowerCase();
        if (!q) {
            // Put recent emojis first so arrow keys & Enter reach them directly!
            const rec = ShellState.recentEmojis || [];
            const seen = new Set();
            const out = [];
            for (let i = 0; i < rec.length; i++) {
                const ch = rec[i];
                if (!seen.has(ch)) {
                    seen.add(ch);
                    out.push({ ch: ch, kw: "", recent: true });
                }
            }
            for (let i = 0; i < allEmojis.length; i++) {
                const e = allEmojis[i];
                if (!seen.has(e.ch)) {
                    seen.add(e.ch);
                    out.push({ ch: e.ch, kw: e.kw, recent: false });
                }
            }
            return out;
        }
        const tokens = q.split(/\s+/);
        const rec = ShellState.recentEmojis || [];
        const recRank = {};
        for (let i = 0; i < rec.length; i++) recRank[rec[i]] = i;
        const out = [];
        for (let i = 0; i < allEmojis.length; i++) {
            const e = allEmojis[i];
            let matched = e.ch === q;
            let score = 2;
            if (!matched) {
                matched = true;
                for (let t = 0; t < tokens.length; t++) {
                    const tok = tokens[t];
                    const idx = e.kw.indexOf(tok);
                    if (idx === -1) { matched = false; break; }
                    if (idx === 0 || e.kw[idx - 1] === " ") {
                        const after = idx + tok.length;
                        if (after === e.kw.length || e.kw[after] === " ") score = Math.min(score, 0);
                        else score = Math.min(score, 1);
                    }
                }
            } else {
                score = 0;
            }
            if (matched) {
                const isRec = recRank[e.ch] !== undefined;
                const rank = (isRec ? recRank[e.ch] : 10000) + score * 1000;
                out.push({ ch: e.ch, kw: e.kw, recent: isRec, rank: rank });
            }
        }
        out.sort((a, b) => a.rank - b.rank);
        return out;
    }

    onFilteredEmojisChanged: {
        if (selectedIdx >= filteredEmojis.length) selectedIdx = 0;
    }

    function pickEmoji(ch) {
        if (!ch || yieldingFocus) return;
        ShellState.recordRecentEmoji(ch);
        const list = filteredEmojis;
        for (let i = 0; i < list.length; i++) {
            if (list[i].ch === ch) {
                selectedIdx = i;
                emojiGrid.positionViewAtIndex(i, GridView.Contain);
                break;
            }
        }
        if (hasWtype) {
            // Copy immediately so wtype always has the emoji ready, then restore previous clipboard
            Quickshell.execDetached(["wl-copy", "--", ch]);
            yieldingFocus = true;
            typeSendTimer.restart();
        } else {
            sessionBuffer = sessionBuffer + ch;
            Quickshell.execDetached(["wl-copy", "--", sessionBuffer]);
        }
    }

    // Backdrop click to close
    MouseArea {
        anchors.fill: parent
        onClicked: ShellState.closeOverlay()
    }

    Rectangle {
        id: emojiCard
        property real dragOffX: 0
        property real dragOffY: 0
        x: Math.max(12, Math.min(parent.width - width - 12, Math.round((parent.width - width) / 2) + dragOffX))
        y: Math.max(12, Math.min(parent.height - height - 12, Math.round((parent.height - height) / 2) + dragOffY))
        width: 420
        height: 440
        radius: 24
        color: Theme.glassSurface
        border.width: 1
        border.color: Theme.glassBorder

        state: "closed"
        opacity: 0.0
        scale: 0.90
        transform: Translate { id: cardTrans; y: 14 }

        states: [
            State {
                name: "open"
                PropertyChanges { target: emojiCard; opacity: 1.0; scale: 1.0 }
                PropertyChanges { target: cardTrans; y: 0 }
            },
            State {
                name: "closed"
                PropertyChanges { target: emojiCard; opacity: 0.0; scale: 0.90 }
                PropertyChanges { target: cardTrans; y: 14 }
            }
        ]

        transitions: [
            Transition {
                from: "closed"; to: "open"
                ParallelAnimation {
                    NumberAnimation { target: emojiCard; property: "opacity"; duration: 120; easing.type: Easing.OutQuad }
                    SpringAnimation { target: emojiCard; property: "scale"; spring: 8.5; damping: 0.42; epsilon: 0.004 }
                    SpringAnimation { target: cardTrans; property: "y"; spring: 8.5; damping: 0.42; epsilon: 0.004 }
                }
            },
            Transition {
                from: "open"; to: "closed"
                ParallelAnimation {
                    NumberAnimation { target: emojiCard; property: "opacity"; duration: 120; easing.type: Easing.OutQuad }
                    NumberAnimation { target: emojiCard; property: "scale"; duration: 140; easing.type: Easing.InCubic }
                    NumberAnimation { target: cardTrans; property: "y"; duration: 140; easing.type: Easing.InCubic }
                }
            }
        ]

        // Right-click drag anywhere on the card to move it
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            property real startX: 0
            property real startY: 0
            property real origOffX: 0
            property real origOffY: 0
            onPressed: mouse => {
                if (mouse.button === Qt.RightButton) {
                    const pt = mapToItem(null, mouse.x, mouse.y);
                    startX = pt.x;
                    startY = pt.y;
                    origOffX = emojiCard.dragOffX;
                    origOffY = emojiCard.dragOffY;
                }
            }
            onPositionChanged: mouse => {
                if (pressed && (mouse.buttons & Qt.RightButton)) {
                    const pt = mapToItem(null, mouse.x, mouse.y);
                    emojiCard.dragOffX = origOffX + (pt.x - startX);
                    emojiCard.dragOffY = origOffY + (pt.y - startY);
                }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10

            // Search bar
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 40
                radius: 20
                color: Theme.surfaceContainerHigh
                border.width: searchInput.activeFocus ? 1.5 : 1
                border.color: searchInput.activeFocus ? Theme.primary : Theme.glassBorder

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    spacing: 8

                    Text {
                        text: "󰞅"
                        color: Theme.primary
                        font.family: Theme.fontMono
                        font.pixelSize: 16
                    }

                    TextInput {
                        id: searchInput
                        Layout.fillWidth: true
                        color: Theme.fgSurface
                        font.family: Theme.fontSans
                        font.pixelSize: 13
                        selectByMouse: true
                        onTextChanged: {
                            emojiWin.query = text;
                            emojiWin.selectedIdx = 0;
                        }

                        Text {
                            visible: searchInput.text.length === 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Search emojis... (Enter to insert, Esc to close)"
                            color: Theme.fgSurfaceVariant
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                        }

                        Keys.onEscapePressed: {
                            if (emojiWin.yieldingFocus) emojiWin.closeAfterPaste = true;
                            else ShellState.closeOverlay();
                        }
                        Keys.onReturnPressed: {
                            if (emojiWin.filteredEmojis.length > 0) {
                                const item = emojiWin.filteredEmojis[Math.max(0, Math.min(emojiWin.filteredEmojis.length - 1, emojiWin.selectedIdx))];
                                if (item) emojiWin.pickEmoji(item.ch);
                            }
                        }
                        Keys.onEnterPressed: {
                            if (emojiWin.filteredEmojis.length > 0) {
                                const item = emojiWin.filteredEmojis[Math.max(0, Math.min(emojiWin.filteredEmojis.length - 1, emojiWin.selectedIdx))];
                                if (item) emojiWin.pickEmoji(item.ch);
                            }
                        }
                        Keys.onRightPressed: {
                            if (emojiWin.filteredEmojis.length > 0) {
                                emojiWin.selectedIdx = (emojiWin.selectedIdx + 1) % emojiWin.filteredEmojis.length;
                                emojiGrid.positionViewAtIndex(emojiWin.selectedIdx, GridView.Contain);
                            }
                        }
                        Keys.onLeftPressed: {
                            if (emojiWin.filteredEmojis.length > 0) {
                                emojiWin.selectedIdx = (emojiWin.selectedIdx - 1 + emojiWin.filteredEmojis.length) % emojiWin.filteredEmojis.length;
                                emojiGrid.positionViewAtIndex(emojiWin.selectedIdx, GridView.Contain);
                            }
                        }
                        Keys.onDownPressed: {
                            if (emojiWin.filteredEmojis.length > 0) {
                                emojiWin.selectedIdx = Math.min(emojiWin.filteredEmojis.length - 1, emojiWin.selectedIdx + 8);
                                emojiGrid.positionViewAtIndex(emojiWin.selectedIdx, GridView.Contain);
                            }
                        }
                        Keys.onUpPressed: {
                            if (emojiWin.filteredEmojis.length > 0) {
                                emojiWin.selectedIdx = Math.max(0, emojiWin.selectedIdx - 8);
                                emojiGrid.positionViewAtIndex(emojiWin.selectedIdx, GridView.Contain);
                            }
                        }
                    }
                }
            }

            // Main Emoji Grid (recent emojis appear first with a subtle accent dot)
            GridView {
                id: emojiGrid
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                interactive: true
                boundsBehavior: Flickable.StopAtBounds
                cellWidth: Math.floor(width / 8)
                cellHeight: 44
                model: emojiWin.filteredEmojis

                delegate: Item {
                    required property var modelData
                    required property int index
                    width: emojiGrid.cellWidth
                    height: emojiGrid.cellHeight

                    readonly property bool isSelected: index === emojiWin.selectedIdx

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 2
                        radius: 12
                        color: isSelected
                            ? Theme.primaryContainer
                            : (eM.containsMouse ? Theme.surfaceContainerHigh : "transparent")
                        scale: eM.pressed ? 0.88 : ((isSelected || eM.containsMouse) ? 1.10 : 1.0)
                        Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                        Behavior on color { ColorAnimation { duration: Motion.fast } }

                        Text {
                            anchors.centerIn: parent
                            text: modelData.ch
                            color: Theme.fgSurface
                            font.pixelSize: 22
                        }

                        // Subtle accent dot on recent emojis
                        Rectangle {
                            visible: Boolean(modelData.recent)
                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.topMargin: 4
                            anchors.rightMargin: 4
                            width: 5
                            height: 5
                            radius: 2.5
                            color: Theme.primary
                            opacity: 0.8
                        }

                        MouseArea {
                            id: eM
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: emojiWin.selectedIdx = index
                            onClicked: emojiWin.pickEmoji(modelData.ch)
                        }
                    }
                }
            }

            // Fallback copied buffer footer (only shown when wtype is not installed)
            Rectangle {
                visible: !emojiWin.hasWtype && emojiWin.sessionBuffer.length > 0
                Layout.fillWidth: true
                Layout.preferredHeight: 32
                radius: 12
                color: Theme.alpha(Theme.primaryContainer, 0.45)

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 10
                    spacing: 8

                    Text {
                        text: "Copied:"
                        color: Theme.fgSurfaceVariant
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                        font.weight: Font.Medium
                    }
                    Text {
                        Layout.fillWidth: true
                        text: emojiWin.sessionBuffer
                        font.pixelSize: 15
                        elide: Text.ElideLeft
                    }
                    Text {
                        text: emojiWin.hasWtype ? "Typed" : "Ctrl+V (install wtype)"
                        color: Theme.primary
                        font.family: Theme.fontMono
                        font.pixelSize: 10
                        font.weight: Font.Bold
                    }
                }
            }
        }
    }
}
