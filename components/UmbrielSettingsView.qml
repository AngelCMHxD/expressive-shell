import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../theme"
import "../services"

ColumnLayout {
    id: root
    spacing: 0

    property string currentTab: "layout" // "layout" | "looks" | "effects" | "overview" | "input" | "binds" | "outputs" | "system"
    property bool showTabBar: true
    property string searchQuery: ""
    readonly property string normalizedQuery: searchQuery.trim().toLowerCase()
    readonly property bool searching: normalizedQuery.length > 0
    property bool searchAnimEnabled: false
    readonly property bool animateSearch: searching || searchAnimEnabled
    property var tabMatches: ({})
    property bool hasSearchResults: true
    property var cfgData: ({})

    Timer {
        id: searchAnimHoldTimer
        interval: 340
        repeat: false
        onTriggered: root.searchAnimEnabled = false
    }

    readonly property var searchSynonyms: ({
        "gap":        ["spacing", "margin", "padding", "gaps"],
        "spacing":    ["gap", "margin", "padding"],
        "margin":     ["gap", "spacing", "padding"],
        "blur":       ["frost", "frosted", "glass", "acrylic", "transparency", "translucent"],
        "frost":      ["blur", "glass", "transparency"],
        "glass":      ["blur", "frost", "opacity", "transparency"],
        "opacity":    ["transparency", "alpha", "translucent", "dim"],
        "transparency": ["opacity", "alpha", "blur", "glass"],
        "border":     ["outline", "frame", "stroke", "edge"],
        "outline":    ["border", "frame", "stroke"],
        "corner":     ["radius", "round", "rounded", "rounding"],
        "radius":     ["corner", "round", "rounded", "rounding"],
        "round":      ["corner", "radius", "rounded"],
        "rounded":    ["corner", "radius", "round"],
        "shadow":     ["elevation", "drop", "glow"],
        "animation":  ["anim", "motion", "speed", "duration", "spring", "transition", "curve", "easing"],
        "anim":       ["animation", "motion", "speed", "duration", "spring"],
        "speed":      ["duration", "animation", "sensitivity", "rate", "repeat"],
        "cursor":     ["pointer", "mouse", "theme", "size", "warp"],
        "pointer":    ["cursor", "mouse"],
        "mouse":      ["cursor", "pointer", "sensitivity", "accel", "scroll", "focus"],
        "touchpad":   ["trackpad", "tap", "natural", "gesture", "palm", "scroll"],
        "trackpad":   ["touchpad", "tap", "natural", "gesture"],
        "keyboard":   ["xkb", "layout", "repeat", "numlock", "caps", "typing"],
        "monitor":    ["display", "screen", "output", "resolution", "refresh", "hz", "scale", "dpi", "vrr", "freesync"],
        "display":    ["monitor", "screen", "output", "resolution", "refresh", "hz", "scale", "dpi", "vrr"],
        "screen":     ["monitor", "display", "output", "resolution", "refresh"],
        "output":     ["monitor", "display", "screen", "resolution", "refresh", "scale"],
        "dpi":        ["scale", "scaling", "monitor", "display"],
        "scale":      ["dpi", "scaling", "zoom"],
        "hz":         ["refresh", "rate", "fps", "vrr"],
        "refresh":    ["hz", "rate", "fps", "vrr"],
        "freesync":   ["vrr", "adaptive", "sync"],
        "vrr":        ["freesync", "adaptive", "refresh"],
        "keybind":    ["shortcut", "hotkey", "bind", "key"],
        "shortcut":   ["keybind", "hotkey", "bind"],
        "hotkey":     ["keybind", "shortcut", "bind"],
        "autostart":  ["startup", "boot", "launch", "exec", "login"],
        "startup":    ["autostart", "boot", "launch"],
        "focus":      ["hover", "sloppy", "warp", "follow", "raise"],
        "sloppy":     ["focus", "hover", "follow"],
        "overview":   ["workspace", "expose", "hot", "corner"],
        "tiling":     ["layout", "scrolling", "dwindle", "master", "stacking"],
        "color":      ["colour", "theme", "accent", "tint"],
        "colour":     ["color", "theme", "accent"]
    })

    function matchesSearch(haystack) {
        if (!searching) return true;
        const text = String(haystack || "").toLowerCase();
        const tokens = normalizedQuery.split(/\s+/);
        for (let i = 0; i < tokens.length; i++) {
            const tok = tokens[i];
            if (!tok) continue;
            if (text.indexOf(tok) !== -1) continue;
            // Check synonym expansion for this token
            let synHit = false;
            const directSyns = searchSynonyms[tok];
            if (directSyns) {
                for (let j = 0; j < directSyns.length; j++) {
                    if (text.indexOf(directSyns[j]) !== -1) { synHit = true; break; }
                }
            }
            if (!synHit) {
                // Also match prefix of synonym keys (e.g. "trackp" -> "touchpad")
                for (const k in searchSynonyms) {
                    if (k.startsWith(tok) && tok.length >= 3) {
                        const list = searchSynonyms[k];
                        for (let j = 0; j < list.length; j++) {
                            if (text.indexOf(list[j]) !== -1) { synHit = true; break; }
                        }
                        if (synHit) break;
                    }
                }
            }
            if (!synHit) return false;
        }
        return true;
    }

    function collectSearchText(item) {
        if (!item) return "";
        const parts = [];
        function walk(node, depth) {
            if (!node || depth > 6) return;
            if (typeof node.title === "string" && node.title) parts.push(node.title);
            if (typeof node.label === "string" && node.label) parts.push(node.label);
            if (typeof node.subtitle === "string" && node.subtitle) parts.push(node.subtitle);
            if (typeof node.keywords === "string" && node.keywords) parts.push(node.keywords);
            if (typeof node.text === "string" && node.text && node.text.length > 1) parts.push(node.text);
            if (Array.isArray(node.options)) {
                for (let j = 0; j < node.options.length; j++) {
                    const o = node.options[j];
                    if (typeof o === "string") parts.push(o);
                    else if (o && o.label) parts.push(o.label);
                }
            }
            const kids = node.children;
            if (kids && kids.length) {
                for (let i = 0; i < kids.length; i++) walk(kids[i], depth + 1);
            }
        }
        walk(item, 0);
        return parts.join(" ");
    }

    function _tabHasMatchingCard(tabCol) {
        if (!tabCol || !tabCol.children) return false;
        for (let i = 0; i < tabCol.children.length; i++) {
            const c = tabCol.children[i];
            if (c && c.isUmbrielCard && c.baseVisible && c.searchMatch) return true;
        }
        return false;
    }

    function refreshSearchMatches() {
        if (!searching) {
            tabMatches = ({});
            hasSearchResults = true;
            return;
        }
        const m = {};
        m.layout = _tabHasMatchingCard(tabLayout);
        m.looks = _tabHasMatchingCard(tabLooks);
        m.effects = _tabHasMatchingCard(tabEffects);
        m.overview = _tabHasMatchingCard(tabOverview);
        m.input = _tabHasMatchingCard(tabInput);
        m.outputs = _tabHasMatchingCard(tabOutputs);
        m.system = _tabHasMatchingCard(tabSystem);

        const binds = cfgData.keybinds || [];
        let bindHit = false;
        for (let i = 0; i < binds.length; i++) {
            if (matchesSearch(binds[i].key + " " + binds[i].action + " keybinds shortcuts")) {
                bindHit = true;
                break;
            }
        }
        m.binds = bindHit;

        tabMatches = m;
        hasSearchResults = m.layout || m.looks || m.effects || m.overview || m.input || m.binds || m.outputs || m.system;
    }

    onNormalizedQueryChanged: {
        searchAnimEnabled = true;
        searchAnimHoldTimer.restart();
        Qt.callLater(refreshSearchMatches);
    }
    onCfgDataChanged: if (searching) Qt.callLater(refreshSearchMatches)
    property bool loaded: false
    property string _lastCfgRaw: ""
    property bool saving: false
    property bool draggingMonitor: false
    property string statusMsg: ""
    property bool statusIsError: false

    // Keybinds editor state
    property string bindQuery: ""
    property bool bindEditorOpen: false
    property bool recordingKeys: false
    property bool heldMod: false
    property bool heldCtrl: false
    property bool heldAlt: false
    property bool heldShift: false
    property string editingOldKey: ""
    property string editingKey: ""
    property string editingAction: ""
    property bool editingRepeat: true
    property bool editingLocked: false
    property bool editingInhibited: false

    onRecordingKeysChanged: {
        heldMod = false;
        heldCtrl = false;
        heldAlt = false;
        heldShift = false;
    }

    function heldModifiersPreview() {
        const mods = [];
        if (heldMod) mods.push("Mod");
        if (heldCtrl) mods.push("Ctrl");
        if (heldAlt) mods.push("Alt");
        if (heldShift) mods.push("Shift");
        return mods.length > 0 ? (mods.join("+") + "+...") : "Press any key combo (Esc to cancel)...";
    }

    function handleRecordKeyRelease(event) {
        if (event.isAutoRepeat) return;
        const k = event.key;
        if (k === Qt.Key_Meta || k === Qt.Key_Super_L || k === Qt.Key_Super_R) {
            heldMod = false;
        } else if (k === Qt.Key_Control) {
            heldCtrl = false;
        } else if (k === Qt.Key_Alt) {
            heldAlt = false;
        } else if (k === Qt.Key_Shift) {
            heldShift = false;
        }
    }

    function qtKeyToUmbriel(event) {
        const k = event.key;
        // Track pure modifier presses (so combos across separate keyboards, e.g. 60% + external numpad, keep modifiers)
        if (k === Qt.Key_Meta || k === Qt.Key_Super_L || k === Qt.Key_Super_R) {
            heldMod = true;
            return "";
        }
        if (k === Qt.Key_Control) {
            heldCtrl = true;
            return "";
        }
        if (k === Qt.Key_Alt) {
            heldAlt = true;
            return "";
        }
        if (k === Qt.Key_Shift) {
            heldShift = true;
            return "";
        }
        if (k === Qt.Key_AltGr || k === Qt.Key_CapsLock || k === Qt.Key_NumLock ||
            k === Qt.Key_ScrollLock || k === Qt.Key_Hyper_L || k === Qt.Key_Hyper_R) {
            return "";
        }

        const mods = [];
        if ((event.modifiers & Qt.MetaModifier) || heldMod) mods.push("Mod");
        if ((event.modifiers & Qt.ControlModifier) || heldCtrl) mods.push("Ctrl");
        if ((event.modifiers & Qt.AltModifier) || heldAlt) mods.push("Alt");
        if ((event.modifiers & Qt.ShiftModifier) || heldShift) mods.push("Shift");

        // Detect numpad keys via Qt.KeypadModifier OR Linux evdev+8 XKB scancodes
        const sc = event.nativeScanCode;
        const isKeypad = ((event.modifiers & Qt.KeypadModifier) !== 0) ||
            sc === 63 || (sc >= 79 && sc <= 91) || sc === 104 || sc === 106 || sc === 125 || sc === 129;

        let keyName = "";
        if (isKeypad) {
            if (k >= Qt.Key_0 && k <= Qt.Key_9) {
                keyName = "KP_" + (k - Qt.Key_0);
            } else {
                const kpMap = {};
                kpMap[Qt.Key_Slash] = "KP_Divide";
                kpMap[Qt.Key_Asterisk] = "KP_Multiply";
                kpMap[Qt.Key_Minus] = "KP_Subtract";
                kpMap[Qt.Key_Plus] = "KP_Add";
                kpMap[Qt.Key_Period] = "KP_Decimal";
                kpMap[Qt.Key_Comma] = "KP_Separator";
                kpMap[Qt.Key_Equal] = "KP_Equal";
                kpMap[Qt.Key_Enter] = "KP_Enter";
                kpMap[Qt.Key_Return] = "KP_Enter";
                kpMap[Qt.Key_Space] = "KP_Space";
                kpMap[Qt.Key_Tab] = "KP_Tab";
                kpMap[Qt.Key_Backtab] = "KP_Tab";
                kpMap[Qt.Key_Insert] = "KP_Insert";
                kpMap[Qt.Key_Delete] = "KP_Delete";
                kpMap[Qt.Key_Home] = "KP_Home";
                kpMap[Qt.Key_End] = "KP_End";
                kpMap[Qt.Key_PageUp] = "KP_Page_Up";
                kpMap[Qt.Key_PageDown] = "KP_Page_Down";
                kpMap[Qt.Key_Up] = "KP_Up";
                kpMap[Qt.Key_Down] = "KP_Down";
                kpMap[Qt.Key_Left] = "KP_Left";
                kpMap[Qt.Key_Right] = "KP_Right";
                kpMap[Qt.Key_Clear] = "KP_Begin";
                keyName = kpMap[k] || "";
            }
        }

        if (!keyName) {
            const map = {};
            map[Qt.Key_Return] = "Return";
            map[Qt.Key_Enter] = "KP_Enter";
            map[Qt.Key_Space] = "Space";
            map[Qt.Key_Tab] = "Tab";
            map[Qt.Key_Backtab] = "Tab";
            map[Qt.Key_Backspace] = "BackSpace";
            map[Qt.Key_Delete] = "Delete";
            map[Qt.Key_Insert] = "Insert";
            map[Qt.Key_Escape] = "Escape";
            map[Qt.Key_Left] = "Left";
            map[Qt.Key_Right] = "Right";
            map[Qt.Key_Up] = "Up";
            map[Qt.Key_Down] = "Down";
            map[Qt.Key_Home] = "Home";
            map[Qt.Key_End] = "End";
            map[Qt.Key_PageUp] = "Page_Up";
            map[Qt.Key_PageDown] = "Page_Down";
            map[Qt.Key_Print] = "Print";
            map[Qt.Key_Minus] = "minus";
            map[Qt.Key_Equal] = "equal";
            map[Qt.Key_Plus] = "plus";
            map[Qt.Key_Asterisk] = "asterisk";
            map[Qt.Key_Underscore] = "underscore";
            map[Qt.Key_BracketLeft] = "bracketleft";
            map[Qt.Key_BracketRight] = "bracketright";
            map[Qt.Key_BraceLeft] = "braceleft";
            map[Qt.Key_BraceRight] = "braceright";
            map[Qt.Key_Comma] = "comma";
            map[Qt.Key_Period] = "period";
            map[Qt.Key_Slash] = "slash";
            map[Qt.Key_Question] = "question";
            map[Qt.Key_Backslash] = "backslash";
            map[Qt.Key_Bar] = "bar";
            map[Qt.Key_Semicolon] = "semicolon";
            map[Qt.Key_Colon] = "colon";
            map[Qt.Key_Apostrophe] = "apostrophe";
            map[Qt.Key_QuoteDbl] = "quotedbl";
            map[Qt.Key_QuoteLeft] = "grave";
            map[Qt.Key_AsciiTilde] = "asciitilde";
            map[Qt.Key_Less] = "less";
            map[Qt.Key_Greater] = "greater";
            map[Qt.Key_Exclam] = "exclam";
            map[Qt.Key_At] = "at";
            map[Qt.Key_NumberSign] = "numbersign";
            map[Qt.Key_Dollar] = "dollar";
            map[Qt.Key_Percent] = "percent";
            map[Qt.Key_AsciiCircum] = "asciicircum";
            map[Qt.Key_Ampersand] = "ampersand";
            map[Qt.Key_ParenLeft] = "parenleft";
            map[Qt.Key_ParenRight] = "parenright";
            map[Qt.Key_VolumeUp] = "XF86AudioRaiseVolume";
            map[Qt.Key_VolumeDown] = "XF86AudioLowerVolume";
            map[Qt.Key_VolumeMute] = "XF86AudioMute";
            map[Qt.Key_MicMute] = "XF86AudioMicMute";
            map[Qt.Key_MediaPlay] = "XF86AudioPlay";
            map[Qt.Key_MediaNext] = "XF86AudioNext";
            map[Qt.Key_MediaPrevious] = "XF86AudioPrev";
            map[Qt.Key_MonBrightnessUp] = "XF86MonBrightnessUp";
            map[Qt.Key_MonBrightnessDown] = "XF86MonBrightnessDown";
            map[Qt.Key_PowerOff] = "XF86PowerOff";

            keyName = map[k] || "";
            if (!keyName && k >= Qt.Key_F1 && k <= Qt.Key_F24) {
                keyName = "F" + (k - Qt.Key_F1 + 1);
            } else if (!keyName && k >= Qt.Key_A && k <= Qt.Key_Z) {
                keyName = String.fromCharCode(65 + (k - Qt.Key_A));
            } else if (!keyName && k >= Qt.Key_0 && k <= Qt.Key_9) {
                keyName = String.fromCharCode(48 + (k - Qt.Key_0));
            } else if (!keyName && event.text && event.text.trim().length === 1) {
                keyName = event.text.trim().toUpperCase();
            }
        }
        if (!keyName) return "";
        return mods.length > 0 ? (mods.join("+") + "+" + keyName) : keyName;
    }

    // Autostart editor state
    property string newAutostartCmd: ""
    property int editingAutostartIdx: -1

    readonly property string scriptPath: Quickshell.shellPath("scripts/umbriel-config.py")

    function reload() {
        if (readProc.running) readProc.running = false;
        readProc.command = ["python3", scriptPath, "read"];
        readProc.running = true;
    }

    function sendPatch(payload) {
        saving = true;
        statusMsg = "";
        statusIsError = false;
        if (writeProc.running) writeProc.running = false;
        writeProc.command = ["python3", scriptPath, "set", JSON.stringify(payload)];
        writeProc.running = true;
    }

    function setKey(section, key, value) {
        sendPatch({ section: section, key: key, value: value });
    }

    function val(sec, key, fallback) {
        const s = cfgData ? cfgData[sec] : null;
        return (s && s[key] !== undefined && s[key] !== null) ? s[key] : fallback;
    }

    Timer {
        id: deferredReloadTimer
        interval: 260
        repeat: false
        onTriggered: if (root.visible) root.reload()
    }

    Component.onCompleted: reload()

    onVisibleChanged: {
        if (visible) {
            if (!loaded) reload();
            else deferredReloadTimer.restart();
        } else {
            deferredReloadTimer.stop();
            editingAutostartIdx = -1;
        }
    }

    Timer {
        id: statusClearTimer
        interval: 2600
        onTriggered: {
            if (!root.statusIsError) root.statusMsg = "";
        }
    }

    Process {
        id: readProc
        property string buf: ""
        stdout: SplitParser {
            splitMarker: ""
            onRead: chunk => { readProc.buf += chunk; }
        }
        onExited: code => {
            const raw = readProc.buf.trim();
            readProc.buf = "";
            if (code === 0 && raw) {
                if (raw === root._lastCfgRaw && root.loaded) return;
                try {
                    const parsed = JSON.parse(raw);
                    if (parsed && parsed.ok) {
                        root._lastCfgRaw = raw;
                        root.cfgData = parsed;
                        root.loaded = true;
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: writeProc
        property string buf: ""
        stdout: SplitParser {
            splitMarker: ""
            onRead: chunk => { writeProc.buf += chunk; }
        }
        onExited: code => {
            root.saving = false;
            const raw = writeProc.buf.trim();
            writeProc.buf = "";
            try {
                const parsed = JSON.parse(raw);
                if (parsed && parsed.ok) {
                    root._lastCfgRaw = raw;
                    root.cfgData = parsed;
                    root.loaded = true;
                    root.statusIsError = false;
                    root.statusMsg = "Saved & reloaded";
                    statusClearTimer.restart();
                } else {
                    root.statusIsError = true;
                    root.statusMsg = (parsed && parsed.error) ? parsed.error : "Validation failed";
                }
            } catch (e) {
                root.statusIsError = true;
                root.statusMsg = "Failed to parse config response";
            }
        }
    }

    component UmbrielCard: Rectangle {
        id: cardRoot
        default property alias cardContent: innerCol.data
        property string title: ""
        property string keywords: ""
        property bool baseVisible: true
        readonly property bool isUmbrielCard: true
        readonly property bool titleMatches: root.searching && root.matchesSearch((title || "") + " " + (keywords || ""))
        readonly property bool searchMatch: {
            const _q = root.normalizedQuery;
            const _c = root.cfgData;
            if (!root.searching) return true;
            return titleMatches || root.matchesSearch((title || "") + " " + (keywords || "") + " " + root.collectSearchText(innerCol));
        }
        readonly property bool shown: baseVisible && searchMatch
        readonly property real fullHeight: innerCol.implicitHeight + 16
        property real animHeight: shown ? fullHeight : 0
        property real animMargin: shown ? 10 : 0

        visible: opacity > 0.01 || animHeight > 0.5 || animMargin > 0.5
        opacity: shown ? 1.0 : 0.0
        scale: shown ? 1.0 : 0.96
        transformOrigin: Item.Top
        transform: Translate {
            y: cardRoot.shown ? 0 : -6
            Behavior on y {
                enabled: root.animateSearch
                NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
            }
        }
        clip: opacity < 0.99 || animHeight < (fullHeight - 1)
        Layout.fillWidth: true
        Layout.minimumHeight: 0
        Layout.preferredHeight: animHeight
        Layout.maximumHeight: animHeight
        Layout.bottomMargin: animMargin
        radius: Theme.radiusMedium
        color: Theme.alpha(Theme.surfaceContainerLow, 0.72)
        border.width: 1
        border.color: Theme.glassBorder
        implicitHeight: animHeight

        Behavior on opacity {
            enabled: root.animateSearch
            NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
        }
        Behavior on scale {
            enabled: root.animateSearch
            NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
        }
        Behavior on animHeight {
            enabled: root.animateSearch
            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
        }
        Behavior on animMargin {
            enabled: root.animateSearch
            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
        }

        ColumnLayout {
            id: innerCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            anchors.topMargin: 12
            spacing: 0

            Text {
                visible: title.length > 0
                text: title
                color: Theme.fgSurface
                font.family: Theme.fontSans
                font.pixelSize: 13
                font.weight: Font.DemiBold
                Layout.bottomMargin: 8
            }
        }
    }

    component ToggleRow: Rectangle {
        property string label: ""
        property string subtitle: ""
        property string keywords: ""
        property bool checked: false
        signal toggled(bool nextVal)
        readonly property bool searchHit: root.searching && root.matchesSearch(label + " " + subtitle + " " + keywords)
        readonly property bool cardTitleMatches: parent && parent.parent && parent.parent.isUmbrielCard ? parent.parent.titleMatches : false
        readonly property bool rowShown: !root.searching || searchHit || cardTitleMatches
        readonly property real rowFullHeight: subtitle.length > 0 ? 48 : 38
        property real rowAnimHeight: rowShown ? rowFullHeight : 0
        property real rowAnimMargin: rowShown ? 8 : 0

        visible: opacity > 0.01 || rowAnimHeight > 0.5 || rowAnimMargin > 0.5
        opacity: rowShown ? 1.0 : 0.0
        clip: opacity < 0.99 || rowAnimHeight < (rowFullHeight - 1)
        Layout.fillWidth: true
        Layout.minimumHeight: 0
        Layout.preferredHeight: rowAnimHeight
        Layout.maximumHeight: rowAnimHeight
        Layout.bottomMargin: rowAnimMargin
        implicitHeight: rowAnimHeight
        Behavior on opacity { enabled: root.animateSearch; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        Behavior on rowAnimHeight { enabled: root.animateSearch; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on rowAnimMargin { enabled: root.animateSearch; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        radius: 12
        color: togM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
        border.width: 1
        border.color: searchHit ? Theme.alpha(Theme.primary, 0.65) : "transparent"
        scale: togM.pressed ? 0.985 : 1.0
        Behavior on color { ColorAnimation { duration: Motion.fast } }
        Behavior on border.color { ColorAnimation { duration: Motion.fast } }
        Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 10
            spacing: 8

            Column {
                Layout.fillWidth: true
                spacing: 1
                Text {
                    width: parent.width
                    text: label
                    color: Theme.fgSurface
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                }
                Text {
                    visible: subtitle.length > 0
                    width: parent.width
                    text: subtitle
                    color: Theme.fgSurfaceVariant
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                    elide: Text.ElideRight
                }
            }

            Rectangle {
                Layout.preferredWidth: 42
                Layout.preferredHeight: 22
                radius: 11
                color: checked ? Theme.primary : Theme.surfaceContainerHighest
                Behavior on color { ColorAnimation { duration: Motion.fast } }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    readonly property real targetWidth: togM.pressed ? 20 : 16
                    x: checked ? (parent.width - targetWidth - 3) : 3
                    width: targetWidth
                    height: 16
                    radius: 8
                    color: checked ? Theme.fgPrimary : Theme.fgSurfaceVariant
                    Behavior on x { SpringAnimation { spring: 10.5; damping: 0.70; epsilon: 0.1 } }
                    Behavior on width { SpringAnimation { spring: 10.5; damping: 0.70; epsilon: 0.1 } }
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                }
            }
        }

        MouseArea {
            id: togM
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: toggled(!checked)
        }
    }

    component SegRow: ColumnLayout {
        id: segRoot
        property string label: ""
        property string keywords: ""
        property var options: []
        property string currentValue: ""
        signal selected(string val)
        readonly property string optionsText: {
            const list = options || [];
            const parts = [];
            for (let i = 0; i < list.length; i++) {
                const o = list[i];
                if (typeof o === "string") parts.push(o);
                else if (o && o.label) parts.push(o.label);
            }
            return parts.join(" ");
        }
        readonly property bool searchHit: root.searching && root.matchesSearch(label + " " + keywords + " " + optionsText)
        readonly property bool cardTitleMatches: parent && parent.parent && parent.parent.isUmbrielCard ? parent.parent.titleMatches : false
        readonly property bool rowShown: !root.searching || searchHit || cardTitleMatches
        readonly property real rowFullHeight: (label.length > 0 ? (segLabel.implicitHeight + 5) : 0) + segContainer.implicitHeight
        property real rowAnimHeight: rowShown ? rowFullHeight : 0
        property real rowAnimMargin: rowShown ? 8 : 0

        visible: opacity > 0.01 || rowAnimHeight > 0.5 || rowAnimMargin > 0.5
        opacity: rowShown ? 1.0 : 0.0
        clip: opacity < 0.99 || rowAnimHeight < (rowFullHeight - 1)
        Layout.fillWidth: true
        Layout.minimumHeight: 0
        Layout.preferredHeight: rowAnimHeight
        Layout.maximumHeight: rowAnimHeight
        Layout.bottomMargin: rowAnimMargin
        spacing: 5
        Behavior on opacity { enabled: root.animateSearch; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        Behavior on rowAnimHeight { enabled: root.animateSearch; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on rowAnimMargin { enabled: root.animateSearch; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

        Text {
            id: segLabel
            visible: label.length > 0
            text: label
            color: (root.searching && root.matchesSearch(label)) ? Theme.primary : Theme.fgSurfaceVariant
            font.family: Theme.fontSans
            font.pixelSize: 11
            font.weight: Font.Medium
        }

        Item {
            id: segContainer
            Layout.fillWidth: true
            implicitHeight: segFlow.implicitHeight

            readonly property int activeIndex: {
                const list = segRoot.options || [];
                for (let i = 0; i < list.length; i++) {
                    const id = typeof list[i] === "string" ? list[i] : list[i].id;
                    if (id === segRoot.currentValue) return i;
                }
                return -1;
            }
            readonly property var activeItem: (activeIndex >= 0 && segRep.count > activeIndex && segFlow.width > 0)
                ? segRep.itemAt(activeIndex)
                : null

            // Gliding active highlight pill (handles multi-line Flow wrapping smoothly)
            Rectangle {
                id: segHighlight
                visible: segContainer.activeItem !== null
                x: segContainer.activeItem ? segContainer.activeItem.x : 0
                y: segContainer.activeItem ? segContainer.activeItem.y : 0
                width: segContainer.activeItem ? segContainer.activeItem.width : 0
                height: segContainer.activeItem ? segContainer.activeItem.height : 28
                radius: 14
                color: Theme.primaryContainer

                Behavior on x { enabled: root.visible && width > 0; SpringAnimation { spring: 10.5; damping: 0.70; epsilon: 0.4 } }
                Behavior on y { enabled: root.visible && width > 0; SpringAnimation { spring: 10.5; damping: 0.70; epsilon: 0.4 } }
                Behavior on width { enabled: root.visible && width > 0; SpringAnimation { spring: 10.5; damping: 0.70; epsilon: 0.4 } }
            }

            Flow {
                id: segFlow
                width: parent.width
                spacing: 6

                Repeater {
                    id: segRep
                    model: segRoot.options
                    delegate: Rectangle {
                        required property var modelData
                        readonly property string optId: typeof modelData === "string" ? modelData : modelData.id
                        readonly property string optLabel: typeof modelData === "string" ? modelData : modelData.label
                        readonly property bool active: segRoot.currentValue === optId

                        implicitWidth: segTxt.implicitWidth + 18
                        height: 28
                        radius: 14
                        color: active ? "transparent" : (segM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh)
                        Behavior on color { ColorAnimation { duration: Motion.fast } }
                        scale: segM.pressed ? 0.93 : 1.0
                        Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }

                        Text {
                            id: segTxt
                            anchors.centerIn: parent
                            text: optLabel
                            color: active ? Theme.fgPrimaryContainer : Theme.fgSurface
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            font.weight: active ? Font.DemiBold : Font.Normal
                        }

                        MouseArea {
                            id: segM
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: segRoot.selected(optId)
                        }
                    }
                }
            }
        }
    }

    component StepperRow: Rectangle {
        id: stepRoot
        property string label: ""
        property string keywords: ""
        property real value: 0
        property real step: 1
        property real minVal: 0
        property real maxVal: 100
        property string suffix: ""
        property int decimals: 0
        signal valueChangedRequest(real nextVal)
        readonly property bool searchHit: root.searching && root.matchesSearch(label + " " + keywords)
        readonly property bool cardTitleMatches: parent && parent.parent && parent.parent.isUmbrielCard ? parent.parent.titleMatches : false
        readonly property bool rowShown: !root.searching || searchHit || cardTitleMatches
        property real rowAnimHeight: rowShown ? 40 : 0
        property real rowAnimMargin: rowShown ? 8 : 0

        visible: opacity > 0.01 || rowAnimHeight > 0.5 || rowAnimMargin > 0.5
        opacity: rowShown ? 1.0 : 0.0
        clip: opacity < 0.99 || rowAnimHeight < 39
        onValueChanged: valPopAnim.restart()

        Layout.fillWidth: true
        Layout.minimumHeight: 0
        Layout.preferredHeight: rowAnimHeight
        Layout.maximumHeight: rowAnimHeight
        Layout.bottomMargin: rowAnimMargin
        implicitHeight: rowAnimHeight
        Behavior on opacity { enabled: root.animateSearch; NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        Behavior on rowAnimHeight { enabled: root.animateSearch; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on rowAnimMargin { enabled: root.animateSearch; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        radius: 12
        color: Theme.surfaceContainerHigh
        border.width: 1
        border.color: searchHit ? Theme.alpha(Theme.primary, 0.65) : "transparent"
        Behavior on border.color { ColorAnimation { duration: Motion.fast } }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 8
            spacing: 8

            Text {
                Layout.fillWidth: true
                text: label
                color: Theme.fgSurface
                font.family: Theme.fontSans
                font.pixelSize: 12
                font.weight: Font.Medium
                elide: Text.ElideRight
            }

            Rectangle {
                width: 26
                height: 26
                radius: 13
                color: minusM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainer
                Behavior on color { ColorAnimation { duration: Motion.fast } }
                scale: minusM.pressed ? 0.86 : (minusM.containsMouse ? 1.06 : 1.0)
                Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                Text { anchors.centerIn: parent; text: "−"; color: Theme.fgSurface; font.pixelSize: 14; font.weight: Font.Bold }
                MouseArea {
                    id: minusM
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const next = Math.max(minVal, Number((value - step).toFixed(decimals)));
                        if (next !== value) valueChangedRequest(next);
                    }
                }
            }

            Text {
                id: stepValTxt
                Layout.minimumWidth: 52
                horizontalAlignment: Text.AlignHCenter
                text: value.toFixed(decimals) + suffix
                color: Theme.primary
                font.family: Theme.fontMono
                font.pixelSize: 12
                font.weight: Font.Bold

                SequentialAnimation on scale {
                    id: valPopAnim
                    running: false
                    NumberAnimation { to: 1.18; duration: 75; easing.type: Easing.OutQuad }
                    SpringAnimation { to: 1.0; spring: Motion.spatialSpring; damping: Motion.spatialDamping }
                }
            }

            Rectangle {
                width: 26
                height: 26
                radius: 13
                color: plusM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainer
                Behavior on color { ColorAnimation { duration: Motion.fast } }
                scale: plusM.pressed ? 0.86 : (plusM.containsMouse ? 1.06 : 1.0)
                Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                Text { anchors.centerIn: parent; text: "+"; color: Theme.fgSurface; font.pixelSize: 14; font.weight: Font.Bold }
                MouseArea {
                    id: plusM
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const next = Math.min(maxVal, Number((value + step).toFixed(decimals)));
                        if (next !== value) valueChangedRequest(next);
                    }
                }
            }
        }
    }

    // =========================================================================
    // 1. LAYOUT
    // =========================================================================
    ColumnLayout {
        id: tabLayout
        visible: root.searching ? (Boolean(root.tabMatches.layout) || implicitHeight > 0.5) : (root.currentTab === "layout")
        Layout.fillWidth: true
        spacing: 0

        UmbrielCard {
            title: "General Layout"

            SegRow {
                label: "Default layout mode"
                options: ["scrolling", "dwindle", "master", "stacking"]
                currentValue: root.val("layout", "mode", "scrolling")
                onSelected: v => root.setKey("layout", "mode", v)
            }

            StepperRow {
                label: "Window gap"
                value: root.val("layout", "gap", 8)
                step: 2; minVal: 0; maxVal: 100; suffix: " px"
                onValueChangedRequest: v => root.setKey("layout", "gap", Math.round(v))
            }

            SegRow {
                label: "Client maximize button"
                options: [{ id: "column", label: "Column" }, { id: "edges", label: "Edges" }]
                currentValue: root.val("layout", "client_maximize", "column")
                onSelected: v => root.setKey("layout", "client_maximize", v)
            }
        }

        UmbrielCard {
            title: "Scrolling Layout"

            StepperRow {
                label: "Default column width"
                value: root.val("layout", "default_extent_fraction", 0.5)
                step: 0.05; minVal: 0.1; maxVal: 4.0; decimals: 2
                onValueChangedRequest: v => root.setKey("layout.scrolling", "default_extent_fraction", v)
            }

            SegRow {
                label: "Center focused column"
                options: ["never", "always", "on_overflow"]
                currentValue: root.val("layout", "center_focused", "never")
                onSelected: v => root.setKey("layout.scrolling", "center_focused", v)
            }

            ToggleRow {
                label: "Center underfull strip"
                checked: root.val("layout", "center_underfull_strip", true)
                onToggled: v => root.setKey("layout.scrolling", "center_underfull_strip", v)
            }

            ToggleRow {
                label: "Center on overview select"
                checked: root.val("layout", "center_on_overview_select", false)
                onToggled: v => root.setKey("layout.scrolling", "center_on_overview_select", v)
            }

            StepperRow {
                label: "Wheel scroll step"
                value: root.val("layout", "scroll_step", 60)
                step: 10; minVal: 10; maxVal: 400; suffix: " px"
                onValueChangedRequest: v => root.setKey("layout.scrolling", "scroll_step", Math.round(v))
            }
        }

        UmbrielCard {
            title: "Master, Dwindle & Stacking"

            SegRow {
                label: "Master position"
                options: ["left", "right", "center"]
                currentValue: root.val("layout", "master_position", "left")
                onSelected: v => root.setKey("layout.master", "position", v)
            }

            StepperRow {
                label: "Master width fraction"
                value: root.val("layout", "master_width", 0.55)
                step: 0.05; minVal: 0.1; maxVal: 0.9; decimals: 2
                onValueChangedRequest: v => root.setKey("layout.master", "default_width_fraction", v)
            }

            ToggleRow {
                label: "New window becomes master"
                checked: root.val("layout", "master_new_becomes_master", false)
                onToggled: v => root.setKey("layout.master", "new_becomes_master", v)
            }

            ToggleRow {
                label: "Dwindle preserve split"
                checked: root.val("layout", "dwindle_preserve_split", false)
                onToggled: v => root.setKey("layout.dwindle", "preserve_split", v)
            }

            ToggleRow {
                label: "Stacking edge drop zones"
                checked: root.val("layout", "stacking_drop_zones", true)
                onToggled: v => root.setKey("layout.stacking", "drop_zones", v)
            }
        }

        UmbrielCard {
            title: "Tab Groups"

            SegRow {
                label: "Default display"
                options: ["normal", "tabbed"]
                currentValue: root.val("layout", "tabs_default_display", "normal")
                onSelected: v => root.setKey("layout.tabs", "default_display", v)
            }

            SegRow {
                label: "New tab position"
                options: ["end", "after_active"]
                currentValue: root.val("layout", "tabs_new_position", "end")
                onSelected: v => root.setKey("layout.tabs", "new_tab_position", v)
            }

            ToggleRow {
                label: "Middle-click closes tab"
                checked: root.val("layout", "tabs_middle_click_closes", false)
                onToggled: v => root.setKey("layout.tabs", "middle_click_closes", v)
            }

            ToggleRow {
                label: "Scroll switches tabs"
                checked: root.val("layout", "tabs_scroll_switches", true)
                onToggled: v => root.setKey("layout.tabs", "scroll_switches_tabs", v)
            }
        }

        UmbrielCard {
            title: "Extra Struts (Margins)"
            StepperRow {
                label: "Top strut"; value: root.val("layout", "struts_top", 0)
                step: 4; minVal: -100; maxVal: 200; suffix: " px"
                onValueChangedRequest: v => root.setKey("layout.struts", "top", Math.round(v))
            }
            StepperRow {
                label: "Bottom strut"; value: root.val("layout", "struts_bottom", 0)
                step: 4; minVal: -100; maxVal: 200; suffix: " px"
                onValueChangedRequest: v => root.setKey("layout.struts", "bottom", Math.round(v))
            }
            StepperRow {
                label: "Left strut"; value: root.val("layout", "struts_left", 0)
                step: 4; minVal: -100; maxVal: 200; suffix: " px"
                onValueChangedRequest: v => root.setKey("layout.struts", "left", Math.round(v))
            }
            StepperRow {
                label: "Right strut"; value: root.val("layout", "struts_right", 0)
                step: 4; minVal: -100; maxVal: 200; suffix: " px"
                onValueChangedRequest: v => root.setKey("layout.struts", "right", Math.round(v))
            }
        }
    }

    // =========================================================================
    // 2. APPEARANCE
    // =========================================================================
    ColumnLayout {
        id: tabLooks
        visible: root.searching ? (Boolean(root.tabMatches.looks) || implicitHeight > 0.5) : (root.currentTab === "looks")
        Layout.fillWidth: true
        spacing: 0

        UmbrielCard {
            title: "Windows & Borders"

            StepperRow {
                label: "Border width"; value: root.val("appearance", "border_width", 2)
                step: 1; minVal: 0; maxVal: 20; suffix: " px"
                onValueChangedRequest: v => root.setKey("appearance", "border_width", Math.round(v))
            }
            StepperRow {
                label: "Outer border width"; value: root.val("appearance", "outer_border_width", 0)
                step: 1; minVal: 0; maxVal: 20; suffix: " px"
                onValueChangedRequest: v => root.setKey("appearance", "outer_border_width", Math.round(v))
            }
            StepperRow {
                label: "Window corner radius"; value: root.val("appearance", "corner_radius", 10)
                step: 2; minVal: 0; maxVal: 48; suffix: " px"
                onValueChangedRequest: v => root.setKey("appearance", "corner_radius", Math.round(v))
            }
            StepperRow {
                label: "Drag opacity"; value: root.val("appearance", "drag_opacity", 0.75)
                step: 0.05; minVal: 0.1; maxVal: 1.0; decimals: 2
                onValueChangedRequest: v => root.setKey("appearance", "drag_opacity", v)
            }
            ToggleRow {
                label: "Prefer server-side decorations (no CSD)"
                checked: root.val("appearance", "prefer_no_csd", true)
                onToggled: v => root.setKey("appearance", "prefer_no_csd", v)
            }
            ToggleRow {
                label: "Opaque fullscreen"
                checked: root.val("appearance", "opaque_fullscreen", true)
                onToggled: v => root.setKey("appearance", "opaque_fullscreen", v)
            }
        }

        UmbrielCard {
            title: "Blur"

            ToggleRow {
                label: "Enable blur"
                checked: root.val("appearance", "blur_enabled", true)
                onToggled: v => root.setKey("appearance.blur", "enabled", v)
            }
            StepperRow {
                label: "Blur radius"; value: root.val("appearance", "blur_radius", 5)
                step: 1; minVal: 0; maxVal: 100
                onValueChangedRequest: v => root.setKey("appearance.blur", "radius", Math.round(v))
            }
            StepperRow {
                label: "Blur passes"; value: root.val("appearance", "blur_passes", 2)
                step: 1; minVal: 0; maxVal: 8
                onValueChangedRequest: v => root.setKey("appearance.blur", "passes", Math.round(v))
            }
            StepperRow {
                label: "Blur noise"; value: root.val("appearance", "blur_noise", 0.02)
                step: 0.01; minVal: 0.0; maxVal: 1.0; decimals: 2
                onValueChangedRequest: v => root.setKey("appearance.blur", "noise", v)
            }
            StepperRow {
                label: "Blur brightness"; value: root.val("appearance", "blur_brightness", 0.9)
                step: 0.05; minVal: 0.0; maxVal: 2.0; decimals: 2
                onValueChangedRequest: v => root.setKey("appearance.blur", "brightness", v)
            }
            StepperRow {
                label: "Blur contrast"; value: root.val("appearance", "blur_contrast", 0.9)
                step: 0.05; minVal: 0.0; maxVal: 2.0; decimals: 2
                onValueChangedRequest: v => root.setKey("appearance.blur", "contrast", v)
            }
            StepperRow {
                label: "Blur saturation"; value: root.val("appearance", "blur_saturation", 1.1)
                step: 0.05; minVal: 0.0; maxVal: 2.0; decimals: 2
                onValueChangedRequest: v => root.setKey("appearance.blur", "saturation", v)
            }
            ToggleRow {
                label: "Optimized wallpaper blur"
                checked: root.val("appearance", "blur_optimized", true)
                onToggled: v => root.setKey("appearance.blur", "optimized", v)
            }
            ToggleRow {
                label: "Honor client blur requests"
                checked: root.val("appearance", "blur_client_requests", true)
                onToggled: v => root.setKey("appearance.blur", "client_requests", v)
            }
        }

        UmbrielCard {
            title: "Shadows"
            ToggleRow {
                label: "Enable window shadows"
                checked: root.val("appearance", "shadow_enabled", true)
                onToggled: v => root.setKey("appearance.shadow", "enabled", v)
            }
            StepperRow {
                label: "Shadow softness"; value: root.val("appearance", "shadow_softness", 10)
                step: 2; minVal: 0; maxVal: 100
                onValueChangedRequest: v => root.setKey("appearance.shadow", "softness", Math.round(v))
            }
            StepperRow {
                label: "Shadow X offset"; value: root.val("appearance", "shadow_offset_x", 2)
                step: 1; minVal: -50; maxVal: 50; suffix: " px"
                onValueChangedRequest: v => root.setKey("appearance.shadow", "offset_x", Math.round(v))
            }
            StepperRow {
                label: "Shadow Y offset"; value: root.val("appearance", "shadow_offset_y", 2)
                step: 1; minVal: -50; maxVal: 50; suffix: " px"
                onValueChangedRequest: v => root.setKey("appearance.shadow", "offset_y", Math.round(v))
            }
        }

        UmbrielCard {
            title: "Title Bar & Tab Bar"

            SegRow {
                label: "Title bar mode"
                options: ["off", "on", "negotiated", "forced"]
                currentValue: root.val("appearance", "title_bar_mode", "off")
                onSelected: v => root.setKey("appearance.title_bar", "mode", v)
            }
            StepperRow {
                label: "Title bar height"; value: root.val("appearance", "title_bar_height", 28)
                step: 2; minVal: 16; maxVal: 64; suffix: " px"
                onValueChangedRequest: v => root.setKey("appearance.title_bar", "height", Math.round(v))
            }
            SegRow {
                label: "Title bar buttons side"
                options: ["left", "right"]
                currentValue: root.val("appearance", "title_bar_button_position", "right")
                onSelected: v => root.setKey("appearance.title_bar", "button_position", v)
            }
            SegRow {
                label: "Title bar button glyphs"
                options: ["always", "hover", "never"]
                currentValue: root.val("appearance", "title_bar_button_glyph", "hover")
                onSelected: v => root.setKey("appearance.title_bar", "button_glyph", v)
            }
            ToggleRow {
                label: "Show tab group bar"
                checked: root.val("appearance", "tab_bar_visible", true)
                onToggled: v => root.setKey("appearance.tab_bar", "visible", v)
            }
            SegRow {
                label: "Tab bar style"
                options: ["titles", "indicator"]
                currentValue: root.val("appearance", "tab_bar_style", "titles")
                onSelected: v => root.setKey("appearance.tab_bar", "style", v)
            }
            SegRow {
                label: "Tab bar position"
                options: ["top", "bottom", "left", "right"]
                currentValue: root.val("appearance", "tab_bar_position", "top")
                onSelected: v => root.setKey("appearance.tab_bar", "position", v)
            }
        }
    }

    // =========================================================================
    // 3. EFFECTS & ANIMATIONS
    // =========================================================================
    ColumnLayout {
        id: tabEffects
        visible: root.searching ? (Boolean(root.tabMatches.effects) || implicitHeight > 0.5) : (root.currentTab === "effects")
        Layout.fillWidth: true
        spacing: 0

        UmbrielCard {
            title: "Shader Effects"

            SegRow {
                label: "Border effect"
                options: {
                    const effs = (root.cfgData.available_effects && root.cfgData.available_effects.border) || [];
                    return [{ id: "", label: "None" }, ...effs.map(e => ({ id: e, label: e }))];
                }
                currentValue: root.val("effects", "border", "")
                onSelected: v => root.sendPatch({ action: "set_effect", kind: "border", name: v })
            }

            ToggleRow {
                label: "Draw border effect on unfocused windows"
                checked: root.val("effects", "border_unfocused", false)
                onToggled: v => root.setKey("effects", "border_unfocused", v)
            }

            SegRow {
                label: "Cursor effect"
                options: {
                    const effs = (root.cfgData.available_effects && root.cfgData.available_effects.cursor) || [];
                    return [{ id: "", label: "None" }, ...effs.map(e => ({ id: e, label: e }))];
                }
                currentValue: root.val("effects", "cursor", "")
                onSelected: v => root.sendPatch({ action: "set_effect", kind: "cursor", name: v })
            }

            SegRow {
                label: "Window effect"
                options: {
                    const effs = (root.cfgData.available_effects && root.cfgData.available_effects.window) || [];
                    return [{ id: "", label: "None" }, ...effs.map(e => ({ id: e, label: e }))];
                }
                currentValue: root.val("effects", "window", "")
                onSelected: v => root.sendPatch({ action: "set_effect", kind: "window", name: v })
            }

            SegRow {
                label: "Screen effect"
                options: {
                    const effs = (root.cfgData.available_effects && root.cfgData.available_effects.screen) || [];
                    return [{ id: "", label: "None" }, ...effs.map(e => ({ id: e, label: e }))];
                }
                currentValue: root.val("effects", "screen", "")
                onSelected: v => root.sendPatch({ action: "set_effect", kind: "screen", name: v })
            }

            ToggleRow {
                label: "Include effects in screen captures"
                checked: root.val("effects", "in_capture", false)
                onToggled: v => root.setKey("effects", "in_capture", v)
            }

            StepperRow {
                label: "Effects max FPS (0 = monitor Hz)"
                value: root.val("effects", "max_fps", 0)
                step: 15; minVal: 0; maxVal: 240
                onValueChangedRequest: v => root.setKey("effects", "max_fps", Math.round(v))
            }
        }

        UmbrielCard {
            title: "Animations & Physics"

            ToggleRow {
                label: "Enable animations"
                checked: root.val("effects", "anim_enabled", true)
                onToggled: v => root.setKey("animation", "enabled", v)
            }

            StepperRow {
                label: "Default animation duration"
                value: root.val("effects", "anim_duration_ms", 250)
                step: 25; minVal: 50; maxVal: 1500; suffix: " ms"
                onValueChangedRequest: v => root.setKey("animation", "duration_ms", Math.round(v))
            }

            SegRow {
                label: "Window open style"
                options: ["popin", "zoom", "slide", "fade", "none"]
                currentValue: root.val("effects", "windows_in_style", "popin")
                onSelected: v => root.setKey("animation.windows_in", "style", v)
            }

            SegRow {
                label: "Window close style"
                options: ["popin", "zoom", "slide", "fade"]
                currentValue: root.val("effects", "windows_out_style", "popin")
                onSelected: v => root.setKey("animation.windows_out", "style", v)
            }

            SegRow {
                label: "Workspace switch style"
                options: ["slide", "reveal"]
                currentValue: root.val("effects", "workspace_style", "slide")
                onSelected: v => root.sendPatch({ action: "set_workspace_style", style: v })
            }

            ToggleRow {
                label: "Elastic window drag physics"
                subtitle: "Wobbly jelly deformation while dragging windows"
                checked: root.val("effects", "drag_physics", false)
                onToggled: v => root.setKey("animation.windows_drag", "physics", v)
            }

            ToggleRow {
                label: "Dim unfocused windows"
                checked: root.val("effects", "dim_unfocused_enabled", false)
                onToggled: v => root.setKey("animation.dim_unfocused", "enabled", v)
            }

            StepperRow {
                label: "Unfocused dim strength"
                value: root.val("effects", "dim_unfocused_dim", 0.0)
                step: 0.05; minVal: 0.0; maxVal: 1.0; decimals: 2
                onValueChangedRequest: v => root.setKey("animation.dim_unfocused", "dim", v)
            }

            StepperRow {
                label: "Modal dialog backdrop dim"
                value: root.val("effects", "dialogs_dim", 0.3)
                step: 0.05; minVal: 0.0; maxVal: 1.0; decimals: 2
                onValueChangedRequest: v => root.setKey("animation.dialogs", "dim", v)
            }

            StepperRow {
                label: "Scratchpad backdrop dim"
                value: root.val("effects", "scratchpad_dim", 0.8)
                step: 0.05; minVal: 0.0; maxVal: 1.0; decimals: 2
                onValueChangedRequest: v => root.setKey("animation.scratchpad", "dim", v)
            }

            ToggleRow {
                label: "Blur scratchpad backdrop"
                checked: root.val("effects", "scratchpad_blur", false)
                onToggled: v => root.setKey("animation.scratchpad", "blur", v)
            }
        }
    }

    // =========================================================================
    // 4. OVERVIEW & HOT CORNERS
    // =========================================================================
    ColumnLayout {
        id: tabOverview
        visible: root.searching ? (Boolean(root.tabMatches.overview) || implicitHeight > 0.5) : (root.currentTab === "overview")
        Layout.fillWidth: true
        spacing: 0

        UmbrielCard {
            title: "Workspace Overview"

            StepperRow {
                label: "Overview zoom"
                value: root.val("overview", "zoom", 0.5)
                step: 0.05; minVal: 0.1; maxVal: 0.75; decimals: 2
                onValueChangedRequest: v => root.setKey("overview", "zoom", v)
            }
            ToggleRow {
                label: "Blur overview background"
                checked: root.val("overview", "background_blur", true)
                onToggled: v => root.setKey("overview", "background_blur", v)
            }
            ToggleRow {
                label: "Show window titles"
                checked: root.val("overview", "titles", true)
                onToggled: v => root.setKey("overview", "titles", v)
            }
            ToggleRow {
                label: "Show close buttons"
                checked: root.val("overview", "close_buttons", true)
                onToggled: v => root.setKey("overview", "close_buttons", v)
            }
            ToggleRow {
                label: "Show shortcut badges"
                checked: root.val("overview", "shortcuts", true)
                onToggled: v => root.setKey("overview", "shortcuts", v)
            }
            ToggleRow {
                label: "Show workspace wallpaper"
                checked: root.val("overview", "workspace_wallpaper", true)
                onToggled: v => root.setKey("overview", "workspace_wallpaper", v)
            }
            ToggleRow {
                label: "Spread across all outputs"
                checked: root.val("overview", "spread_all_outputs", true)
                onToggled: v => root.setKey("overview.spread", "all_outputs", v)
            }
            ToggleRow {
                label: "Spread across all workspaces"
                checked: root.val("overview", "spread_all_workspaces", true)
                onToggled: v => root.setKey("overview.spread", "all_workspaces", v)
            }
        }

        UmbrielCard {
            title: "Hot Corners"

            ToggleRow {
                label: "Top-left hot corner"
                checked: root.val("overview", "tl_enabled", false)
                onToggled: v => root.setKey("hot_corners.top_left", "enabled", v)
            }
            StepperRow {
                label: "Top-left delay"
                value: root.val("overview", "tl_delay_ms", 500)
                step: 50; minVal: 0; maxVal: 2000; suffix: " ms"
                onValueChangedRequest: v => root.setKey("hot_corners.top_left", "delay_ms", Math.round(v))
            }
            ToggleRow {
                label: "Top-right hot corner"
                checked: root.val("overview", "tr_enabled", false)
                onToggled: v => root.setKey("hot_corners.top_right", "enabled", v)
            }
            ToggleRow {
                label: "Bottom-left hot corner"
                checked: root.val("overview", "bl_enabled", false)
                onToggled: v => root.setKey("hot_corners.bottom_left", "enabled", v)
            }
            ToggleRow {
                label: "Bottom-right hot corner"
                checked: root.val("overview", "br_enabled", false)
                onToggled: v => root.setKey("hot_corners.bottom_right", "enabled", v)
            }
        }
    }

    // =========================================================================
    // 5. INPUT & FOCUS
    // =========================================================================
    ColumnLayout {
        id: tabInput
        visible: root.searching ? (Boolean(root.tabMatches.input) || implicitHeight > 0.5) : (root.currentTab === "input")
        Layout.fillWidth: true
        spacing: 0

        UmbrielCard {
            title: "Focus & Pointer"

            SegRow {
                label: "Focus follows mouse"
                options: ["off", "sloppy", "always"]
                currentValue: root.val("input", "follows_mouse", "off")
                onSelected: v => root.setKey("input.focus", "follows_mouse", v)
            }
            ToggleRow {
                label: "Hover raises focused window"
                checked: root.val("input", "hover_raises", true)
                onToggled: v => root.setKey("input.focus", "hover_raises", v)
            }
            ToggleRow {
                label: "Refocus raises window"
                checked: root.val("input", "refocus_raises", true)
                onToggled: v => root.setKey("input.focus", "refocus_raises", v)
            }
            ToggleRow {
                label: "Cursor follows focus"
                checked: root.val("input", "cursor_follows_focus", false)
                onToggled: v => root.setKey("input.cursor", "follows_focus", v)
            }
            ToggleRow {
                label: "Middle-click paste"
                checked: root.val("input", "middle_click_paste", true)
                onToggled: v => root.setKey("input", "middle_click_paste", v)
            }
            ToggleRow {
                label: "Client window drag"
                checked: root.val("input", "client_window_drag", true)
                onToggled: v => root.setKey("input", "client_window_drag", v)
            }
            SegRow {
                label: "Window drag toggle"
                options: ["none", "floating", "pinned"]
                currentValue: root.val("input", "window_drag_toggle", "none")
                onSelected: v => root.setKey("input", "window_drag_toggle", v)
            }
            SegRow {
                label: "Mod + Right double-click"
                options: ["none", "maximize"]
                currentValue: root.val("input", "mod_right_double_click", "none")
                onSelected: v => root.setKey("input", "mod_right_double_click", v)
            }
        }

        UmbrielCard {
            title: "Keyboard"

            ToggleRow {
                label: "Enable NumLock on connect"
                checked: root.val("input", "numlock_toggle", false)
                onToggled: v => root.setKey("input.keyboard", "numlock_toggle", v)
            }
            StepperRow {
                label: "Key repeat delay"
                value: root.val("input", "repeat_delay", 600)
                step: 50; minVal: 100; maxVal: 2000; suffix: " ms"
                onValueChangedRequest: v => root.setKey("input.keyboard", "repeat_delay", Math.round(v))
            }
            StepperRow {
                label: "Key repeat rate"
                value: root.val("input", "repeat_rate", 25)
                step: 5; minVal: 5; maxVal: 120; suffix: "/s"
                onValueChangedRequest: v => root.setKey("input.keyboard", "repeat_rate", Math.round(v))
            }
            SegRow {
                label: "Track keyboard layout"
                options: ["global", "window"]
                currentValue: root.val("input", "track_layout", "global")
                onSelected: v => root.setKey("input.keyboard", "track_layout", v)
            }
        }

        UmbrielCard {
            title: "Touchpad"

            ToggleRow {
                label: "Touchpad enabled"
                checked: root.val("input", "tp_enabled", true)
                onToggled: v => root.setKey("input.touchpad", "enabled", v)
            }
            ToggleRow {
                label: "Natural scroll"
                checked: root.val("input", "tp_natural_scroll", false)
                onToggled: v => root.setKey("input.touchpad", "natural_scroll", v)
            }
            ToggleRow {
                label: "Tap to click"
                checked: root.val("input", "tp_tap", true)
                onToggled: v => root.setKey("input.touchpad", "tap", v)
            }
            ToggleRow {
                label: "Disable while typing"
                checked: root.val("input", "tp_dwt", true)
                onToggled: v => root.setKey("input.touchpad", "disable_while_typing", v)
            }
            ToggleRow {
                label: "Disable on external mouse"
                checked: root.val("input", "tp_disable_ext", false)
                onToggled: v => root.setKey("input.touchpad", "disable_on_external_mouse", v)
            }
            SegRow {
                label: "Click method"
                options: ["button_areas", "clickfinger"]
                currentValue: root.val("input", "tp_click_method", "button_areas")
                onSelected: v => root.setKey("input.touchpad", "click_method", v)
            }
            SegRow {
                label: "Scroll method"
                options: ["two_finger", "edge", "none"]
                currentValue: root.val("input", "tp_scroll_method", "two_finger")
                onSelected: v => root.setKey("input.touchpad", "scroll_method", v)
            }
            SegRow {
                label: "Touchpad acceleration"
                options: ["adaptive", "flat"]
                currentValue: root.val("input", "tp_accel", "adaptive")
                onSelected: v => root.setKey("input.touchpad", "accel_profile", v)
            }
            StepperRow {
                label: "Touchpad sensitivity"
                value: root.val("input", "tp_sensitivity", 0.0)
                step: 0.1; minVal: -1.0; maxVal: 1.0; decimals: 1
                onValueChangedRequest: v => root.setKey("input.touchpad", "sensitivity", v)
            }
        }

        UmbrielCard {
            title: "Mouse & Cursor"

            ToggleRow {
                label: "Mouse natural scroll"
                checked: root.val("input", "mouse_natural_scroll", false)
                onToggled: v => root.setKey("input.mouse", "natural_scroll", v)
            }
            SegRow {
                label: "Mouse acceleration"
                options: ["adaptive", "flat"]
                currentValue: root.val("input", "mouse_accel", "adaptive")
                onSelected: v => root.setKey("input.mouse", "accel_profile", v)
            }
            StepperRow {
                label: "Mouse sensitivity"
                value: root.val("input", "mouse_sensitivity", 0.0)
                step: 0.1; minVal: -1.0; maxVal: 1.0; decimals: 1
                onValueChangedRequest: v => root.setKey("input.mouse", "sensitivity", v)
            }
            StepperRow {
                label: "Cursor size"
                value: root.val("input", "cursor_size", 24)
                step: 2; minVal: 12; maxVal: 96; suffix: " px"
                onValueChangedRequest: v => root.setKey("input.cursor", "size", Math.round(v))
            }
            ToggleRow {
                label: "Hardware cursor"
                checked: root.val("input", "cursor_hardware", true)
                onToggled: v => root.setKey("input.cursor", "hardware_cursor", v)
            }
            ToggleRow {
                label: "Hide cursor while typing"
                checked: root.val("input", "cursor_hide_typing", false)
                onToggled: v => root.setKey("input.cursor", "hide_when_typing", v)
            }
        }
    }

    // =========================================================================
    // 6. KEYBINDS
    // =========================================================================
    ColumnLayout {
        id: tabBinds
        readonly property bool shown: root.searching ? Boolean(root.tabMatches.binds) : (root.currentTab === "binds")
        visible: root.searching ? (opacity > 0.01 || Layout.preferredHeight > 0.5 || Layout.bottomMargin > 0.5) : shown
        opacity: shown ? 1.0 : 0.0
        clip: root.searching && opacity < 0.99
        Layout.fillWidth: true
        Layout.minimumHeight: 0
        Layout.preferredHeight: shown ? implicitHeight : 0
        Layout.maximumHeight: shown ? implicitHeight : Layout.preferredHeight
        Layout.bottomMargin: shown ? 10 : 0
        spacing: 8

        Behavior on opacity {
            enabled: root.animateSearch
            NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
        }
        Behavior on Layout.preferredHeight {
            enabled: root.animateSearch
            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
        }
        Behavior on Layout.bottomMargin {
            enabled: root.animateSearch
            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
        }

        Text {
            visible: root.searching
            text: "Keybinds"
            color: Theme.fgSurface
            font.family: Theme.fontSans
            font.pixelSize: 13
            font.weight: Font.DemiBold
            Layout.topMargin: 2
        }

        RowLayout {
            visible: !root.searching
            Layout.fillWidth: true
            spacing: 8

            Rectangle {
                Layout.fillWidth: true
                height: 34
                radius: 17
                color: Theme.surfaceContainerHigh
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 6
                    Text { text: "󰍉"; color: Theme.fgSurfaceVariant; font.family: Theme.fontMono; font.pixelSize: 13 }
                    TextInput {
                        id: bindSearchInput
                        Layout.fillWidth: true
                        color: Theme.fgSurface
                        font.family: Theme.fontSans
                        font.pixelSize: 12
                        clip: true
                        onTextChanged: root.bindQuery = text.toLowerCase().trim()
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: bindSearchInput.text.length === 0
                            text: "Search keybinds or actions..."
                            color: Theme.fgSurfaceVariant
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                        }
                    }
                }
            }

            Rectangle {
                implicitWidth: addBindTxt.implicitWidth + 20
                height: 34
                radius: 17
                color: Theme.primaryContainer
                Text {
                    id: addBindTxt
                    anchors.centerIn: parent
                    text: "+ Add"
                    color: Theme.fgPrimaryContainer
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        root.editingOldKey = "";
                        root.editingKey = "";
                        root.editingAction = "spawn ";
                        root.editingRepeat = false;
                        root.editingLocked = false;
                        root.editingInhibited = false;
                        keyInput.text = "";
                        actInput.text = "spawn ";
                        root.bindEditorOpen = true;
                    }
                }
            }
        }

        Item {
            id: bindEditorWrap
            Layout.fillWidth: true
            Layout.preferredHeight: root.bindEditorOpen ? bindEditorCard.implicitHeight : 0
            visible: Layout.preferredHeight > 0.5 || root.bindEditorOpen
            opacity: root.bindEditorOpen ? 1.0 : 0.0
            scale: root.bindEditorOpen ? 1.0 : 0.96
            clip: true

            Behavior on Layout.preferredHeight { SpringAnimation { spring: Motion.morphSpring; damping: 0.78; epsilon: 0.5 } }
            Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
            Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }

            UmbrielCard {
                id: bindEditorCard
                width: parent.width
                title: root.editingOldKey ? ("Edit " + root.editingOldKey) : "New keybind"

                // Hidden focus target while recording a shortcut
                Item {
                    id: keyRecorderFocus
                    focus: root.recordingKeys
                    Keys.onPressed: event => {
                        if (!root.recordingKeys) return;
                        if (event.key === Qt.Key_Escape && (event.modifiers & ~Qt.KeypadModifier) === Qt.NoModifier &&
                            !root.heldMod && !root.heldCtrl && !root.heldAlt && !root.heldShift) {
                            root.recordingKeys = false;
                            event.accepted = true;
                            return;
                        }
                        const chord = root.qtKeyToUmbriel(event);
                        if (chord.length > 0) {
                            keyInput.text = chord;
                            root.editingKey = chord;
                            root.recordingKeys = false;
                        }
                        event.accepted = true;
                    }
                    Keys.onReleased: event => {
                        if (!root.recordingKeys) return;
                        root.handleRecordKeyRelease(event);
                        event.accepted = true;
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Rectangle {
                        Layout.fillWidth: true
                        height: 34
                        radius: 10
                        color: Theme.surfaceContainerHigh
                        border.width: root.recordingKeys ? 1.5 : 0
                        border.color: Theme.primary
                        Behavior on border.color { ColorAnimation { duration: Motion.fast } }

                        TextInput {
                            id: keyInput
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            verticalAlignment: TextInput.AlignVCenter
                            visible: !root.recordingKeys
                            color: Theme.fgSurface
                            font.family: Theme.fontMono
                            font.pixelSize: 12
                            clip: true
                            onTextChanged: root.editingKey = text
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            elide: Text.ElideRight
                            visible: root.recordingKeys || keyInput.text.length === 0
                            text: root.recordingKeys ? root.heldModifiersPreview() : "Key combo (e.g. Mod+G)"
                            color: root.recordingKeys ? Theme.primary : Theme.fgSurfaceVariant
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                        }
                    }

                Rectangle {
                    implicitWidth: recLbl.implicitWidth + 22
                    height: 34
                    radius: 10
                    color: root.recordingKeys ? Theme.primary : (recM.containsMouse ? Theme.surfaceContainerHighest : Theme.primaryContainer)
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    scale: recM.pressed ? 0.93 : 1.0
                    Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }

                    Row {
                        anchors.centerIn: parent
                        spacing: 5
                        Rectangle {
                            visible: root.recordingKeys
                            anchors.verticalCenter: parent.verticalCenter
                            width: 7; height: 7; radius: 3.5
                            color: Theme.fgPrimary
                            SequentialAnimation on opacity {
                                running: root.recordingKeys
                                loops: Animation.Infinite
                                NumberAnimation { from: 1.0; to: 0.25; duration: 450; easing.type: Easing.InOutSine }
                                NumberAnimation { from: 0.25; to: 1.0; duration: 450; easing.type: Easing.InOutSine }
                            }
                        }
                        Text {
                            id: recLbl
                            text: root.recordingKeys ? "Listening..." : "󰑊 Record"
                            color: root.recordingKeys ? Theme.fgPrimary : Theme.fgPrimaryContainer
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                    }

                    MouseArea {
                        id: recM
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.recordingKeys = !root.recordingKeys;
                            if (root.recordingKeys) keyRecorderFocus.forceActiveFocus();
                        }
                    }
                }
            }

            Rectangle {
                Layout.fillWidth: true
                height: 34
                radius: 10
                color: Theme.surfaceContainerHigh
                TextInput {
                    id: actInput
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.fgSurface
                    font.family: Theme.fontMono
                    font.pixelSize: 12
                    clip: true
                    onTextChanged: root.editingAction = text
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: actInput.text.length === 0
                        text: "Action (e.g. spawn kitty or workspace-next)"
                        color: Theme.fgSurfaceVariant
                        font.family: Theme.fontSans
                        font.pixelSize: 11
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                ToggleRow {
                    Layout.fillWidth: true
                    label: "Repeat"
                    checked: root.bindEditorOpen && root.editingRepeat
                    onToggled: v => root.editingRepeat = v
                }
                ToggleRow {
                    Layout.fillWidth: true
                    label: "On lock"
                    checked: root.bindEditorOpen && root.editingLocked
                    onToggled: v => root.editingLocked = v
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Item { Layout.fillWidth: true }
                Rectangle {
                    implicitWidth: 66; height: 30; radius: 15
                    color: Theme.surfaceContainerHigh
                    Text { anchors.centerIn: parent; text: "Cancel"; color: Theme.fgSurface; font.pixelSize: 11 }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.recordingKeys = false; root.bindEditorOpen = false; } }
                }
                Rectangle {
                    implicitWidth: 66; height: 30; radius: 15
                    color: Theme.primary
                    Text { anchors.centerIn: parent; text: "Save"; color: Theme.fgPrimary; font.pixelSize: 11; font.weight: Font.DemiBold }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.sendPatch({
                                action: "set_bind",
                                old_key: root.editingOldKey,
                                key: root.editingKey,
                                bind_action: root.editingAction,
                                repeat: root.editingRepeat,
                                allow_when_locked: root.editingLocked,
                                allow_when_inhibited: root.editingInhibited
                            });
                            root.recordingKeys = false;
                            root.bindEditorOpen = false;
                        }
                    }
                }
            }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4

            Repeater {
                model: {
                    const list = root.cfgData.keybinds || [];
                    if (root.searching) {
                        return list.filter(b => root.matchesSearch(b.key + " " + b.action + " keybinds shortcuts"));
                    }
                    if (!root.bindQuery) return list;
                    return list.filter(b =>
                        b.key.toLowerCase().includes(root.bindQuery) ||
                        b.action.toLowerCase().includes(root.bindQuery)
                    );
                }
                delegate: Rectangle {
                    id: bindRow
                    required property var modelData
                    readonly property bool isEditing: root.editingOldKey === modelData.key && !root.bindEditorOpen

                    Layout.fillWidth: true
                    Layout.preferredHeight: isEditing ? (40 + rowEditCol.implicitHeight + 12) : 40
                    clip: true
                    radius: isEditing ? 16 : 12
                    border.width: isEditing ? 1 : 0
                    border.color: isEditing ? Theme.alpha(Theme.primary, 0.5) : "transparent"
                    color: isEditing
                        ? Theme.surfaceContainerLow
                        : (bindRowM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh)

                    Behavior on Layout.preferredHeight { SpringAnimation { spring: Motion.morphSpring; damping: 0.78; epsilon: 0.5 } }
                    Behavior on radius { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping } }
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    Behavior on border.color { ColorAnimation { duration: Motion.fast } }

                    // Top compact header row
                    Item {
                        id: rowHeader
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        height: 40

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 8
                            spacing: 8

                            Rectangle {
                                implicitWidth: Math.min(140, keyChipTxt.implicitWidth + 14)
                                height: 24
                                radius: 8
                                color: Theme.primaryContainer
                                Text {
                                    id: keyChipTxt
                                    anchors.centerIn: parent
                                    width: Math.min(126, implicitWidth)
                                    elide: Text.ElideRight
                                    text: modelData.key
                                    color: Theme.fgPrimaryContainer
                                    font.family: Theme.fontMono
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: modelData.action
                                color: Theme.fgSurface
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                            }

                            Rectangle {
                                width: 24; height: 24; radius: 12
                                color: delBindM.containsMouse ? Theme.error : "transparent"
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                                Text {
                                    anchors.centerIn: parent
                                    text: "󰅖"
                                    color: delBindM.containsMouse ? Theme.fgError : Theme.fgSurfaceVariant
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                }
                                MouseArea {
                                    id: delBindM
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (bindRow.isEditing) {
                                            root.recordingKeys = false;
                                            root.editingOldKey = "";
                                        }
                                        root.sendPatch({ action: "delete_bind", key: modelData.key });
                                    }
                                }
                            }
                        }

                        MouseArea {
                            id: bindRowM
                            anchors.fill: parent
                            anchors.rightMargin: 32
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.bindEditorOpen = false;
                                root.recordingKeys = false;
                                if (bindRow.isEditing) {
                                    root.editingOldKey = "";
                                } else {
                                    root.editingOldKey = modelData.key;
                                    root.editingKey = modelData.key;
                                    root.editingAction = modelData.action;
                                    root.editingRepeat = Boolean(modelData.repeat);
                                    root.editingLocked = Boolean(modelData.allow_when_locked);
                                    root.editingInhibited = Boolean(modelData.allow_when_inhibited);
                                    rowKeyInput.text = modelData.key;
                                    rowActInput.text = modelData.action;
                                }
                            }
                        }
                    }

                    // Inline expanded editor
                    ColumnLayout {
                        id: rowEditCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: rowHeader.bottom
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        spacing: 6
                        visible: bindRow.height > 44
                        opacity: bindRow.isEditing ? 1.0 : 0.0
                        Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }

                        Item {
                            id: rowRecFocus
                            focus: bindRow.isEditing && root.recordingKeys
                            Keys.onPressed: event => {
                                if (!bindRow.isEditing || !root.recordingKeys) return;
                                if (event.key === Qt.Key_Escape && (event.modifiers & ~Qt.KeypadModifier) === Qt.NoModifier &&
                                    !root.heldMod && !root.heldCtrl && !root.heldAlt && !root.heldShift) {
                                    root.recordingKeys = false;
                                    event.accepted = true;
                                    return;
                                }
                                const chord = root.qtKeyToUmbriel(event);
                                if (chord.length > 0) {
                                    rowKeyInput.text = chord;
                                    root.editingKey = chord;
                                    root.recordingKeys = false;
                                }
                                event.accepted = true;
                            }
                            Keys.onReleased: event => {
                                if (!bindRow.isEditing || !root.recordingKeys) return;
                                root.handleRecordKeyRelease(event);
                                event.accepted = true;
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Rectangle {
                                Layout.fillWidth: true
                                height: 32
                                radius: 10
                                color: Theme.surfaceContainerHigh
                                border.width: (bindRow.isEditing && root.recordingKeys) ? 1.5 : 0
                                border.color: Theme.primary

                                TextInput {
                                    id: rowKeyInput
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    verticalAlignment: TextInput.AlignVCenter
                                    visible: !(bindRow.isEditing && root.recordingKeys)
                                    color: Theme.fgSurface
                                    font.family: Theme.fontMono
                                    font.pixelSize: 11
                                    clip: true
                                    onTextChanged: if (bindRow.isEditing) root.editingKey = text
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    elide: Text.ElideRight
                                    visible: (bindRow.isEditing && root.recordingKeys) || rowKeyInput.text.length === 0
                                    text: (bindRow.isEditing && root.recordingKeys) ? root.heldModifiersPreview() : "Key combo"
                                    color: (bindRow.isEditing && root.recordingKeys) ? Theme.primary : Theme.fgSurfaceVariant
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                }
                            }

                            Rectangle {
                                implicitWidth: rowRecLbl.implicitWidth + 20
                                height: 32
                                radius: 10
                                color: (bindRow.isEditing && root.recordingKeys) ? Theme.primary : Theme.primaryContainer
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                                Text {
                                    id: rowRecLbl
                                    anchors.centerIn: parent
                                    text: (bindRow.isEditing && root.recordingKeys) ? "Listening..." : "󰑊 Record"
                                    color: (bindRow.isEditing && root.recordingKeys) ? Theme.fgPrimary : Theme.fgPrimaryContainer
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    font.weight: Font.DemiBold
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.recordingKeys = !root.recordingKeys;
                                        if (root.recordingKeys) rowRecFocus.forceActiveFocus();
                                    }
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            height: 32
                            radius: 10
                            color: Theme.surfaceContainerHigh
                            TextInput {
                                id: rowActInput
                                anchors.fill: parent
                                anchors.leftMargin: 10
                                anchors.rightMargin: 10
                                verticalAlignment: TextInput.AlignVCenter
                                color: Theme.fgSurface
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                                clip: true
                                onTextChanged: if (bindRow.isEditing) root.editingAction = text
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            ToggleRow {
                                Layout.fillWidth: true
                                label: "Repeat"
                                checked: bindRow.isEditing && root.editingRepeat
                                onToggled: v => root.editingRepeat = v
                            }
                            ToggleRow {
                                Layout.fillWidth: true
                                label: "On lock"
                                checked: bindRow.isEditing && root.editingLocked
                                onToggled: v => root.editingLocked = v
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            Item { Layout.fillWidth: true }
                            Rectangle {
                                implicitWidth: 62; height: 28; radius: 14
                                color: Theme.surfaceContainerHigh
                                Text { anchors.centerIn: parent; text: "Cancel"; color: Theme.fgSurface; font.pixelSize: 11 }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.recordingKeys = false;
                                        root.editingOldKey = "";
                                    }
                                }
                            }
                            Rectangle {
                                implicitWidth: 62; height: 28; radius: 14
                                color: Theme.primary
                                Text { anchors.centerIn: parent; text: "Save"; color: Theme.fgPrimary; font.pixelSize: 11; font.weight: Font.DemiBold }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.sendPatch({
                                            action: "set_bind",
                                            old_key: root.editingOldKey,
                                            key: root.editingKey,
                                            bind_action: root.editingAction,
                                            repeat: root.editingRepeat,
                                            allow_when_locked: root.editingLocked,
                                            allow_when_inhibited: root.editingInhibited
                                        });
                                        root.recordingKeys = false;
                                        root.editingOldKey = "";
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // 7. DISPLAYS / OUTPUTS
    // =========================================================================
    ColumnLayout {
        id: tabOutputs
        visible: root.searching ? (Boolean(root.tabMatches.outputs) || implicitHeight > 0.5) : (root.currentTab === "outputs")
        Layout.fillWidth: true
        spacing: 0

        UmbrielCard {
            id: arrangeCard
            title: "Display Arrangement"
            baseVisible: (root.cfgData.outputs || []).length > 0

            property var draftPositions: ({}) // config_name -> { x, y }
            property string selectedOut: ""
            property bool hasUnsaved: false

            function resetDraft() {
                const map = {};
                const outs = root.cfgData.outputs || [];
                for (let i = 0; i < outs.length; i++) {
                    map[outs[i].config_name] = { x: outs[i].pos_x || 0, y: outs[i].pos_y || 0 };
                }
                draftPositions = map;
                hasUnsaved = false;
                dispCanvas.refreshBounds();
            }

            Connections {
                target: root
                function onCfgDataChanged() { arrangeCard.resetDraft(); }
            }
            Component.onCompleted: resetDraft()

            function getPos(out) {
                const p = draftPositions[out.config_name];
                return p ? p : { x: out.pos_x || 0, y: out.pos_y || 0 };
            }

            function computeBounds() {
                const outs = root.cfgData.outputs || [];
                if (outs.length === 0) return { minX: 0, minY: 0, maxX: 1920, maxY: 1080 };
                let minX = 1e9, minY = 1e9, maxX = -1e9, maxY = -1e9;
                for (let i = 0; i < outs.length; i++) {
                    const o = outs[i];
                    const p = getPos(o);
                    const w = o.logical_w || 1920;
                    const h = o.logical_h || 1080;
                    if (p.x < minX) minX = p.x;
                    if (p.y < minY) minY = p.y;
                    if (p.x + w > maxX) maxX = p.x + w;
                    if (p.y + h > maxY) maxY = p.y + h;
                }
                return { minX: minX, minY: minY, maxX: maxX, maxY: maxY };
            }

            function snapPosition(cname, rawX, rawY, w, h) {
                const outs = root.cfgData.outputs || [];
                const others = [];
                for (let i = 0; i < outs.length; i++) {
                    if (outs[i].config_name === cname) continue;
                    const op = getPos(outs[i]);
                    others.push({
                        x: op.x,
                        y: op.y,
                        w: outs[i].logical_w || 1920,
                        h: outs[i].logical_h || 1080
                    });
                }
                if (others.length === 0) return { x: 0, y: 0 };

                function overlapsAny(cx, cy) {
                    for (let i = 0; i < others.length; i++) {
                        const o = others[i];
                        if (cx < o.x + o.w && cx + w > o.x && cy < o.y + o.h && cy + h > o.y) {
                            return true;
                        }
                    }
                    return false;
                }

                function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)); }
                function magnetAlign(val, targets) {
                    for (let i = 0; i < targets.length; i++) {
                        if (Math.abs(val - targets[i]) <= 70) return targets[i];
                    }
                    return val;
                }

                const minOverlap = 120;
                let best = null;
                let bestDist = 1e18;

                for (let i = 0; i < others.length; i++) {
                    const o = others[i];
                    const yMin = o.y - h + Math.min(minOverlap, h, o.h);
                    const yMax = o.y + o.h - Math.min(minOverlap, h, o.h);
                    const xMin = o.x - w + Math.min(minOverlap, w, o.w);
                    const xMax = o.x + o.w - Math.min(minOverlap, w, o.w);

                    const yAl = magnetAlign(clamp(rawY, yMin, yMax), [o.y, o.y + o.h - h, o.y + (o.h - h) / 2]);
                    const xAl = magnetAlign(clamp(rawX, xMin, xMax), [o.x, o.x + o.w - w, o.x + (o.w - w) / 2]);

                    const cands = [
                        { x: o.x + o.w, y: yAl }, // Right of o
                        { x: o.x - w,   y: yAl }, // Left of o
                        { x: xAl,       y: o.y + o.h }, // Below o
                        { x: xAl,       y: o.y - h }    // Above o
                    ];

                    for (let k = 0; k < cands.length; k++) {
                        const c = cands[k];
                        if (overlapsAny(c.x, c.y)) continue;
                        const d = Math.hypot(c.x - rawX, c.y - rawY);
                        if (d < bestDist) {
                            bestDist = d;
                            best = c;
                        }
                    }
                }
                if (!best) return { x: Math.round(rawX), y: Math.round(rawY) };
                return { x: Math.round(best.x), y: Math.round(best.y) };
            }

            function saveLayout() {
                const outs = root.cfgData.outputs || [];
                const payload = [];
                for (let i = 0; i < outs.length; i++) {
                    const p = getPos(outs[i]);
                    payload.push({ config_name: outs[i].config_name, x: p.x, y: p.y });
                }
                arrangeCard.hasUnsaved = false;
                root.sendPatch({ action: "set_outputs_positions", positions: payload });
            }

            // Interactive Monitor Canvas
            Rectangle {
                id: dispCanvas
                Layout.fillWidth: true
                height: 196
                radius: 14
                color: Theme.alpha(Theme.surfaceContainerLowest, 0.85)
                border.width: 1
                border.color: Theme.alpha(Theme.outlineVariant, 0.5)
                clip: true

                property var frozenBounds: ({ minX: 0, minY: 0, maxX: 1920, maxY: 1080 })
                property real dragZoom: root.draggingMonitor ? 0.68 : 1.0
                Behavior on dragZoom { SpringAnimation { spring: 8.5; damping: 0.80; epsilon: 0.002 } }

                function refreshBounds() {
                    if (!root.draggingMonitor) {
                        frozenBounds = arrangeCard.computeBounds();
                    }
                }
                Component.onCompleted: refreshBounds()
                Connections {
                    target: root
                    function onDraggingMonitorChanged() {
                        if (!root.draggingMonitor) dispCanvas.refreshBounds();
                    }
                }

                readonly property var bounds: frozenBounds
                readonly property real spanW: Math.max(1920, (bounds.maxX - bounds.minX) + 500)
                readonly property real spanH: Math.max(1080, (bounds.maxY - bounds.minY) + 400)
                readonly property real fitScale: Math.min((width - 36) / spanW, (height - 28) / spanH)
                readonly property real originX: width / 2 - ((bounds.minX + bounds.maxX) / 2) * fitScale
                readonly property real originY: height / 2 - ((bounds.minY + bounds.maxY) / 2) * fitScale

                // Subtle grid dots
                Canvas {
                    anchors.fill: parent
                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.clearRect(0, 0, width, height);
                        ctx.fillStyle = "rgba(255,255,255,0.08)";
                        for (let gx = 16; gx < width; gx += 20) {
                            for (let gy = 16; gy < height; gy += 20) {
                                ctx.fillRect(gx, gy, 1.5, 1.5);
                            }
                        }
                    }
                }

                Item {
                    id: dispStage
                    anchors.fill: parent
                    scale: dispCanvas.dragZoom
                    transformOrigin: Item.Center

                    Repeater {
                        model: root.cfgData.outputs || []
                        delegate: Rectangle {
                            id: monTile
                            required property var modelData
                            readonly property var pos: arrangeCard.getPos(modelData)
                            readonly property int lw: modelData.logical_w || 1920
                            readonly property int lh: modelData.logical_h || 1080
                            readonly property bool isSel: arrangeCard.selectedOut === modelData.config_name
                            property bool dragging: false

                            x: dispCanvas.originX + pos.x * dispCanvas.fitScale
                            y: dispCanvas.originY + pos.y * dispCanvas.fitScale
                            width: Math.max(24, lw * dispCanvas.fitScale)
                            height: Math.max(16, lh * dispCanvas.fitScale)
                            radius: 10
                            z: dragging ? 20 : (isSel ? 10 : 1)
                            color: dragging
                                ? Theme.primaryContainer
                                : (isSel ? Theme.alpha(Theme.primaryContainer, 0.78) : Theme.surfaceContainerHigh)
                            border.width: (dragging || isSel) ? 2 : 1.5
                            border.color: (dragging || isSel) ? Theme.primary : Theme.outlineVariant

                            Behavior on x { enabled: !monTile.dragging && !root.draggingMonitor; SpringAnimation { spring: 9.0; damping: 0.78; epsilon: 0.4 } }
                            Behavior on y { enabled: !monTile.dragging && !root.draggingMonitor; SpringAnimation { spring: 9.0; damping: 0.78; epsilon: 0.4 } }
                            Behavior on color { ColorAnimation { duration: Motion.fast } }

                        Column {
                            anchors.centerIn: parent
                            width: parent.width - 8
                            spacing: 1
                            Text {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                text: modelData.name
                                color: (monTile.dragging || monTile.isSel) ? Theme.fgPrimaryContainer : Theme.fgSurface
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                font.weight: Font.Bold
                            }
                            Text {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                                text: monTile.lw + "×" + monTile.lh
                                color: (monTile.dragging || monTile.isSel) ? Theme.alpha(Theme.fgPrimaryContainer, 0.85) : Theme.fgSurfaceVariant
                                font.family: Theme.fontMono
                                font.pixelSize: 9
                            }
                            Text {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                text: "(" + monTile.pos.x + ", " + monTile.pos.y + ")"
                                color: (monTile.dragging || monTile.isSel) ? Theme.alpha(Theme.fgPrimaryContainer, 0.75) : Theme.fgSurfaceVariant
                                font.family: Theme.fontMono
                                font.pixelSize: 8
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            preventStealing: true
                            cursorShape: monTile.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                            property real startMouseX: 0
                            property real startMouseY: 0
                            property real startLogX: 0
                            property real startLogY: 0
                            property bool moved: false

                            onPressed: mouse => {
                                arrangeCard.selectedOut = modelData.config_name;
                                const pt = mapToItem(dispStage, mouse.x, mouse.y);
                                startMouseX = pt.x;
                                startMouseY = pt.y;
                                startLogX = monTile.pos.x;
                                startLogY = monTile.pos.y;
                                moved = false;
                                monTile.dragging = true;
                                root.draggingMonitor = true;
                            }
                            onPositionChanged: mouse => {
                                if (!monTile.dragging) return;
                                const pt = mapToItem(dispStage, mouse.x, mouse.y);
                                const dx = (pt.x - startMouseX) / Math.max(0.01, dispCanvas.fitScale);
                                const dy = (pt.y - startMouseY) / Math.max(0.01, dispCanvas.fitScale);
                                if (!moved && Math.hypot(pt.x - startMouseX, pt.y - startMouseY) < 3) return;
                                moved = true;
                                const snapped = arrangeCard.snapPosition(
                                    modelData.config_name,
                                    startLogX + dx,
                                    startLogY + dy,
                                    monTile.lw,
                                    monTile.lh
                                );
                                const nextMap = Object.assign({}, arrangeCard.draftPositions);
                                nextMap[modelData.config_name] = snapped;
                                arrangeCard.draftPositions = nextMap;
                                arrangeCard.hasUnsaved = true;
                            }
                            onReleased: {
                                monTile.dragging = false;
                                root.draggingMonitor = false;
                                if (moved && (root.cfgData.outputs || []).length > 1) {
                                    arrangeCard.saveLayout();
                                } else if (moved) {
                                    arrangeCard.resetDraft();
                                }
                            }
                            onCanceled: {
                                monTile.dragging = false;
                                root.draggingMonitor = false;
                                arrangeCard.resetDraft();
                            }
                        }
                    }
                }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Text {
                    Layout.fillWidth: true
                    text: (root.cfgData.outputs || []).length > 1
                        ? "Drag displays to rearrange (edges snap flush)"
                        : "Connect another display to rearrange multi-monitor layout"
                    color: Theme.fgSurfaceVariant
                    font.family: Theme.fontSans
                    font.pixelSize: 10
                    elide: Text.ElideRight
                }

                Rectangle {
                    visible: (root.cfgData.outputs || []).length > 1
                    implicitWidth: alignTxt.implicitWidth + 18
                    height: 26
                    radius: 13
                    color: alignM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    Text {
                        id: alignTxt
                        anchors.centerIn: parent
                        text: "Align side-by-side"
                        color: Theme.fgSurface
                        font.family: Theme.fontSans
                        font.pixelSize: 10
                        font.weight: Font.Medium
                    }
                    MouseArea {
                        id: alignM
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            const outs = root.cfgData.outputs || [];
                            let curX = 0;
                            const nextMap = {};
                            for (let i = 0; i < outs.length; i++) {
                                nextMap[outs[i].config_name] = { x: curX, y: 0 };
                                curX += (outs[i].logical_w || 1920);
                            }
                            arrangeCard.draftPositions = nextMap;
                            arrangeCard.saveLayout();
                        }
                    }
                }
            }
        }

        Repeater {
            model: root.cfgData.outputs || []
            delegate: UmbrielCard {
                required property var modelData
                title: modelData.name + " · " + modelData.config_name

                StepperRow {
                    label: "Display scale"
                    value: modelData.scale
                    step: 0.25; minVal: 0.25; maxVal: 4.0; decimals: 2; suffix: "x"
                    onValueChangedRequest: v => root.sendPatch({
                        action: "set_output", config_name: modelData.config_name, scale: v
                    })
                }

                SegRow {
                    label: "Mode"
                    options: (modelData.modes || []).slice(0, 6)
                    currentValue: modelData.mode || ""
                    onSelected: v => root.sendPatch({
                        action: "set_output", config_name: modelData.config_name, mode: v
                    })
                }

                SegRow {
                    label: "Transform"
                    options: ["normal", "90", "180", "270", "flipped"]
                    currentValue: modelData.transform || "normal"
                    onSelected: v => root.sendPatch({
                        action: "set_output", config_name: modelData.config_name, transform: v
                    })
                }

                SegRow {
                    label: "Adaptive sync (VRR)"
                    options: ["disabled", "always", "fullscreen", "fullscreen_any"]
                    currentValue: modelData.vrr || "disabled"
                    onSelected: v => root.sendPatch({
                        action: "set_output", config_name: modelData.config_name, vrr: v
                    })
                }

                SegRow {
                    label: "HDR"
                    options: ["off", "on", "auto", "fullscreen"]
                    currentValue: modelData.hdr || "off"
                    onSelected: v => root.sendPatch({
                        action: "set_output", config_name: modelData.config_name, hdr: v
                    })
                }

                SegRow {
                    label: "Workspace axis"
                    options: ["vertical", "horizontal"]
                    currentValue: modelData.workspace_axis || "vertical"
                    onSelected: v => root.sendPatch({
                        action: "set_output", config_name: modelData.config_name, workspace_axis: v
                    })
                }

                ToggleRow {
                    label: "Allow tearing (fullscreen)"
                    checked: Boolean(modelData.tearing)
                    onToggled: v => root.sendPatch({
                        action: "set_output", config_name: modelData.config_name, tearing: v
                    })
                }

                ToggleRow {
                    label: "Direct scanout"
                    checked: modelData.direct_scanout !== undefined ? Boolean(modelData.direct_scanout) : true
                    onToggled: v => root.sendPatch({
                        action: "set_output", config_name: modelData.config_name, direct_scanout: v
                    })
                }

                ToggleRow {
                    label: "Cyclic workspaces"
                    checked: Boolean(modelData.cyclic_workspaces)
                    onToggled: v => root.sendPatch({
                        action: "set_output", config_name: modelData.config_name, cyclic_workspaces: v
                    })
                }

                ToggleRow {
                    label: "Focus at startup"
                    checked: Boolean(modelData.focus_at_startup)
                    onToggled: v => root.sendPatch({
                        action: "set_output", config_name: modelData.config_name, focus_at_startup: v
                    })
                }
            }
        }
    }

    // =========================================================================
    // 8. SYSTEM & AUTOSTART
    // =========================================================================
    ColumnLayout {
        id: tabSystem
        visible: root.searching ? (Boolean(root.tabMatches.system) || implicitHeight > 0.5) : (root.currentTab === "system")
        Layout.fillWidth: true
        spacing: 0

        UmbrielCard {
            title: "Compositor Behavior"

            SegRow {
                label: "Mod key"
                options: ["Super", "Alt", "Ctrl", "Shift"]
                currentValue: root.val("general", "mod_key", "Super")
                onSelected: v => root.setKey("general", "mod_key", v)
            }
            ToggleRow {
                label: "Enable XWayland"
                checked: root.val("general", "xwayland", true)
                onToggled: v => root.setKey("general", "xwayland", v)
            }
            ToggleRow {
                label: "XWayland native resolution"
                subtitle: "Sharp X11 apps & games on scaled displays (restart)"
                checked: root.val("general", "xwayland_native_resolution", false)
                onToggled: v => root.setKey("general", "xwayland_native_resolution", v)
            }
            ToggleRow {
                label: "XWayland XSETTINGS"
                subtitle: "Announce scale & cursor theme to X11 apps"
                checked: root.val("general", "xwayland_xsettings", true)
                onToggled: v => root.setKey("general", "xwayland_xsettings", v)
            }
            ToggleRow {
                label: "Attach modal dialogs"
                checked: root.val("general", "attach_modal_dialogs", true)
                onToggled: v => root.setKey("general", "attach_modal_dialogs", v)
            }
            ToggleRow {
                label: "Focus on activate"
                checked: root.val("general", "focus_on_activate", false)
                onToggled: v => root.setKey("general", "focus_on_activate", v)
            }
            ToggleRow {
                label: "Honor restored maximize"
                checked: root.val("general", "honor_restored_maximize", false)
                onToggled: v => root.setKey("general", "honor_restored_maximize", v)
            }
            ToggleRow {
                label: "NVIDIA sync workaround"
                checked: root.val("general", "nvidia_sync_workaround", true)
                onToggled: v => root.setKey("general", "nvidia_sync_workaround", v)
            }
            ToggleRow {
                label: "Show startup cheatsheet"
                checked: root.val("general", "show_cheatsheet", false)
                onToggled: v => root.setKey("general", "show_cheatsheet", v)
            }
            ToggleRow {
                label: "Skip screencast switch confirmation"
                checked: root.val("general", "disable_dynamic_confirmation", false)
                onToggled: v => root.setKey("screencast", "disable_dynamic_confirmation", v)
            }
        }

        UmbrielCard {
            id: autoCard
            title: "Autostart Commands"

            function addAutostartCmd() {
                const cmd = autoInput.text.trim();
                if (!cmd) return;
                const cur = root.val("general", "autostart", []).slice();
                cur.push(cmd);
                autoInput.text = "";
                root.newAutostartCmd = "";
                root.editingAutostartIdx = -1;
                root.setKey("general", "autostart", cur);
            }

            Repeater {
                model: root.val("general", "autostart", [])
                delegate: Rectangle {
                    id: autoRow
                    required property string modelData
                    required property int index
                    readonly property bool isEditing: root.editingAutostartIdx === index

                    function startEdit() {
                        root.editingAutostartIdx = index;
                        editAutoInput.text = modelData;
                        editAutoInput.forceActiveFocus();
                        editAutoInput.cursorPosition = editAutoInput.text.length;
                    }

                    function commitEdit() {
                        const cmd = editAutoInput.text.trim();
                        root.editingAutostartIdx = -1;
                        if (!cmd || cmd === modelData) return;
                        const cur = root.val("general", "autostart", []).slice();
                        if (index >= 0 && index < cur.length) {
                            cur[index] = cmd;
                            root.setKey("general", "autostart", cur);
                        }
                    }

                    Layout.fillWidth: true
                    height: 34
                    radius: 10
                    color: Theme.surfaceContainerHigh
                    border.width: isEditing ? 1.5 : 0
                    border.color: Theme.primary

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 6
                        spacing: 6

                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: !autoRow.isEditing

                            Text {
                                anchors.fill: parent
                                verticalAlignment: Text.AlignVCenter
                                elide: Text.ElideRight
                                text: modelData
                                color: Theme.fgSurface
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: autoRow.startEdit()
                            }
                        }

                        TextInput {
                            id: editAutoInput
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: autoRow.isEditing
                            verticalAlignment: TextInput.AlignVCenter
                            color: Theme.fgSurface
                            font.family: Theme.fontMono
                            font.pixelSize: 11
                            selectByMouse: true
                            clip: true
                            onAccepted: autoRow.commitEdit()
                            Keys.onEscapePressed: event => {
                                root.editingAutostartIdx = -1;
                                event.accepted = true;
                            }
                        }

                        Rectangle {
                            visible: autoRow.isEditing
                            width: 24; height: 24; radius: 12
                            color: saveAutoM.containsMouse ? Theme.primary : Theme.primaryContainer
                            Text {
                                anchors.centerIn: parent
                                text: "󰄬"
                                color: saveAutoM.containsMouse ? Theme.fgPrimary : Theme.fgPrimaryContainer
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                            }
                            MouseArea {
                                id: saveAutoM
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: autoRow.commitEdit()
                            }
                        }

                        Rectangle {
                            visible: autoRow.isEditing
                            width: 24; height: 24; radius: 12
                            color: cancelAutoM.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: "󰅖"
                                color: Theme.fgSurfaceVariant
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                            }
                            MouseArea {
                                id: cancelAutoM
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.editingAutostartIdx = -1
                            }
                        }

                        Rectangle {
                            visible: !autoRow.isEditing
                            width: 24; height: 24; radius: 12
                            color: editAutoM.containsMouse ? Theme.primaryContainer : "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: "󰏫"
                                color: editAutoM.containsMouse ? Theme.fgPrimaryContainer : Theme.fgSurfaceVariant
                                font.family: Theme.fontMono
                                font.pixelSize: 11
                            }
                            MouseArea {
                                id: editAutoM
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: autoRow.startEdit()
                            }
                        }

                        Rectangle {
                            visible: !autoRow.isEditing
                            width: 24; height: 24; radius: 12
                            color: delAutoM.containsMouse ? Theme.error : "transparent"
                            Text { anchors.centerIn: parent; text: "󰅖"; color: delAutoM.containsMouse ? Theme.fgError : Theme.fgSurfaceVariant; font.family: Theme.fontMono; font.pixelSize: 11 }
                            MouseArea {
                                id: delAutoM
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.editingAutostartIdx = -1;
                                    const cur = root.val("general", "autostart", []).slice();
                                    cur.splice(index, 1);
                                    root.setKey("general", "autostart", cur);
                                }
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                Rectangle {
                    Layout.fillWidth: true
                    height: 34
                    radius: 10
                    color: Theme.surfaceContainerHigh
                    border.width: autoInput.activeFocus ? 1.5 : 0
                    border.color: Theme.primary
                    TextInput {
                        id: autoInput
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        verticalAlignment: TextInput.AlignVCenter
                        color: Theme.fgSurface
                        font.family: Theme.fontMono
                        font.pixelSize: 11
                        selectByMouse: true
                        clip: true
                        onTextChanged: root.newAutostartCmd = text
                        onAccepted: autoCard.addAutostartCmd()
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: autoInput.text.length === 0
                            text: "Add autostart command..."
                            color: Theme.fgSurfaceVariant
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                        }
                    }
                }
                Rectangle {
                    implicitWidth: 58; height: 34; radius: 10
                    color: Theme.primaryContainer
                    Text { anchors.centerIn: parent; text: "Add"; color: Theme.fgPrimaryContainer; font.pixelSize: 11; font.weight: Font.DemiBold }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: autoCard.addAutostartCmd()
                    }
                }
            }
        }
    }

    // Empty search state
    Rectangle {
        id: emptySearchCard
        readonly property bool shown: root.searching && !root.hasSearchResults
        visible: opacity > 0.01
        opacity: shown ? 1.0 : 0.0
        scale: shown ? 1.0 : 0.95
        transform: Translate {
            y: emptySearchCard.shown ? 0 : 8
            Behavior on y { SpringAnimation { spring: 9.0; damping: 0.72; epsilon: 0.2 } }
        }
        Behavior on opacity { NumberAnimation { duration: 170; easing.type: Easing.OutCubic } }
        Behavior on scale { SpringAnimation { spring: 9.0; damping: 0.72; epsilon: 0.002 } }
        Layout.fillWidth: true
        Layout.preferredHeight: shown ? 120 : 0
        radius: Theme.radiusMedium
        color: Theme.alpha(Theme.surfaceContainerLow, 0.72)
        border.width: 1
        border.color: Theme.glassBorder

        Column {
            anchors.centerIn: parent
            spacing: 6
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "󰍉"
                color: Theme.fgSurfaceVariant
                font.family: Theme.fontMono
                font.pixelSize: 22
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "No settings matching \"" + root.searchQuery.trim() + "\""
                color: Theme.fgSurfaceVariant
                font.family: Theme.fontSans
                font.pixelSize: 12
            }
        }
    }
}
