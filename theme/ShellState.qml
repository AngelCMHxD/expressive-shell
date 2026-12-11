pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string homeDir: Quickshell.env("HOME") || "/home/angel"
    readonly property string configDir: homeDir + "/.config/expressive-shell"
    readonly property string statePath: configDir + "/settings.json"
    readonly property string runtimeStatePath: configDir + "/state.json"

    // Persisted shell settings
    property bool darkMode: true
    property bool use24HourClock: false
    property bool batteryAlertsEnabled: true
    property int batteryWarnThreshold: 20
    property int batteryCriticalThreshold: 10
    property string dockMode: "always"            // "always" | "popup" | "off"
    property bool dockWindowPreviews: true
    property bool dockWindowTooltips: false
    property bool dockAppTooltips: false
    property bool nightLightEnabled: false
    property var nightLightSchedule: [
        { time: "00:00", intensity: 100 },
        { time: "12:00", intensity: 0 }
    ]
    property real nightLightCurrentIntensity: 0
    property int nightLightCurrentKelvin: 6500
    property int nightLightDirection: 0           // 1 = warming up, -1 = cooling down, 0 = steady
    property int _activeNightLightKelvin: 6500
    property int _pendingNightLightKelvin: 6500
    property bool _nightLightNeedsRestart: false
    property bool _externalNightLightRunning: false
    property int _nightLightRetryCount: 0
    property string nightLightBackend: ""         // "wl-gammarelay-rs" | "hyprsunset" | "gammastep" | "wlsunset" | ""
    property bool desktopWidgetsVisible: true
    property bool desktopIconsVisible: true
    property bool desktopIconsSnapGrid: true
    property bool desktopIconsAvoidWidgets: true
    property real desktopIconScale: 1.0
    property bool polkitEnabled: true
    property bool autoApplyUpdates: false
    property bool hidePausedLockMedia: false
    property bool instantScreenshot: false
    property string instantScreenshotAction: "copy" // "copy" | "save" | "both"
    property bool isolateLaunchedApps: true
    property bool launcherSortByUsage: true
    property bool mediaVisualizer: true
    property bool idleEnabled: true
    property int idleLockSec: 300
    property int idleSleepSec: 900
    property bool hasSwayidle: false
    property bool hasGoaCalendar: false
    property bool hasGrim: false
    property bool hasAwww: false
    property bool dnd: false
    property bool useAwww: false
    property bool autoRotate: false
    property int rotateIntervalSec: 300
    property string rotateOrder: "random"         // "random" | "alphabetical"
    property string matugenScheme: "scheme-tonal-spot"
    property string currentWallpaper: ""

    // User-configurable paths (supports leading `~`)
    property string screenshotsDir: "~/Pictures/Screenshots"
    property bool screenshotCtrlSquare: false
    property bool screenshotShiftMove: true
    property bool screenshotWindowSnap: true
    property real screenshotDelay: 0
    property string wallpapersDir: "~/Pictures/Wallpapers"
    property string userAvatarPath: "~/.face"

    readonly property string resolvedScreenshotsDir: expandPath(screenshotsDir || "~/Pictures/Screenshots")
    readonly property string resolvedWallpapersDir: expandPath(wallpapersDir || "~/Pictures/Wallpapers")
    readonly property string resolvedUserAvatarPath: expandPath(userAvatarPath || "~/.face")

    // Pinned app IDs for the Expressive-style bottom taskbar
    property var recentEmojis: []
    property var pinnedApps: [
        "helium",
        "com.mitchellh.ghostty",
        "dev.zed.Zed",
        "md.obsidian.Obsidian",
        "spotify",
        "com.discord.libdiscord"
    ]

    // Enabled Noctalia-compatible app template names (opt-in, all disabled by default)
    property var enabledTemplates: []
    property var availableTemplates: []
    property bool syncingTemplates: false
    property bool _autoSyncedTemplates: false

    // Hidden system tray app IDs (persisted in settings.json)
    property var hiddenTrayIds: []
    property bool showHideFromBarOption: true

    // App launch frequency counts for Launcher sorting (persisted in settings.json)
    property var appLaunchCounts: ({})

    // Custom positions for desktop icons (persisted in settings.json): { filename: { x, y } }
    property var desktopIconPositions: ({})

    function setDesktopIconPos(name, nx, ny) {
        if (!name) return;
        const next = Object.assign({}, desktopIconPositions || {});
        next[name] = { x: Math.round(nx), y: Math.round(ny) };
        desktopIconPositions = next;
    }

    function setDesktopIconPositions(updates) {
        if (!updates) return;
        const next = Object.assign({}, desktopIconPositions || {});
        for (const k in updates) {
            if (Object.prototype.hasOwnProperty.call(updates, k)) {
                next[k] = { x: Math.round(updates[k].x), y: Math.round(updates[k].y) };
            }
        }
        desktopIconPositions = next;
    }

    function removeDesktopIconPos(name) {
        if (!name || !desktopIconPositions || !desktopIconPositions[name]) return;
        const next = Object.assign({}, desktopIconPositions);
        delete next[name];
        desktopIconPositions = next;
    }

    // Desktop widgets (persisted in settings.json): [{ uid, type, x, y }]
    readonly property var allDesktopWidgetTypes: [
        { type: "clock",         label: "Clock & Actions", icon: "󰥔" },
        { type: "clock_digital", label: "Digital Clock",   icon: "󰔛" },
        { type: "clock_analog",  label: "Analog Clock",    icon: "󱑍" },
        { type: "sysmon",        label: "System Monitor",  icon: "󰘚" },
        { type: "media",         label: "Now Playing",     icon: "󰎆" },
        { type: "mediacard",     label: "Media Card",      icon: "󰲸" },
        { type: "agenda",        label: "Agenda",          icon: "󰃭" },
        { type: "calendar",      label: "Calendar",        icon: "󰃮" },
        { type: "notifications", label: "Notifications",   icon: "󰂚" },
        { type: "battery",       label: "Battery & Power", icon: "󰁹" },
        { type: "quicktoggles",  label: "Quick Toggles",   icon: "󰕮" },
        { type: "storage",       label: "Storage & RAM",   icon: "󰋊" },
        { type: "audio",         label: "Audio",           icon: "󰕾" }
    ]
    property var desktopWidgets: [
        { uid: "w_clock_1", type: "clock", x: 24, y: 52 }
    ]

    function addDesktopWidget(widgetType) {
        const idx = desktopWidgets.length;
        const uid = "w_" + widgetType + "_" + Date.now() + "_" + idx;
        const x = 24 + (idx % 4) * 36;
        const y = 52 + (idx % 4) * 36;
        desktopWidgets = [...desktopWidgets, { uid: uid, type: widgetType, x: x, y: y }];
    }

    function removeDesktopWidget(uid) {
        desktopWidgets = desktopWidgets.filter(w => w.uid !== uid);
    }

    function moveDesktopWidget(uid, nx, ny) {
        desktopWidgets = desktopWidgets.map(w => w.uid === uid ? { uid: w.uid, type: w.type, x: Math.round(nx), y: Math.round(ny) } : w);
    }

    function reorderDesktopWidget(fromIdx, toIdx) {
        if (fromIdx < 0 || toIdx < 0 || fromIdx >= desktopWidgets.length || toIdx >= desktopWidgets.length || fromIdx === toIdx) return;
        const copy = desktopWidgets.slice();
        const item = copy.splice(fromIdx, 1)[0];
        copy.splice(toIdx, 0, item);
        desktopWidgets = copy;
    }

    function appLaunchCount(appId) {
        if (!appId || !appLaunchCounts) return 0;
        return Number(appLaunchCounts[appId] || 0);
    }

    function recordAppLaunch(appId) {
        if (!appId) return;
        const next = Object.assign({}, appLaunchCounts || {});
        next[appId] = Number(next[appId] || 0) + 1;
        appLaunchCounts = next;
    }

    // Configurable Control Center tiles & TopBar right-side icon bar (persisted)
    readonly property var allQsTileIds: ["wifi", "bluetooth", "mic", "theme", "dnd", "ppd", "screenshot", "nightlight", "caffeine", "widgets", "dock"]
    property var qsTiles: ["wifi", "bluetooth", "mic", "dnd", "ppd", "screenshot", "nightlight"]

    readonly property var allTopBarItemIds: ["media", "tray", "keyboard", "notifications", "status"]
    property var topBarItems: ["media", "tray", "keyboard", "notifications", "status"]
    property var topBarOrder: ["media", "tray", "keyboard", "notifications", "status"]

    // Transient runtime state (not persisted)
    property bool locked: false
    property bool editingDesktopWidgets: false
    property string activeOverlay: ""
    property string activeOverlayOutput: ""
    property bool screenshotOpen: false
    property string previousOverlay: ""
    property real currentCardW: 0
    property real currentCardH: 0
    property real currentCardRight: 12
    property real morphFromW: 0
    property real morphFromH: 0
    property real morphFromRight: 12
    property string qsInitialPage: ""
    property string colorPickerFormat: "hex" // "hex" | "rgb" | "hsl"
    property var recentPickedColors: []

    function addPickedColor(hex) {
        const clean = String(hex || "").toUpperCase();
        if (!/^#[0-9A-F]{6}$/.test(clean)) return;
        const filtered = (recentPickedColors || []).filter(c => c !== clean);
        recentPickedColors = [clean, ...filtered].slice(0, 8);
    }

    // Launch a command array in its own systemd user scope when isolateLaunchedApps is enabled
    // so an OOM kill on a heavy app does not take down the entire Quickshell cgroup.
    function execApp(cmdArray) {
        if (!cmdArray || cmdArray.length === 0) return;
        if (isolateLaunchedApps) {
            Quickshell.execDetached(["systemd-run", "--user", "--scope", "--", ...cmdArray]);
        } else {
            Quickshell.execDetached(cmdArray);
        }
    }

    function launchDesktopEntry(entry) {
        if (!entry) return;
        if (isolateLaunchedApps) {
            if (entry.id) {
                const fallbackCmd = entry.command || [];
                Quickshell.execDetached([
                    "systemd-run", "--user", "--scope", "--",
                    "sh", "-c", "gtk-launch \"$1\" >/dev/null 2>&1 || { [ \"$#\" -gt 1 ] && shift && exec \"$@\"; }",
                    "_", entry.id, ...fallbackCmd
                ]);
                return;
            }
            if (entry.command && entry.command.length > 0) {
                Quickshell.execDetached(["systemd-run", "--user", "--scope", "--", ...entry.command]);
                return;
            }
        }
        entry.execute();
    }

    function reportOverlayGeometry(name, w, h, rightMargin) {
        if (activeOverlay === name && w > 40 && h > 40) {
            currentCardW = w;
            currentCardH = h;
            currentCardRight = rightMargin;
        }
    }

    function overlaysShareRegion(a, b) {
        if (!a || !b || a === b) return false;
        const topRight = ["quicksettings", "notifications", "media", "keyboard"];
        const bottomCenter = ["launcher", "wallpapers", "session"];
        return (topRight.indexOf(a) !== -1 && topRight.indexOf(b) !== -1)
            || (bottomCenter.indexOf(a) !== -1 && bottomCenter.indexOf(b) !== -1);
    }

    function overlaySlideDir(fromName, toName) {
        const groups = [
            ["media", "keyboard", "notifications", "quicksettings"],
            ["launcher", "wallpapers", "session"]
        ];
        for (let i = 0; i < groups.length; i++) {
            const a = groups[i].indexOf(fromName);
            const b = groups[i].indexOf(toName);
            if (a !== -1 && b !== -1 && a !== b) return b > a ? 1 : -1;
        }
        return 1;
    }

    // Shared M3E right-click System Tray context menu
    property bool trayMenuOpen: false
    property var trayMenuItem: null
    property string trayMenuId: ""
    property real trayMenuX: 0

    function openTrayMenu(item, itemId, x) {
        trayMenuItem = item;
        trayMenuId = String(itemId || "");
        trayMenuX = x;
        trayMenuOpen = Boolean(item);
    }

    function closeTrayMenu() {
        trayMenuOpen = false;
    }

    function isQsTileEnabled(tileId) {
        return qsTiles.indexOf(tileId) !== -1;
    }

    function toggleQsTile(tileId) {
        if (isQsTileEnabled(tileId)) {
            qsTiles = qsTiles.filter(id => id !== tileId);
        } else {
            qsTiles = [...qsTiles, tileId];
        }
    }

    function moveQsTile(tileId, dir) {
        const idx = qsTiles.indexOf(tileId);
        if (idx === -1) return;
        const target = idx + dir;
        if (target < 0 || target >= qsTiles.length) return;
        const copy = qsTiles.slice();
        const tmp = copy[idx];
        copy[idx] = copy[target];
        copy[target] = tmp;
        qsTiles = copy;
    }

    function isTopBarItemEnabled(itemId) {
        return topBarItems.indexOf(itemId) !== -1;
    }

    function toggleTopBarItem(itemId) {
        if (isTopBarItemEnabled(itemId)) {
            topBarItems = topBarItems.filter(id => id !== itemId);
        } else {
            const nextSet = new Set([...topBarItems, itemId]);
            topBarItems = topBarOrder.filter(id => nextSet.has(id));
        }
    }

    function moveTopBarItemTo(itemId, targetIdx) {
        const curIdx = topBarOrder.indexOf(itemId);
        if (curIdx === -1 || targetIdx < 0 || targetIdx >= topBarOrder.length || curIdx === targetIdx) return;
        const copy = topBarOrder.slice();
        copy.splice(curIdx, 1);
        copy.splice(targetIdx, 0, itemId);
        topBarOrder = copy;
        const enabledSet = new Set(topBarItems);
        topBarItems = copy.filter(id => enabledSet.has(id));
    }

    function moveTopBarItem(itemId, dir) {
        const idx = topBarItems.indexOf(itemId);
        if (idx === -1) return;
        const target = idx + dir;
        if (target < 0 || target >= topBarItems.length) return;
        const copy = topBarItems.slice();
        const tmp = copy[idx];
        copy[idx] = copy[target];
        copy[target] = tmp;
        topBarItems = copy;
    }

    // Shared right-click app context menu (used by BottomDock & LauncherPopup)
    property bool appMenuOpen: false
    property string appMenuId: ""
    property string appMenuName: ""
    property real appMenuX: 0
    property real appMenuY: 0
    property bool appMenuFromBottom: false

    function openAppMenu(appId, appName, x, y, fromBottom) {
        appMenuId = String(appId || "");
        appMenuName = String(appName || appId || "App");
        appMenuX = x;
        appMenuY = y;
        appMenuFromBottom = Boolean(fromBottom);
        appMenuOpen = appMenuId.length > 0;
    }

    function closeAppMenu() {
        appMenuOpen = false;
    }

    function isAppPinned(appId) {
        const key = String(appId || "").toLowerCase();
        if (!key) return false;
        return pinnedApps.some(p => String(p).toLowerCase() === key);
    }

    function togglePinApp(appId) {
        const raw = String(appId || "").trim();
        if (!raw) return;
        const key = raw.toLowerCase();
        if (isAppPinned(raw)) {
            pinnedApps = pinnedApps.filter(p => String(p).toLowerCase() !== key);
        } else {
            pinnedApps = [...pinnedApps, raw];
        }
    }

    function isTemplateEnabled(name) {
        return enabledTemplates.some(t => String(t) === String(name));
    }

    function isTrayHidden(trayId) {
        const key = String(trayId || "").toLowerCase();
        if (!key) return false;
        return hiddenTrayIds.some(t => String(t).toLowerCase() === key);
    }

    function toggleHideTray(trayId) {
        const raw = String(trayId || "").trim();
        if (!raw) return;
        const key = raw.toLowerCase();
        if (isTrayHidden(raw)) {
            hiddenTrayIds = hiddenTrayIds.filter(t => String(t).toLowerCase() !== key);
        } else {
            hiddenTrayIds = [...hiddenTrayIds, raw];
        }
    }

    Timer {
        id: applyTplTimer
        interval: 180
        onTriggered: root.applyTemplatesNow()
    }

    function toggleTemplate(name) {
        const s = String(name || "").trim();
        if (!s) return;
        if (isTemplateEnabled(s)) {
            enabledTemplates = enabledTemplates.filter(t => String(t) !== s);
            Quickshell.execDetached(["python3", Quickshell.shellPath("scripts/apply-theme.py"), "--undo", s]);
        } else {
            enabledTemplates = [...enabledTemplates, s];
            writeStateNow();
            applyTplTimer.restart();
        }
    }

    Process {
        id: listTemplatesProc
        command: [
            "python3", "-c",
            "import json, tomllib\n" +
            "from pathlib import Path\n" +
            "roots = [\n" +
            "    ('state', Path.home() / '.local' / 'state' / 'expressive-shell' / 'templates'),\n" +
            "    ('user', Path.home() / '.config' / 'expressive-shell' / 'templates'),\n" +
            "]\n" +
            "valid = {'builtin.toml', 'templates.toml', 'template.toml'}\n" +
            "out = []\n" +
            "seen = set()\n" +
            "for tag, d in roots:\n" +
            "    if not d.is_dir(): continue\n" +
            "    for m in sorted(d.rglob('*.toml')):\n" +
            "        if m.name not in valid: continue\n" +
            "        try:\n" +
            "            rel = m.relative_to(d)\n" +
            "            if len(rel.parts) > 3: continue\n" +
            "            doc = tomllib.loads(m.read_text(encoding='utf-8'))\n" +
            "        except Exception: continue\n" +
            "        src = rel.parts[0] if len(rel.parts) > 1 else tag\n" +
            "        cat = doc.get('catalog') if isinstance(doc.get('catalog'), dict) else {}\n" +
            "        if cat:\n" +
            "            for cid, meta in cat.items():\n" +
            "                if not isinstance(meta, dict) or cid in seen: continue\n" +
            "                seen.add(cid)\n" +
            "                doc_url = str(meta.get('documentation_url') or '')\n" +
            "                if not doc_url and src == 'community-templates' and len(rel.parts) >= 2:\n" +
            "                    doc_url = 'https://github.com/noctalia-dev/community-templates/tree/main/' + rel.parts[1]\n" +
            "                out.append({\n" +
            "                    'id': cid,\n" +
            "                    'name': str(meta.get('name') or cid),\n" +
            "                    'category': str(meta.get('category') or src),\n" +
            "                    'docUrl': doc_url\n" +
            "                })\n" +
            "        else:\n" +
            "            for k, v in (doc.get('templates') or {}).items():\n" +
            "                if isinstance(v, dict) and k not in seen:\n" +
            "                    seen.add(k)\n" +
            "                    out.append({'id': k, 'name': k, 'category': src, 'docUrl': ''})\n" +
            "out.sort(key=lambda x: x['name'].lower())\n" +
            "print(json.dumps(out))"
        ]
        stdout: SplitParser {
            onRead: line => {
                if (!line || !line.trim()) return;
                try {
                    const arr = JSON.parse(line);
                    if (Array.isArray(arr)) {
                        root.availableTemplates = arr;
                        if (arr.length === 0 && !root._autoSyncedTemplates) {
                            root._autoSyncedTemplates = true;
                            root.syncTemplates();
                        }
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: syncTemplatesProc
        command: ["python3", Quickshell.shellPath("scripts/sync-templates.py")]
        onExited: {
            root.syncingTemplates = false;
            root.refreshTemplates();
        }
    }

    function syncTemplates() {
        if (syncTemplatesProc.running) return;
        syncingTemplates = true;
        syncTemplatesProc.running = true;
    }

    function refreshTemplates() {
        if (!listTemplatesProc.running) listTemplatesProc.running = true;
    }

    function applyTemplatesNow() {
        writeStateNow();
        if (!currentWallpaper) return;
        const script = Quickshell.shellPath("scripts/apply-theme.py");
        Quickshell.execDetached(["python3", script, currentWallpaper, darkMode ? "dark" : "light"]);
    }

    property bool _loaded: false
    property bool _applyingFile: false
    readonly property bool ready: _loaded

    function expandPath(p) {
        const s = String(p || "").trim();
        if (s === "~") return homeDir;
        if (s.startsWith("~/")) return homeDir + s.slice(1);
        return s;
    }

    function compactPath(p) {
        const s = String(p || "").trim();
        if (s === homeDir) return "~";
        if (s.startsWith(homeDir + "/")) return "~" + s.slice(homeDir.length);
        return s;
    }

    // Native file/folder picker via zenity (lives on ShellState so closing the shade never cancels it)
    property string _pickerTarget: ""
    Process {
        id: pathPickerProc
        stdout: SplitParser {
            onRead: line => {
                const chosen = root.compactPath(line.trim());
                if (!chosen) return;
                if (root._pickerTarget === "avatar") root.userAvatarPath = chosen;
                else if (root._pickerTarget === "screenshots") root.screenshotsDir = chosen;
                else if (root._pickerTarget === "wallpapers") root.wallpapersDir = chosen;
            }
        }
        onExited: root._pickerTarget = ""
    }

    function pickAvatarFile() {
        if (pathPickerProc.running) return;
        _pickerTarget = "avatar";
        pathPickerProc.command = [
            "zenity", "--file-selection",
            "--title=Select profile picture",
            "--filename=" + resolvedUserAvatarPath,
            "--file-filter=Images | *.png *.jpg *.jpeg *.webp *.gif *.bmp"
        ];
        pathPickerProc.running = true;
    }

    function pickScreenshotsFolder() {
        if (pathPickerProc.running) return;
        _pickerTarget = "screenshots";
        pathPickerProc.command = [
            "zenity", "--file-selection", "--directory",
            "--title=Select screenshots folder",
            "--filename=" + resolvedScreenshotsDir + "/"
        ];
        pathPickerProc.running = true;
    }

    function pickWallpapersFolder() {
        if (pathPickerProc.running) return;
        _pickerTarget = "wallpapers";
        pathPickerProc.command = [
            "zenity", "--file-selection", "--directory",
            "--title=Select wallpapers folder",
            "--filename=" + resolvedWallpapersDir + "/"
        ];
        pathPickerProc.running = true;
    }

    // Load & hot-reload state.json
    FileView {
        id: stateFile
        path: root.statePath
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const wasLoaded = root._loaded;
            const prevDarkMode = root.darkMode;
            const raw = text();
            if (raw && raw.trim().length > 0) {
                try {
                    const data = JSON.parse(raw);
                    root._applyingFile = true;
                    if (typeof data.darkMode === "boolean") root.darkMode = data.darkMode;
                    if (typeof data.use24HourClock === "boolean") root.use24HourClock = data.use24HourClock;
                    if (typeof data.batteryAlertsEnabled === "boolean") root.batteryAlertsEnabled = data.batteryAlertsEnabled;
                    if (typeof data.batteryWarnThreshold === "number" && data.batteryWarnThreshold >= 5 && data.batteryWarnThreshold <= 50) {
                        root.batteryWarnThreshold = Math.round(data.batteryWarnThreshold);
                    }
                    if (typeof data.batteryCriticalThreshold === "number" && data.batteryCriticalThreshold >= 1 && data.batteryCriticalThreshold <= 30) {
                        root.batteryCriticalThreshold = Math.round(data.batteryCriticalThreshold);
                    }
                    if (data.dockMode === "always" || data.dockMode === "popup" || data.dockMode === "off") {
                        root.dockMode = data.dockMode;
                    }
                    if (typeof data.dockWindowPreviews === "boolean") root.dockWindowPreviews = data.dockWindowPreviews;
                    if (typeof data.dockWindowTooltips === "boolean") root.dockWindowTooltips = data.dockWindowTooltips;
                    if (typeof data.dockAppTooltips === "boolean") root.dockAppTooltips = data.dockAppTooltips;
                    let nlChanged = false;
                    if (typeof data.nightLightEnabled === "boolean" && data.nightLightEnabled !== root.nightLightEnabled) {
                        root.nightLightEnabled = data.nightLightEnabled;
                        nlChanged = true;
                    }
                    if (Array.isArray(data.nightLightSchedule) && data.nightLightSchedule.length > 0) {
                        const valid = data.nightLightSchedule
                            .filter(s => s && typeof s.time === "string" && /^\d{1,2}:\d{2}$/.test(s.time) && typeof s.intensity === "number")
                            .map(s => ({ time: s.time, intensity: Math.max(0, Math.min(100, Math.round(s.intensity))) }));
                        if (valid.length > 0 && JSON.stringify(valid) !== JSON.stringify(root.nightLightSchedule)) {
                            root.nightLightSchedule = valid;
                            nlChanged = true;
                        }
                    }
                    if (!wasLoaded || nlChanged) {
                        root.updateNightLight();
                    }
                    if (typeof data.desktopWidgetsVisible === "boolean") root.desktopWidgetsVisible = data.desktopWidgetsVisible;
                    if (typeof data.desktopIconsVisible === "boolean") root.desktopIconsVisible = data.desktopIconsVisible;
                    if (typeof data.desktopIconsSnapGrid === "boolean") root.desktopIconsSnapGrid = data.desktopIconsSnapGrid;
                    if (typeof data.desktopIconsAvoidWidgets === "boolean") root.desktopIconsAvoidWidgets = data.desktopIconsAvoidWidgets;
                    if (typeof data.desktopIconScale === "number" && data.desktopIconScale >= 0.7 && data.desktopIconScale <= 1.8) {
                        root.desktopIconScale = data.desktopIconScale;
                    }
                    if (typeof data.polkitEnabled === "boolean") root.polkitEnabled = data.polkitEnabled;
                    if (typeof data.autoApplyUpdates === "boolean") root.autoApplyUpdates = data.autoApplyUpdates;
                    if (typeof data.hidePausedLockMedia === "boolean") root.hidePausedLockMedia = data.hidePausedLockMedia;
                    if (typeof data.instantScreenshot === "boolean") root.instantScreenshot = data.instantScreenshot;
                    if (data.instantScreenshotAction === "copy" || data.instantScreenshotAction === "save" || data.instantScreenshotAction === "both") {
                        root.instantScreenshotAction = data.instantScreenshotAction;
                    }
                    if (typeof data.isolateLaunchedApps === "boolean") root.isolateLaunchedApps = data.isolateLaunchedApps;
                    if (typeof data.launcherSortByUsage === "boolean") root.launcherSortByUsage = data.launcherSortByUsage;
                    if (typeof data.mediaVisualizer === "boolean") root.mediaVisualizer = data.mediaVisualizer;
                    if (typeof data.idleEnabled === "boolean") root.idleEnabled = data.idleEnabled;
                    if (typeof data.idleLockSec === "number" && data.idleLockSec >= 0) root.idleLockSec = Math.round(data.idleLockSec);
                    if (typeof data.idleSleepSec === "number" && data.idleSleepSec >= 0) root.idleSleepSec = Math.round(data.idleSleepSec);
                    if (typeof data.dnd === "boolean") root.dnd = data.dnd;
                    if (typeof data.useAwww === "boolean") root.useAwww = data.useAwww;
                    if (typeof data.autoRotate === "boolean") root.autoRotate = data.autoRotate;
                    if (typeof data.rotateIntervalSec === "number" && data.rotateIntervalSec >= 30) {
                        root.rotateIntervalSec = Math.round(data.rotateIntervalSec);
                    }
                    if (data.rotateOrder === "random" || data.rotateOrder === "alphabetical") {
                        root.rotateOrder = data.rotateOrder;
                    }
                    if (typeof data.matugenScheme === "string" && data.matugenScheme.startsWith("scheme-")) {
                        root.matugenScheme = data.matugenScheme;
                    }
                    if (typeof data.currentWallpaper === "string") root.currentWallpaper = data.currentWallpaper;
                    if (typeof data.screenshotsDir === "string" && data.screenshotsDir.trim().length > 0) {
                        root.screenshotsDir = data.screenshotsDir.trim();
                    }
                    if (typeof data.screenshotCtrlSquare === "boolean") root.screenshotCtrlSquare = data.screenshotCtrlSquare;
                    if (typeof data.screenshotShiftMove === "boolean") root.screenshotShiftMove = data.screenshotShiftMove;
                    if (typeof data.screenshotWindowSnap === "boolean") root.screenshotWindowSnap = data.screenshotWindowSnap;
                    if (typeof data.screenshotDelay === "number" && data.screenshotDelay >= 0) root.screenshotDelay = Math.round(data.screenshotDelay * 100) / 100;
                    if (typeof data.wallpapersDir === "string" && data.wallpapersDir.trim().length > 0) {
                        root.wallpapersDir = data.wallpapersDir.trim();
                    }
                    if (typeof data.userAvatarPath === "string" && data.userAvatarPath.trim().length > 0) {
                        root.userAvatarPath = data.userAvatarPath.trim();
                    }
                    if (Array.isArray(data.pinnedApps) && data.pinnedApps.length > 0) {
                        root.pinnedApps = data.pinnedApps;
                    }
                    if (Array.isArray(data.recentEmojis)) {
                        root.recentEmojis = data.recentEmojis.filter(e => typeof e === "string" && e.length > 0).slice(0, 16);
                    }
                    if (Array.isArray(data.enabledTemplates)) {
                        root.enabledTemplates = data.enabledTemplates;
                    }
                    if (Array.isArray(data.hiddenTrayIds)) {
                        root.hiddenTrayIds = data.hiddenTrayIds;
                    }
                    if (typeof data.showHideFromBarOption === "boolean") root.showHideFromBarOption = data.showHideFromBarOption;
                    if (data.appLaunchCounts && typeof data.appLaunchCounts === "object" && !Array.isArray(data.appLaunchCounts)) {
                        root.appLaunchCounts = data.appLaunchCounts;
                    }
                    if (data.desktopIconPositions && typeof data.desktopIconPositions === "object" && !Array.isArray(data.desktopIconPositions)) {
                        if (Object.keys(root.desktopIconPositions || {}).length === 0) {
                            root.desktopIconPositions = data.desktopIconPositions;
                            scheduleRuntimeSave();
                        }
                    }
                    if (Array.isArray(data.desktopWidgets)) {
                        const seen = new Set();
                        root.desktopWidgets = data.desktopWidgets
                            .filter(w => w && typeof w.type === "string")
                            .map((w, i) => {
                                let uid = w.uid ? String(w.uid) : ("w_" + w.type + "_" + i);
                                while (seen.has(uid)) uid = uid + "_" + i;
                                seen.add(uid);
                                return { uid: uid, type: w.type, x: Number(w.x || 24), y: Number(w.y || 52) };
                            });
                    }
                    if (Array.isArray(data.qsTiles)) {
                        root.qsTiles = data.qsTiles.filter(id => root.allQsTileIds.indexOf(id) !== -1);
                    }
                    if (Array.isArray(data.topBarItems)) {
                        root.topBarItems = data.topBarItems.filter(id => root.allTopBarItemIds.indexOf(id) !== -1);
                    }
                    if (Array.isArray(data.topBarOrder)) {
                        const filtered = data.topBarOrder.filter(id => root.allTopBarItemIds.indexOf(id) !== -1);
                        for (const id of root.allTopBarItemIds) {
                            if (filtered.indexOf(id) === -1) filtered.push(id);
                        }
                        root.topBarOrder = filtered;
                    }
                    root._applyingFile = false;
                } catch (e) {
                    root._applyingFile = false;
                    console.warn("ShellState: failed to parse state.json:", e);
                }
            }
            root._loaded = true;
            if (!wasLoaded || prevDarkMode !== root.darkMode) {
                root.syncSystemTheme(!wasLoaded);
            }
        }
        onLoadFailed: {
            // First run: create state.json with defaults
            const wasLoaded = root._loaded;
            root._loaded = true;
            saveTimer.restart();
            if (!wasLoaded) root.syncSystemTheme(true);
        }
    }

    Timer {
        id: saveTimer
        interval: 220
        onTriggered: root.writeStateNow()
    }

    function scheduleSave() {
        if (!_loaded || _applyingFile) return;
        saveTimer.restart();
    }

    function writeStateNow() {
        const payload = JSON.stringify({
            darkMode: root.darkMode,
            use24HourClock: root.use24HourClock,
            batteryAlertsEnabled: root.batteryAlertsEnabled,
            batteryWarnThreshold: root.batteryWarnThreshold,
            batteryCriticalThreshold: root.batteryCriticalThreshold,
            dockMode: root.dockMode,
            dockWindowPreviews: root.dockWindowPreviews,
            dockWindowTooltips: root.dockWindowTooltips,
            dockAppTooltips: root.dockAppTooltips,
            nightLightEnabled: root.nightLightEnabled,
            nightLightSchedule: root.nightLightSchedule,
            desktopWidgetsVisible: root.desktopWidgetsVisible,
            desktopIconsVisible: root.desktopIconsVisible,
            desktopIconsSnapGrid: root.desktopIconsSnapGrid,
            desktopIconsAvoidWidgets: root.desktopIconsAvoidWidgets,
            desktopIconScale: root.desktopIconScale,
            polkitEnabled: root.polkitEnabled,
            autoApplyUpdates: root.autoApplyUpdates,
            hidePausedLockMedia: root.hidePausedLockMedia,
            instantScreenshot: root.instantScreenshot,
            instantScreenshotAction: root.instantScreenshotAction,
            isolateLaunchedApps: root.isolateLaunchedApps,
            launcherSortByUsage: root.launcherSortByUsage,
            mediaVisualizer: root.mediaVisualizer,
            idleEnabled: root.idleEnabled,
            idleLockSec: root.idleLockSec,
            idleSleepSec: root.idleSleepSec,
            dnd: root.dnd,
            useAwww: root.useAwww,
            autoRotate: root.autoRotate,
            rotateIntervalSec: root.rotateIntervalSec,
            rotateOrder: root.rotateOrder,
            matugenScheme: root.matugenScheme,
            currentWallpaper: root.currentWallpaper,
            screenshotsDir: root.screenshotsDir,
            screenshotCtrlSquare: root.screenshotCtrlSquare,
            screenshotShiftMove: root.screenshotShiftMove,
            screenshotWindowSnap: root.screenshotWindowSnap,
            screenshotDelay: root.screenshotDelay,
            wallpapersDir: root.wallpapersDir,
            userAvatarPath: root.userAvatarPath,
            pinnedApps: root.pinnedApps,
            recentEmojis: root.recentEmojis,
            enabledTemplates: root.enabledTemplates,
            hiddenTrayIds: root.hiddenTrayIds,
            showHideFromBarOption: root.showHideFromBarOption,
            appLaunchCounts: root.appLaunchCounts,
            desktopWidgets: root.desktopWidgets,
            qsTiles: root.qsTiles,
            topBarItems: root.topBarItems,
            topBarOrder: root.topBarOrder
        }, null, 2) + "\n";

        Quickshell.execDetached([
            "python3", "-c",
            "import os, sys; p = sys.argv[1]; os.makedirs(os.path.dirname(p), exist_ok=True); tmp = p + '.tmp'; open(tmp, 'w').write(sys.argv[2]); os.replace(tmp, p)",
            root.statePath,
            payload
        ]);
    }

    function syncSystemTheme(systemOnly) {
        const script = Quickshell.shellPath("scripts/apply-theme.py");
        const mode = root.darkMode ? "dark" : "light";
        if (systemOnly || !root.currentWallpaper) {
            Quickshell.execDetached(["python3", script, "--system-only", mode]);
        } else {
            Quickshell.execDetached(["python3", script, root.currentWallpaper, mode]);
        }
    }

    signal restartRequested()

    function requestRestart() {
        restartRequested();
    }

    onDarkModeChanged: {
        scheduleSave();
        if (_loaded && !_applyingFile) {
            syncSystemTheme(false);
        }
    }
    onAppLaunchCountsChanged: scheduleSave()
    onDesktopWidgetsChanged: scheduleSave()
    onLauncherSortByUsageChanged: scheduleSave()
    onMediaVisualizerChanged: scheduleSave()
    onUse24HourClockChanged: scheduleSave()
    onBatteryAlertsEnabledChanged: scheduleSave()
    onBatteryWarnThresholdChanged: scheduleSave()
    onBatteryCriticalThresholdChanged: scheduleSave()
    onDockModeChanged: scheduleSave()
    onDockWindowPreviewsChanged: scheduleSave()
    onDockWindowTooltipsChanged: scheduleSave()
    onDockAppTooltipsChanged: scheduleSave()
    onNightLightEnabledChanged: {
        if (nightLightEnabled && !nightLightBackend) {
            nightLightDetectProc.running = true;
        }
        updateNightLight();
        scheduleSave();
    }
    onNightLightScheduleChanged: {
        updateNightLight();
        scheduleSave();
    }

    function _isIpcNightLightBackend() {
        return nightLightBackend === "wl-gammarelay-rs" || nightLightBackend === "hyprsunset";
    }

    function _quantizeNightLightKelvin(kelvin, step) {
        if (kelvin >= 6450) return 6500;
        return Math.max(1500, Math.min(6500, Math.round(kelvin / step) * step));
    }

    function kelvinForIntensity(intensity) {
        const val = Math.max(0, Math.min(100, Number(intensity) || 0));
        return _quantizeNightLightKelvin(6500 - (val / 100.0) * 4300, 50);
    }

    function _parseTimeMinutes(timeStr) {
        const parts = String(timeStr || "00:00").split(":");
        const h = Math.max(0, Math.min(23, parseInt(parts[0], 10) || 0));
        const m = Math.max(0, Math.min(59, parseInt(parts[1], 10) || 0));
        return h * 60 + m;
    }

    function _formatTimeStr(timeStr) {
        const mins = _parseTimeMinutes(timeStr);
        const h = Math.floor(mins / 60);
        const m = mins % 60;
        return (h < 10 ? "0" : "") + h + ":" + (m < 10 ? "0" : "") + m;
    }

    function _buildNightLightCmd(k, smoothFade) {
        if (nightLightBackend === "wl-gammarelay-rs") {
            return ["wl-gammarelay-rs", "run"];
        } else if (nightLightBackend === "hyprsunset") {
            return ["hyprsunset"];
        } else if (nightLightBackend === "gammastep") {
            return smoothFade
                ? ["gammastep", "-c", "/dev/null", "-m", "wayland", "-l", "0:0", "-t", k + ":" + k]
                : ["gammastep", "-c", "/dev/null", "-m", "wayland", "-r", "-l", "0:0", "-t", k + ":" + k];
        } else if (nightLightBackend === "wlsunset") {
            return ["wlsunset", "-t", String(k), "-T", String(k + 1)];
        }
        return [];
    }

    function _applyIpcKelvin(k, withRetry) {
        if (nightLightBackend === "wl-gammarelay-rs") {
            if (withRetry) {
                Quickshell.execDetached(["sh", "-c", "i=0; while [ $i -lt 10 ]; do busctl --user set-property rs.wl-gammarelay / rs.wl.gammarelay Temperature q " + k + " 2>/dev/null && exit 0; i=$((i+1)); sleep 0.15; done"]);
            } else {
                Quickshell.execDetached(["busctl", "--user", "set-property", "rs.wl-gammarelay", "/", "rs.wl.gammarelay", "Temperature", "q", String(k)]);
            }
        } else if (nightLightBackend === "hyprsunset") {
            const cmdStr = k >= 6500 ? "hyprctl hyprsunset identity" : ("hyprctl hyprsunset temperature " + k);
            if (withRetry) {
                Quickshell.execDetached(["sh", "-c", "i=0; while [ $i -lt 10 ]; do " + cmdStr + " >/dev/null 2>&1 && exit 0; i=$((i+1)); sleep 0.15; done"]);
            } else if (k >= 6500) {
                Quickshell.execDetached(["hyprctl", "hyprsunset", "identity"]);
            } else {
                Quickshell.execDetached(["hyprctl", "hyprsunset", "temperature", String(k)]);
            }
        }
    }

    function _commitNightLightProc() {
        if (!nightLightBackend) return;
        const shouldRun = nightLightEnabled && _pendingNightLightKelvin < 6500;

        if (_isIpcNightLightBackend()) {
            const targetK = shouldRun ? _pendingNightLightKelvin : 6500;
            if (!shouldRun) _nightLightRetryCount = 0;
            if (!nightLightProc.running && !_externalNightLightRunning) {
                if (!shouldRun) {
                    _activeNightLightKelvin = 6500;
                    return;
                }
                const cmd = _buildNightLightCmd(targetK, true);
                if (cmd.length === 0) return;
                _nightLightNeedsRestart = false;
                _activeNightLightKelvin = targetK;
                nightLightProc.command = cmd;
                nightLightProc.running = true;
                nightLightStableTimer.restart();
                nightLightIpcApplyTimer.restart();
                return;
            }
            if (_activeNightLightKelvin === targetK) return;
            _activeNightLightKelvin = targetK;
            _applyIpcKelvin(targetK, false);
            return;
        }

        if (!shouldRun) {
            _nightLightNeedsRestart = false;
            _nightLightRetryCount = 0;
            _activeNightLightKelvin = 6500;
            if (nightLightProc.running) {
                // SIGTERM lets gammastep fade smoothly back to 6500K
                nightLightProc.running = false;
            } else if (_externalNightLightRunning) {
                _externalNightLightRunning = false;
                Quickshell.execDetached(["pkill", "-TERM", "-x", nightLightBackend]);
            }
            return;
        }

        // Skip restart if already running at the exact same Kelvin (prevents flicker on reload & 30s ticks)
        if (_activeNightLightKelvin === _pendingNightLightKelvin && (nightLightProc.running || _externalNightLightRunning)) {
            return;
        }

        const fromNeutral = _activeNightLightKelvin >= 6500 && !nightLightProc.running && !_externalNightLightRunning;
        const cmd = _buildNightLightCmd(_pendingNightLightKelvin, fromNeutral);
        if (cmd.length === 0) return;

        if (_externalNightLightRunning) {
            _externalNightLightRunning = false;
            _nightLightNeedsRestart = true;
            Quickshell.execDetached(["pkill", "-KILL", "-x", nightLightBackend]);
            nightLightRestartDelayTimer.restart();
            return;
        }

        if (nightLightProc.running) {
            _nightLightNeedsRestart = true;
            // Kill immediately so gammastep does not fade back to 6500K between steps
            if (typeof nightLightProc.signal === "function") {
                nightLightProc.signal(9);
            } else {
                Quickshell.execDetached(["pkill", "-KILL", "-x", nightLightBackend]);
            }
        } else {
            _nightLightNeedsRestart = false;
            _activeNightLightKelvin = _pendingNightLightKelvin;
            nightLightProc.command = cmd;
            nightLightProc.running = true;
            nightLightStableTimer.restart();
        }
    }

    function applyNightLightKelvin(kelvin) {
        const step = _isIpcNightLightBackend() ? 50 : 200;
        const k = _quantizeNightLightKelvin(kelvin, step);
        nightLightCurrentKelvin = k;
        _pendingNightLightKelvin = k;
        if (nightLightEnabled && nightLightProc.running && _activeNightLightKelvin === k) {
            return;
        }
        nightLightApplyTimer.restart();
    }

    function updateNightLight() {
        if (!nightLightEnabled || !Array.isArray(nightLightSchedule) || nightLightSchedule.length === 0) {
            nightLightCurrentIntensity = 0;
            nightLightDirection = 0;
            applyNightLightKelvin(6500);
            return;
        }
        const sorted = nightLightSchedule
            .map(s => ({ mins: _parseTimeMinutes(s.time), intensity: Math.max(0, Math.min(100, Number(s.intensity) || 0)) }))
            .sort((a, b) => a.mins - b.mins);

        if (sorted.length === 1) {
            nightLightCurrentIntensity = sorted[0].intensity;
            nightLightDirection = 0;
            applyNightLightKelvin(6500 - (nightLightCurrentIntensity / 100.0) * 4300);
            return;
        }

        const now = new Date();
        const curMins = now.getHours() * 60 + now.getMinutes() + now.getSeconds() / 60.0;

        let prev = sorted[sorted.length - 1];
        let next = sorted[0];
        let prevMins = prev.mins - 1440;
        let nextMins = next.mins;

        for (let i = 0; i < sorted.length; i++) {
            if (sorted[i].mins <= curMins) {
                prev = sorted[i];
                prevMins = prev.mins;
                if (i + 1 < sorted.length) {
                    next = sorted[i + 1];
                    nextMins = next.mins;
                } else {
                    next = sorted[0];
                    nextMins = next.mins + 1440;
                }
            } else {
                break;
            }
        }

        const span = Math.max(0.001, nextMins - prevMins);
        const t = Math.max(0.0, Math.min(1.0, (curMins - prevMins) / span));
        const diff = next.intensity - prev.intensity;
        nightLightDirection = Math.abs(diff) < 0.5 ? 0 : (diff > 0 ? 1 : -1);
        nightLightCurrentIntensity = prev.intensity + diff * t;
        applyNightLightKelvin(6500 - (nightLightCurrentIntensity / 100.0) * 4300);
    }

    function addNightLightStop(timeStr, intensity) {
        const formatted = _formatTimeStr(timeStr);
        const val = Math.max(0, Math.min(100, Math.round(Number(intensity) || 0)));
        const next = nightLightSchedule.filter(s => _formatTimeStr(s.time) !== formatted);
        next.push({ time: formatted, intensity: val });
        next.sort((a, b) => _parseTimeMinutes(a.time) - _parseTimeMinutes(b.time));
        nightLightSchedule = next;
    }

    function removeNightLightStop(index) {
        if (!Array.isArray(nightLightSchedule) || nightLightSchedule.length <= 1) return;
        const next = nightLightSchedule.slice();
        next.splice(index, 1);
        nightLightSchedule = next;
    }

    function setNightLightStopIntensity(index, intensity) {
        if (!Array.isArray(nightLightSchedule) || index < 0 || index >= nightLightSchedule.length) return;
        const next = nightLightSchedule.slice();
        next[index] = {
            time: next[index].time,
            intensity: Math.max(0, Math.min(100, Math.round(Number(intensity) || 0)))
        };
        nightLightSchedule = next;
    }

    function updateNightLightStop(index, timeStr, intensity) {
        if (!Array.isArray(nightLightSchedule) || index < 0 || index >= nightLightSchedule.length) return;
        const formatted = /^\d{1,2}:\d{2}$/.test(String(timeStr || "").trim())
            ? _formatTimeStr(timeStr)
            : nightLightSchedule[index].time;
        const val = Math.max(0, Math.min(100, Math.round(Number(intensity) || 0)));
        const next = nightLightSchedule.slice();
        next[index] = { time: formatted, intensity: val };
        next.sort((a, b) => _parseTimeMinutes(a.time) - _parseTimeMinutes(b.time));
        nightLightSchedule = next;
    }

    Process {
        id: nightLightDetectProc
        command: [
            "sh", "-c",
            "B=none; " +
            "if command -v wl-gammarelay-rs >/dev/null 2>&1 && command -v busctl >/dev/null 2>&1; then B=wl-gammarelay-rs; " +
            "elif [ -n \"$HYPRLAND_INSTANCE_SIGNATURE\" ] && command -v hyprsunset >/dev/null 2>&1; then B=hyprsunset; " +
            "elif command -v gammastep >/dev/null 2>&1; then B=gammastep; " +
            "elif command -v wlsunset >/dev/null 2>&1; then B=wlsunset; fi; " +
            "for O in wl-gammarelay-rs hyprsunset gammastep wlsunset; do " +
            "  if [ \"$O\" != \"$B\" ]; then pkill -TERM -f \"(^|/)$O( |$)\" 2>/dev/null || true; fi; " +
            "done; " +
            "CUR=''; EXT=0; " +
            "if [ \"$B\" = \"wl-gammarelay-rs\" ]; then " +
            "  if pgrep -af '(^|/)wl-gammarelay-rs( |$)' >/dev/null 2>&1; then EXT=1; fi; " +
            "elif [ \"$B\" = \"hyprsunset\" ]; then " +
            "  if pgrep -af '(^|/)hyprsunset( |$)' >/dev/null 2>&1; then EXT=1; fi; " +
            "elif [ \"$B\" = \"gammastep\" ]; then " +
            "  LINE=$(pgrep -af '(^|/)gammastep( |$)' 2>/dev/null | head -n1); " +
            "  if [ -n \"$LINE\" ]; then EXT=1; CUR=$(printf '%s' \"$LINE\" | grep -oE '\\-t [0-9]+:[0-9]+' | head -n1 | sed -E 's/-t ([0-9]+):.*/\\1/'); fi; " +
            "elif [ \"$B\" = \"wlsunset\" ]; then " +
            "  LINE=$(pgrep -af '(^|/)wlsunset( |$)' 2>/dev/null | head -n1); " +
            "  if [ -n \"$LINE\" ]; then EXT=1; CUR=$(printf '%s' \"$LINE\" | grep -oE '\\-t [0-9]+' | head -n1 | sed -E 's/-t ([0-9]+)/\\1/'); fi; " +
            "fi; " +
            "printf '%s|%s|%s\\n' \"$B\" \"$EXT\" \"$CUR\""
        ]
        running: true
        stdout: SplitParser {
            onRead: line => {
                const parts = line.trim().split("|");
                const b = parts[0] || "";
                const ext = parts[1] === "1";
                const curK = parseInt(parts[2] || "", 10);
                root.nightLightBackend = (b === "wl-gammarelay-rs" || b === "hyprsunset" || b === "gammastep" || b === "wlsunset") ? b : "";
                if (ext) {
                    root._externalNightLightRunning = true;
                    if (!isNaN(curK) && curK >= 1500 && curK < 6500) {
                        root._activeNightLightKelvin = curK;
                    } else {
                        root._activeNightLightKelvin = -1;
                    }
                }
                if (root.nightLightEnabled || ext) root.updateNightLight();
            }
        }
    }

    Process {
        id: nightLightProc
        onExited: {
            if (root._nightLightNeedsRestart && root.nightLightEnabled && root._pendingNightLightKelvin < 6500) {
                root._nightLightNeedsRestart = false;
                root._activeNightLightKelvin = root._pendingNightLightKelvin;
                const cmd = root._buildNightLightCmd(root._pendingNightLightKelvin, false);
                if (cmd.length > 0) {
                    nightLightProc.command = cmd;
                    nightLightProc.running = true;
                    nightLightStableTimer.restart();
                }
            } else {
                root._activeNightLightKelvin = 6500;
                if (root.nightLightEnabled && root._pendingNightLightKelvin < 6500 && root._nightLightRetryCount < 5) {
                    root._nightLightRetryCount += 1;
                    nightLightRetryTimer.interval = 1000 * root._nightLightRetryCount;
                    nightLightRetryTimer.restart();
                }
            }
        }
    }

    Timer {
        id: nightLightIpcApplyTimer
        interval: 250
        repeat: false
        onTriggered: {
            if (root._isIpcNightLightBackend() && root.nightLightEnabled) {
                root._applyIpcKelvin(root._pendingNightLightKelvin, true);
            }
        }
    }

    Timer {
        id: nightLightStableTimer
        interval: 5000
        repeat: false
        onTriggered: {
            if (nightLightProc.running) {
                root._nightLightRetryCount = 0;
            }
        }
    }

    Timer {
        id: nightLightRetryTimer
        interval: 1000
        repeat: false
        onTriggered: {
            if (root.nightLightEnabled && root._pendingNightLightKelvin < 6500 && !nightLightProc.running) {
                root._commitNightLightProc();
            }
        }
    }

    Timer {
        id: nightLightRestartDelayTimer
        interval: 80
        repeat: false
        onTriggered: {
            if (root._nightLightNeedsRestart && root.nightLightEnabled && root._pendingNightLightKelvin < 6500 && !nightLightProc.running) {
                root._nightLightNeedsRestart = false;
                root._activeNightLightKelvin = root._pendingNightLightKelvin;
                const cmd = root._buildNightLightCmd(root._pendingNightLightKelvin, false);
                if (cmd.length > 0) {
                    nightLightProc.command = cmd;
                    nightLightProc.running = true;
                }
            }
        }
    }

    Timer {
        id: nightLightApplyTimer
        interval: 350
        repeat: false
        onTriggered: root._commitNightLightProc()
    }

    Timer {
        id: nightLightTimer
        interval: 30000
        running: root.nightLightEnabled
        repeat: true
        triggeredOnStart: true
        onTriggered: root.updateNightLight()
    }
    Process {
        id: depCheckProc
        command: [
            "sh", "-c",
            "printf '%s|%s|%s|%s\\n' " +
            "\"$(command -v swayidle >/dev/null 2>&1 && echo 1 || echo 0)\" " +
            "\"$([ -x /usr/lib/goa-daemon ] && (command -v gnome-online-accounts-gtk >/dev/null 2>&1 || command -v gnome-control-center >/dev/null 2>&1) && echo 1 || echo 0)\" " +
            "\"$(command -v grim >/dev/null 2>&1 && echo 1 || echo 0)\" " +
            "\"$(command -v awww >/dev/null 2>&1 && echo 1 || echo 0)\""
        ]
        running: true
        stdout: SplitParser {
            onRead: line => {
                const parts = line.trim().split("|");
                if (parts.length >= 4) {
                    root.hasSwayidle = parts[0] === "1";
                    root.hasGoaCalendar = parts[1] === "1";
                    root.hasGrim = parts[2] === "1";
                    root.hasAwww = parts[3] === "1";
                }
            }
        }
    }

    function refreshDeps() {
        if (!depCheckProc.running) depCheckProc.running = true;
    }

    Timer {
        interval: 20000
        running: true
        repeat: true
        onTriggered: root.refreshDeps()
    }

    function syncIdleDaemon() {
        if (!_loaded || _applyingFile) return;
        Quickshell.execDetached(["python3", Quickshell.shellPath("scripts/idle-manager.py")]);
    }

    onDesktopWidgetsVisibleChanged: {
        scheduleSave();
        if (!desktopWidgetsVisible) editingDesktopWidgets = false;
    }
    onDesktopIconsVisibleChanged: scheduleSave()
    onDesktopIconsSnapGridChanged: scheduleSave()
    onDesktopIconsAvoidWidgetsChanged: scheduleSave()
    onDesktopIconScaleChanged: scheduleSave()
    onDesktopIconPositionsChanged: scheduleRuntimeSave()

    property bool _runtimeLoaded: false
    property bool _applyingRuntimeFile: false

    FileView {
        id: runtimeStateFile
        path: root.runtimeStatePath
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const wasLoaded = root._loaded;
            const prevDarkMode = root.darkMode;
            const raw = text();
            if (raw && raw.trim().length > 0) {
                try {
                    const data = JSON.parse(raw);
                    root._applyingRuntimeFile = true;
                    if (data.desktopIconPositions && typeof data.desktopIconPositions === "object" && !Array.isArray(data.desktopIconPositions)) {
                        root.desktopIconPositions = data.desktopIconPositions;
                    }
                    root._applyingRuntimeFile = false;
                } catch (e) {
                    root._applyingRuntimeFile = false;
                }
            }
            root._runtimeLoaded = true;
        }
        onLoadFailed: {
            root._runtimeLoaded = true;
            if (Object.keys(root.desktopIconPositions || {}).length > 0) {
                runtimeSaveTimer.restart();
            }
        }
    }

    Timer {
        id: runtimeSaveTimer
        interval: 220
        onTriggered: root.writeRuntimeStateNow()
    }

    function scheduleRuntimeSave() {
        if (!_runtimeLoaded || _applyingRuntimeFile) return;
        runtimeSaveTimer.restart();
    }

    function writeRuntimeStateNow() {
        const payload = JSON.stringify({
            desktopIconPositions: root.desktopIconPositions
        }, null, 2) + "\n";

        Quickshell.execDetached([
            "python3", "-c",
            "import os, sys; p = sys.argv[1]; os.makedirs(os.path.dirname(p), exist_ok=True); tmp = p + '.tmp'; open(tmp, 'w').write(sys.argv[2]); os.replace(tmp, p)",
            root.runtimeStatePath,
            payload
        ]);
    }
    onPolkitEnabledChanged: scheduleSave()
    onAutoApplyUpdatesChanged: scheduleSave()
    onHidePausedLockMediaChanged: scheduleSave()
    onInstantScreenshotChanged: scheduleSave()
    onInstantScreenshotActionChanged: scheduleSave()
    onIdleEnabledChanged: { scheduleSave(); idleSyncTimer.restart(); }
    onIdleLockSecChanged: { scheduleSave(); idleSyncTimer.restart(); }
    onIdleSleepSecChanged: { scheduleSave(); idleSyncTimer.restart(); }

    Timer {
        id: idleSyncTimer
        interval: 350
        onTriggered: root.syncIdleDaemon()
    }
    onDndChanged: scheduleSave()
    onUseAwwwChanged: scheduleSave()
    onAutoRotateChanged: scheduleSave()
    onRotateIntervalSecChanged: scheduleSave()
    onRotateOrderChanged: scheduleSave()
    onMatugenSchemeChanged: {
        scheduleSave();
        if (_loaded && !_applyingFile && currentWallpaper) {
            applyTemplatesNow();
        }
    }
    onCurrentWallpaperChanged: scheduleSave()
    onScreenshotsDirChanged: scheduleSave()
    onScreenshotCtrlSquareChanged: scheduleSave()
    onScreenshotShiftMoveChanged: scheduleSave()
    onWallpapersDirChanged: scheduleSave()
    onUserAvatarPathChanged: scheduleSave()
    onPinnedAppsChanged: scheduleSave()
    onRecentEmojisChanged: scheduleSave()

    function recordRecentEmoji(ch) {
        if (!ch) return;
        const next = [ch, ...recentEmojis.filter(e => e !== ch)].slice(0, 16);
        recentEmojis = next;
    }
    onEnabledTemplatesChanged: scheduleSave()
    onHiddenTrayIdsChanged: scheduleSave()
    onShowHideFromBarOptionChanged: scheduleSave()
    onQsTilesChanged: scheduleSave()
    onTopBarItemsChanged: scheduleSave()
    onTopBarOrderChanged: scheduleSave()

    function toggleOverlay(name, outputName) {
        if (name === "screenshot") {
            screenshotOpen = !screenshotOpen;
            return;
        }
        qsInitialPage = "";
        morphFromW = currentCardW;
        morphFromH = currentCardH;
        morphFromRight = currentCardRight;
        previousOverlay = activeOverlay;
        const targetOut = outputName || "";
        if (activeOverlay === name && (!targetOut || !activeOverlayOutput || targetOut === activeOverlayOutput)) {
            activeOverlay = "";
            activeOverlayOutput = "";
        } else {
            if (targetOut) activeOverlayOutput = targetOut;
            activeOverlay = name;
        }
        if (activeOverlay === "quicksettings" || activeOverlay === "wallpapers") {
            refreshDeps();
        }
    }

    function openQuickSettingsPage(page, outputName) {
        qsInitialPage = page || "";
        morphFromW = currentCardW;
        morphFromH = currentCardH;
        morphFromRight = currentCardRight;
        previousOverlay = activeOverlay;
        if (outputName) activeOverlayOutput = outputName;
        activeOverlay = "quicksettings";
    }

    function closeOverlay() {
        if (screenshotOpen) {
            screenshotOpen = false;
            return;
        }
        previousOverlay = activeOverlay;
        activeOverlay = "";
        activeOverlayOutput = "";
    }

    function lock() {
        screenshotOpen = false;
        activeOverlay = "";
        activeOverlayOutput = "";
        locked = true;
    }

    function cycleDockMode() {
        if (dockMode === "always") dockMode = "popup";
        else if (dockMode === "popup") dockMode = "off";
        else dockMode = "always";
    }
}
