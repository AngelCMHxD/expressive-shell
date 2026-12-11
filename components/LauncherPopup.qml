import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Wayland
import "../theme"
import "../services"

// Adaptive Expressive Hub + Spotlight/Raycast Hybrid App Launcher
PanelWindow {
    id: launcherWin

    required property var modelData
    screen: modelData

    readonly property bool isOpen: ShellState.activeOverlay === "launcher" && Umbriel.isOverlayOutput(modelData)
    property bool windowVisible: false
    property bool morphStart: false
    property bool morphBehaviorsEnabled: false
    property int morphSlideDir: 1
    visible: windowVisible

    Timer {
        id: morphOutTimer
        interval: 45
        onTriggered: {
            if (!launcherWin.isOpen) {
                launcherWin.windowVisible = false;
                card.state = "closed";
            }
        }
    }

    Timer {
        id: openTrigger
        interval: 25
        onTriggered: {
            const wasMorph = launcherWin.morphStart;
            launcherWin.morphBehaviorsEnabled = true;
            launcherWin.morphStart = false;
            card.state = "open";
            if (wasMorph) launcherSlideAnim.restart();
            ShellState.reportOverlayGeometry("launcher", 680, 540, 0);
            searchInput.forceActiveFocus();
        }
    }

    Timer {
        id: closeHideTimer
        interval: 160
        onTriggered: {
            if (!launcherWin.isOpen) launcherWin.windowVisible = false;
        }
    }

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

    // =========================================================================
    // State
    // =========================================================================
    property string query: ""
    readonly property string trimmedQuery: query.trim()
    readonly property bool isSearchMode: trimmedQuery.length > 0
    readonly property string queryMode: {
        if (trimmedQuery.startsWith("!") || Bangs.parse(trimmedQuery) !== null) return "bang";
        if (trimmedQuery.startsWith("=")) return "calc";
        if (trimmedQuery.startsWith(">")) return "run";
        if (trimmedQuery.startsWith("?")) return "web";
        if (evalMath(trimmedQuery) !== null) return "calc";
        return "search";
    }

    property string activeCategory: "All"
    property bool listViewMode: false
    property int selectedIdx: 0
    property real lastMouseX: -1
    property real lastMouseY: -1
    property var appLookup: ({})
    property var availableCategories: ["All", "Pinned"]

    // Browse mode model (incremental ListModel for smooth GridView/ListView transitions)
    ListModel { id: appModel }

    // Search/Command mode unified ranked results
    ListModel { id: searchModel }

    // =========================================================================
    // Built-in Quick Shell & System Commands
    // =========================================================================
    readonly property var systemCommands: [
        { id: "cmd:settings",    name: "Shell Settings",     desc: "Open Expressive Shell settings",           icon: "󰒓", keywords: "settings config preferences" },
        { id: "cmd:customize",   name: "Customize Bar",      desc: "Customize top bar, dock & controls",       icon: "󰕮", keywords: "customize bar dock layout" },
        { id: "cmd:wallpapers",  name: "Wallpapers",         desc: "Open wallpaper picker & theme generator",  icon: "󰸉", keywords: "wallpaper background theme" },
        { id: "cmd:sysmon",      name: "System Monitor",     desc: "View CPU, RAM, disk & processes",          icon: "󰘚", keywords: "system monitor cpu ram htop" },
        { id: "cmd:screenshot",  name: "Screenshot",         desc: "Capture region, window or full screen",    icon: "󰄀", keywords: "screenshot capture snip" },
        { id: "cmd:clipboard",   name: "Clipboard History",  desc: "Browse & paste recent clipboard items",    icon: "󰅌", keywords: "clipboard paste history" },
        { id: "cmd:emoji",       name: "Emoji Picker",       desc: "Search and copy emojis",                   icon: "󰞅", keywords: "emoji smiley unicode" },
        { id: "cmd:dnd",         name: "Toggle Do Not Disturb", desc: "Mute or unmute notification popups",    icon: "󰂛", keywords: "dnd notifications mute quiet" },
        { id: "cmd:update",      name: "Check for Updates",  desc: "Check Expressive Shell repo for updates",  icon: "󰚰", keywords: "update upgrade pull git" },
        { id: "cmd:reload",      name: "Reload Shell",       desc: "Restart Quickshell to refresh config",     icon: "󰑓", keywords: "reload restart quickshell" },
        { id: "cmd:lock",        name: "Lock Screen",        desc: "Lock the current session",                 icon: "󰌾", keywords: "lock screen session" },
        { id: "cmd:suspend",     name: "Suspend / Sleep",    desc: "Put the computer to sleep",                icon: "󰤄", keywords: "sleep suspend hibernate" },
        { id: "cmd:reboot",      name: "Reboot",             desc: "Restart the computer",                     icon: "󰜉", keywords: "reboot restart system" },
        { id: "cmd:poweroff",    name: "Power Off",          desc: "Shut down the computer",                   icon: "󰐥", keywords: "shutdown poweroff turn off" }
    ]

    function executeSystemCommand(cmdId) {
        switch (cmdId) {
        case "cmd:settings":
            ShellState.openQuickSettingsPage("settings", modelData.name);
            break;
        case "cmd:customize":
            ShellState.openQuickSettingsPage("customize", modelData.name);
            break;
        case "cmd:wallpapers":
            ShellState.toggleOverlay("wallpapers", modelData.name);
            break;
        case "cmd:sysmon":
            ShellState.openQuickSettingsPage("sysmon", modelData.name);
            break;
        case "cmd:screenshot":
            ShellState.toggleOverlay("screenshot", modelData.name);
            break;
        case "cmd:clipboard":
            ShellState.toggleOverlay("clipboard", modelData.name);
            break;
        case "cmd:emoji":
            ShellState.toggleOverlay("emoji", modelData.name);
            break;
        case "cmd:dnd":
            ShellState.closeOverlay();
            ShellState.dnd = !ShellState.dnd;
            break;
        case "cmd:update":
            ShellState.closeOverlay();
            UpdateChecker.requestCheck(true);
            break;
        case "cmd:reload":
            ShellState.closeOverlay();
            Quickshell.execDetached(["sh", "-c", "pkill -x qs 2>/dev/null; pkill -x quickshell 2>/dev/null; sleep 0.2; exec qs"]);
            break;
        case "cmd:lock":
            ShellState.closeOverlay();
            SystemStatus.lockSession();
            break;
        case "cmd:suspend":
            ShellState.closeOverlay();
            SystemStatus.suspendSystem();
            break;
        case "cmd:reboot":
            ShellState.closeOverlay();
            SystemStatus.rebootSystem();
            break;
        case "cmd:session":
            ShellState.toggleOverlay("session", modelData.name);
            break;
        case "cmd:poweroff":
            ShellState.closeOverlay();
            SystemStatus.poweroffSystem();
            break;
        }
    }

    // =========================================================================
    // Safe Inline Calculator (supports +, -, *, /, %, ^, (), sqrt, sin, cos, tan, log, abs, pi, e)
    // =========================================================================
    function evalMath(raw) {
        let s = String(raw || "").trim();
        if (s.startsWith("=")) s = s.slice(1).trim();
        if (s.length === 0) return null;
        // Must contain at least one digit and one operator/function/paren (avoid triggering on plain numbers or words)
        if (!/[0-9]/.test(s)) return null;
        if (!raw.trim().startsWith("=") && !/[+\-*/^%()]/.test(s)) return null;

        // Whitelist characters only
        if (!/^[0-9a-zA-Z+\-*/^%().,\s]+$/.test(s)) return null;

        // Replace constants & functions with Math.* equivalents
        const replaced = s
            .replace(/\^/g, "**")
            .replace(/\bpi\b/gi, "Math.PI")
            .replace(/\be\b/g, "Math.E")
            .replace(/\b(sqrt|abs|round|floor|ceil|sin|cos|tan|log|log10|min|max|pow)\b/gi, m => "Math." + m.toLowerCase());

        // Fast-path: exact arbitrary-precision BigInt for pure integer expressions (+, -, *, ^, ())
        if (/^[0-9+\-*^()\s]+$/.test(s)) {
            try {
                const bigExpr = s.replace(/\^/g, "**").replace(/\b(\d+)\b/g, "$1n");
                const bigVal = Function("\"use strict\"; return (" + bigExpr + ");")();
                if (typeof bigVal === "bigint") return bigVal.toString();
            } catch (e) {}
        }

        // Reject any remaining bare identifiers that aren't Math.*
        const stripped = replaced.replace(/Math\.(PI|E|sqrt|abs|round|floor|ceil|sin|cos|tan|log|log10|min|max|pow)/g, "");
        if (/[a-zA-Z_]/.test(stripped)) return null;

        try {
            const val = Function("\"use strict\"; return (" + replaced + ");")();
            if (typeof val !== "number" || !isFinite(val)) return null;
            // Format cleanly without overflowing MAX_SAFE_INTEGER
            if (Number.isInteger(val) && Math.abs(val) <= Number.MAX_SAFE_INTEGER) {
                return String(val);
            }
            return String(Number(val.toPrecision(12)));
        } catch (e) {
            return null;
        }
    }

    // =========================================================================
    // Fuzzy Search + Rich-Text Match Highlighting
    // =========================================================================
    function escapeHtml(str) {
        return String(str || "")
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;");
    }

    function fuzzyScore(text, q) {
        const t = String(text || "").toLowerCase();
        if (!q || !t) return { score: 0, indices: [] };
        // Exact prefix match gets highest score
        if (t.startsWith(q)) {
            const idx = [];
            for (let i = 0; i < q.length; i++) idx.push(i);
            return { score: 120 + (q.length / t.length) * 30, indices: idx };
        }
        // Contiguous substring match
        const subPos = t.indexOf(q);
        if (subPos !== -1) {
            const idx = [];
            for (let i = 0; i < q.length; i++) idx.push(subPos + i);
            const wordBoundary = (subPos === 0 || /[\s\-_.]/.test(t[subPos - 1])) ? 25 : 0;
            return { score: 85 + wordBoundary - subPos * 0.5, indices: idx };
        }
        // Subsequence fuzzy match
        let qi = 0;
        let score = 0;
        let lastIdx = -2;
        const indices = [];
        for (let ti = 0; ti < t.length && qi < q.length; ti++) {
            if (t[ti] === q[qi]) {
                indices.push(ti);
                score += 10;
                if (ti === lastIdx + 1) score += 8; // consecutive bonus
                if (ti === 0 || /[\s\-_.]/.test(t[ti - 1])) score += 12; // word start bonus
                lastIdx = ti;
                qi++;
            }
        }
        if (qi < q.length) return { score: 0, indices: [] };
        return { score: score - (t.length - q.length) * 0.15, indices: indices };
    }

    function highlightMatches(text, indices) {
        const s = String(text || "");
        if (!indices || indices.length === 0) return escapeHtml(s);
        const set = new Set(indices);
        const hlColor = String(Theme.primary);
        let out = "";
        for (let i = 0; i < s.length; i++) {
            const ch = escapeHtml(s[i]);
            if (set.has(i)) out += "<b><font color=\"" + hlColor + "\">" + ch + "</font></b>";
            else out += ch;
        }
        return out;
    }

    // =========================================================================
    // Category Classification
    // =========================================================================
    function categoryForApp(app) {
        const cats = (app.categories || []).map(c => String(c).toLowerCase());
        const has = list => cats.some(c => list.includes(c));
        if (has(["network", "webbrowser", "email", "chat", "instantmessaging", "p2p", "ircclient"])) return "Internet";
        if (has(["development", "ide", "building", "debugger", "revisioncontrol", "webdevelopment"])) return "Dev";
        if (has(["audiovideo", "audio", "video", "music", "player", "recorder", "tv"])) return "Media";
        if (has(["game", "arcade", "actiongame", "adventuregame", "simulation", "strategygame"])) return "Games";
        if (has(["graphics", "2dgraphics", "3dgraphics", "photography", "rastergraphics", "vectorgraphics"])) return "Graphics";
        if (has(["office", "wordprocessor", "spreadsheet", "presentation", "calendar", "finance"])) return "Office";
        if (has(["system", "settings", "utility", "terminalemulator", "filemanager", "monitor", "packagemanager"])) return "System";
        return "Other";
    }

    // =========================================================================
    // Browse Mode Model Sync
    // =========================================================================
    function computeBrowseApps() {
        const all = DesktopEntries.applications.values || [];
        const items = [];
        const lookup = {};
        const catCounts = {};

        for (let i = 0; i < all.length; i++) {
            const app = all[i];
            if (!app || app.noDisplay) continue;
            lookup[app.id] = app;
            const cat = categoryForApp(app);
            catCounts[cat] = (catCounts[cat] || 0) + 1;

            if (activeCategory === "Pinned" && !ShellState.isAppPinned(app.id)) continue;
            if (activeCategory === "Frequent" && ShellState.appLaunchCount(app.id) <= 0) continue;
            if (activeCategory !== "All" && activeCategory !== "Pinned" && activeCategory !== "Frequent" && cat !== activeCategory) continue;

            items.push(app);
        }

        // Update available categories list
        const order = ["Internet", "Dev", "Media", "System", "Office", "Graphics", "Games", "Other"];
        const nextCats = ["All", "Pinned"];
        const hasFrequent = all.some(a => a && !a.noDisplay && ShellState.appLaunchCount(a.id) > 0);
        if (hasFrequent) nextCats.push("Frequent");
        for (const c of order) {
            if (catCounts[c] > 0) nextCats.push(c);
        }
        availableCategories = nextCats;

        items.sort((a, b) => {
            if (activeCategory === "Frequent" || ShellState.launcherSortByUsage) {
                const ca = ShellState.appLaunchCount(a.id);
                const cb = ShellState.appLaunchCount(b.id);
                if (ca !== cb) return cb - ca;
            }
            return (a.name || "").localeCompare(b.name || "");
        });

        appLookup = lookup;
        return items;
    }

    function syncBrowseApps() {
        const next = computeBrowseApps();
        const nextIds = new Set(next.map(a => a.id));

        for (let i = appModel.count - 1; i >= 0; i--) {
            if (!nextIds.has(appModel.get(i).appId)) {
                appModel.remove(i);
            }
        }

        for (let targetIdx = 0; targetIdx < next.length; targetIdx++) {
            const app = next[targetIdx];
            const iconPath = Umbriel.iconForAppId(app.id) || Umbriel._resolveIconName(app.icon);
            const desc = app.comment || app.genericName || "";
            const cat = categoryForApp(app);

            let curIdx = -1;
            for (let j = targetIdx; j < appModel.count; j++) {
                if (appModel.get(j).appId === app.id) {
                    curIdx = j;
                    break;
                }
            }

            if (curIdx === -1) {
                appModel.insert(targetIdx, {
                    appId: app.id,
                    appName: app.name || app.id,
                    appIcon: iconPath,
                    appDesc: desc,
                    appCat: cat
                });
            } else if (curIdx !== targetIdx) {
                appModel.move(curIdx, targetIdx, 1);
            }
        }
    }

    // =========================================================================
    // Search & Command Mode Sync (incremental diff so only new/removed items animate)
    // =========================================================================
    function _diffKey(kind, itemId) {
        // Singleton dynamic rows update in-place instead of remove+insert blinking while typing
        if (kind === "calc" || kind === "web" || kind === "run" || kind === "run_term" || kind === "bang_open") return kind;
        return kind + ":" + itemId;
    }

    function applySearchModelDiff(nextList) {
        const nextMap = {};
        for (let i = 0; i < nextList.length; i++) {
            const key = _diffKey(nextList[i].kind, nextList[i].itemId);
            nextList[i]._key = key;
            nextMap[key] = true;
        }

        // 1. Remove items no longer in results
        for (let i = searchModel.count - 1; i >= 0; i--) {
            const row = searchModel.get(i);
            const k = _diffKey(row.kind, row.itemId);
            if (!nextMap[k]) searchModel.remove(i);
        }

        // 2. Insert new items, move reordered items, update text/value in-place
        for (let targetIdx = 0; targetIdx < nextList.length; targetIdx++) {
            const item = nextList[targetIdx];
            let curIdx = -1;
            for (let j = targetIdx; j < searchModel.count; j++) {
                const row = searchModel.get(j);
                if (_diffKey(row.kind, row.itemId) === item._key) {
                    curIdx = j;
                    break;
                }
            }
            if (curIdx === -1) {
                searchModel.insert(targetIdx, {
                    kind: item.kind,
                    itemId: item.itemId,
                    titleHtml: item.titleHtml,
                    subtitle: item.subtitle,
                    badge: item.badge,
                    iconSource: item.iconSource,
                    iconGlyph: item.iconGlyph
                });
            } else {
                if (curIdx !== targetIdx) searchModel.move(curIdx, targetIdx, 1);
                searchModel.setProperty(targetIdx, "itemId", item.itemId);
                searchModel.setProperty(targetIdx, "titleHtml", item.titleHtml);
                searchModel.setProperty(targetIdx, "subtitle", item.subtitle);
                searchModel.setProperty(targetIdx, "badge", item.badge);
            }
        }
    }

    function syncSearchResults() {
        const raw = trimmedQuery;
        if (raw.length === 0) {
            searchModel.clear();
            return;
        }

        const nextList = [];
        const q = raw.toLowerCase();

        // 0. Helium-style local !bangs (`!yt lofi`, `lofi !yt`, or `!` autocomplete)
        if (raw === "!") {
            const sugs = Bangs.suggest("", 12);
            for (let i = 0; i < sugs.length; i++) {
                const s = sugs[i];
                nextList.push({
                    kind: "bang_fill",
                    itemId: "!" + s.trigger + " ",
                    titleHtml: "<b>!" + escapeHtml(s.trigger) + "</b>  —  " + escapeHtml(s.name),
                    subtitle: "Press Enter to search " + s.name,
                    badge: "BANG",
                    iconSource: "",
                    iconGlyph: "󱐋"
                });
            }
            applySearchModelDiff(nextList);
            return;
        }
        const bangParsed = Bangs.parse(raw);
        if (bangParsed !== null) {
            if (bangParsed.entry) {
                const siteName = bangParsed.entry[0];
                const url = Bangs.resolveUrl(bangParsed.entry, bangParsed.query);
                nextList.push({
                    kind: "bang_open",
                    itemId: url,
                    titleHtml: bangParsed.query.length > 0
                        ? ("Search <b>" + escapeHtml(siteName) + "</b> for <b>" + escapeHtml(bangParsed.query) + "</b>")
                        : ("Open <b>" + escapeHtml(siteName) + "</b>"),
                    subtitle: url,
                    badge: "!" + bangParsed.trigger.toUpperCase(),
                    iconSource: "",
                    iconGlyph: "󱐋"
                });
            }
            if (bangParsed.position === "start" && bangParsed.query.length === 0) {
                const sugs = Bangs.suggest(bangParsed.trigger, 12);
                for (let i = 0; i < sugs.length; i++) {
                    const s = sugs[i];
                    if (bangParsed.entry && s.trigger === bangParsed.trigger) continue;
                    nextList.push({
                        kind: "bang_fill",
                        itemId: "!" + s.trigger + " ",
                        titleHtml: "<b>!" + escapeHtml(s.trigger) + "</b>  —  " + escapeHtml(s.name),
                        subtitle: "Press Enter to search " + s.name,
                        badge: "BANG",
                        iconSource: "",
                        iconGlyph: "󱐋"
                    });
                }
            }
            if (nextList.length > 0) {
                applySearchModelDiff(nextList);
                return;
            }
        }

        // 1. Run shell command mode (`> cmd`)
        if (raw.startsWith(">")) {
            const cmd = raw.slice(1).trim();
            if (cmd.length > 0) {
                nextList.push({
                    kind: "run",
                    itemId: cmd,
                    titleHtml: "Run <b>" + escapeHtml(cmd) + "</b>",
                    subtitle: "Execute command in background shell",
                    badge: "RUN",
                    iconSource: "",
                    iconGlyph: "󰆍"
                });
                nextList.push({
                    kind: "run_term",
                    itemId: cmd,
                    titleHtml: "Run in terminal: <b>" + escapeHtml(cmd) + "</b>",
                    subtitle: "Open in terminal window",
                    badge: "TERM",
                    iconSource: "",
                    iconGlyph: "󰞷"
                });
            }
            applySearchModelDiff(nextList);
            return;
        }

        // 2. Web search mode (`? query`)
        if (raw.startsWith("?")) {
            const term = raw.slice(1).trim();
            if (term.length > 0) {
                nextList.push({
                    kind: "web",
                    itemId: term,
                    titleHtml: "Search web for <b>" + escapeHtml(term) + "</b>",
                    subtitle: "Open in default browser",
                    badge: "WEB",
                    iconSource: "",
                    iconGlyph: "󰖟"
                });
            }
            applySearchModelDiff(nextList);
            return;
        }

        // 3. Inline Calculator (`= expr` or auto-detected math)
        const mathAns = evalMath(raw);
        if (raw.startsWith("=")) {
            const expr = raw.slice(1).trim();
            nextList.push({
                kind: "calc",
                itemId: mathAns !== null ? mathAns : "",
                titleHtml: mathAns !== null ? ("<b>" + escapeHtml(mathAns) + "</b>") : "<b>…</b>",
                subtitle: mathAns !== null
                    ? (expr + "  ·  Press Enter to copy result")
                    : (expr.length > 0 ? (expr + "  ·  Keep typing…") : "Type a math expression (e.g. = 42 * 1.15)"),
                badge: "CALC",
                iconSource: "",
                iconGlyph: "󰪚"
            });
            applySearchModelDiff(nextList);
            return;
        }
        if (mathAns !== null) {
            nextList.push({
                kind: "calc",
                itemId: mathAns,
                titleHtml: "<b>" + escapeHtml(mathAns) + "</b>",
                subtitle: raw + "  ·  Press Enter to copy result",
                badge: "CALC",
                iconSource: "",
                iconGlyph: "󰪚"
            });
        }

        const scored = [];

        // 4. Match System / Shell Commands
        for (let i = 0; i < systemCommands.length; i++) {
            const c = systemCommands[i];
            const mName = fuzzyScore(c.name, q);
            const mKw = fuzzyScore(c.keywords, q);
            const best = Math.max(mName.score, mKw.score * 0.85);
            if (best > 0) {
                scored.push({
                    score: best + 5,
                    kind: "cmd",
                    itemId: c.id,
                    titleHtml: mName.score > 0 ? highlightMatches(c.name, mName.indices) : escapeHtml(c.name),
                    subtitle: c.desc,
                    badge: "ACTION",
                    iconSource: "",
                    iconGlyph: c.icon
                });
            }
        }

        // 5. Fuzzy-match Apps
        const all = DesktopEntries.applications.values || [];
        const lookup = {};
        for (let i = 0; i < all.length; i++) {
            const app = all[i];
            if (!app || app.noDisplay) continue;
            lookup[app.id] = app;

            const name = app.name || app.id;
            const mName = fuzzyScore(name, q);
            const mGen = fuzzyScore(app.genericName || "", q);
            const mCom = fuzzyScore(app.comment || "", q);
            const mId = fuzzyScore(app.id || "", q);
            const best = Math.max(mName.score, mGen.score * 0.8, mCom.score * 0.65, mId.score * 0.75);
            if (best <= 0) continue;

            const usageBoost = ShellState.launcherSortByUsage ? Math.min(20, ShellState.appLaunchCount(app.id) * 2) : 0;
            const iconPath = Umbriel.iconForAppId(app.id) || Umbriel._resolveIconName(app.icon);
            scored.push({
                score: best + usageBoost,
                kind: "app",
                itemId: app.id,
                titleHtml: mName.score > 0 ? highlightMatches(name, mName.indices) : escapeHtml(name),
                subtitle: app.comment || app.genericName || app.id,
                badge: categoryForApp(app).toUpperCase(),
                iconSource: iconPath,
                iconGlyph: ""
            });
        }
        appLookup = lookup;

        scored.sort((a, b) => b.score - a.score);
        const limit = Math.min(scored.length, 40);
        for (let i = 0; i < limit; i++) {
            nextList.push(scored[i]);
        }

        // 6. Web search fallback at bottom
        nextList.push({
            kind: "web",
            itemId: raw,
            titleHtml: "Search web for <b>" + escapeHtml(raw) + "</b>",
            subtitle: "Open in default browser",
            badge: "WEB",
            iconSource: "",
            iconGlyph: "󰖟"
        });

        applySearchModelDiff(nextList);
    }

    function syncAll() {
        if (isSearchMode) syncSearchResults();
        else syncBrowseApps();
    }

    Component.onCompleted: syncBrowseApps()

    Connections {
        target: ShellState
        function onLauncherSortByUsageChanged() { launcherWin.syncAll(); }
        function onPinnedAppsChanged() { if (!launcherWin.isSearchMode) launcherWin.syncBrowseApps(); }
    }

    onActiveCategoryChanged: {
        selectedIdx = 0;
        appGrid.contentY = 0;
        browseList.contentY = 0;
        syncBrowseApps();
    }

    onIsOpenChanged: {
        if (isOpen) {
            closeHideTimer.stop();
            morphOutTimer.stop();
            if (query !== "") {
                query = "";
                searchInput.text = "";
            }
            activeCategory = "All";
            syncBrowseApps();
            selectedIdx = 0;
            lastMouseX = -1;
            lastMouseY = -1;
            appGrid.contentY = 0;
            browseList.contentY = 0;
            searchList.contentY = 0;
            const doMorph = ShellState.overlaysShareRegion(ShellState.previousOverlay, "launcher")
                && ShellState.morphFromW > 40 && ShellState.morphFromH > 40;
            morphBehaviorsEnabled = false;
            morphStart = doMorph;
            if (doMorph) {
                morphSlideDir = ShellState.overlaySlideDir(ShellState.previousOverlay, "launcher");
                launcherContentCol.opacity = 0.0;
            } else {
                launcherContentCol.opacity = 1.0;
                launcherContentSlide.x = 0;
            }
            card.state = doMorph ? "morph" : "closed";
            windowVisible = true;
            if (doMorph) morphBehaviorsEnabled = true;
            openTrigger.restart();
        } else {
            openTrigger.stop();
            if (ShellState.overlaysShareRegion("launcher", ShellState.activeOverlay)) {
                morphOutTimer.restart();
            } else {
                card.state = "closed";
                closeHideTimer.restart();
            }
        }
    }

    Timer {
        id: syncDebounceTimer
        interval: 35
        repeat: false
        onTriggered: launcherWin.syncAll()
    }

    onQueryChanged: {
        selectedIdx = 0;
        searchList.contentY = 0;
        // Populate immediately on first character so the mode-switch animation never stalls mid-flight
        if (isSearchMode && searchModel.count === 0) {
            syncDebounceTimer.stop();
            syncSearchResults();
        } else {
            syncDebounceTimer.restart();
        }
    }

    // =========================================================================
    // Activation / Launch Helpers
    // =========================================================================
    function launchById(appId) {
        const app = appLookup[appId];
        if (app) ShellState.recordAppLaunch(appId);
        ShellState.closeOverlay();
        if (app) ShellState.launchDesktopEntry(app);
    }

    function activateSearchItem(idx) {
        if (idx < 0 || idx >= searchModel.count) return;
        const item = searchModel.get(idx);
        if (item.kind === "app") {
            launchById(item.itemId);
        } else if (item.kind === "cmd") {
            executeSystemCommand(item.itemId);
        } else if (item.kind === "calc") {
            if (!item.itemId) return;
            Quickshell.execDetached(["sh", "-c", "printf '%s' \"$1\" | wl-copy", "sh", item.itemId]);
            Quickshell.execDetached(["notify-send", "-a", "Expressive Shell", "-i", "accessories-calculator", "Copied result", item.itemId]);
            ShellState.closeOverlay();
        } else if (item.kind === "run") {
            ShellState.closeOverlay();
            Quickshell.execDetached(["sh", "-c", item.itemId]);
        } else if (item.kind === "run_term") {
            ShellState.closeOverlay();
            Quickshell.execDetached(["sh", "-c", "for t in foot kitty alacritty ghostty wezterm konsole gnome-terminal; do command -v $t >/dev/null 2>&1 && exec $t -e sh -c \"$1; echo; read -p 'Press Enter to close...' _\"; done", "sh", item.itemId]);
        } else if (item.kind === "bang_open") {
            ShellState.closeOverlay();
            Quickshell.execDetached(["xdg-open", item.itemId]);
        } else if (item.kind === "bang_fill") {
            searchInput.text = item.itemId;
            searchInput.cursorPosition = searchInput.text.length;
            searchInput.forceActiveFocus();
        } else if (item.kind === "web") {
            ShellState.closeOverlay();
            Quickshell.execDetached(["xdg-open", "https://www.google.com/search?q=" + encodeURIComponent(item.itemId)]);
        }
    }

    function launchSelected() {
        if (isSearchMode) {
            activateSearchItem(selectedIdx);
        } else {
            if (appModel.count === 0) return;
            const idx = Math.max(0, Math.min(selectedIdx, appModel.count - 1));
            launchById(appModel.get(idx).appId);
        }
    }

    function ensureSelectedVisible() {
        if (isSearchMode) {
            const firstIsCalc = searchModel.count > 0 && searchModel.get(0).kind === "calc";
            const rowTop = selectedIdx <= 0 ? 0 : ((firstIsCalc ? 62 : 54) + (selectedIdx - 1) * 54);
            const rowH = (selectedIdx === 0 && firstIsCalc) ? 58 : 50;
            const rowBottom = rowTop + rowH;
            const maxScroll = Math.max(0, searchList.contentHeight - searchList.height);
            let nextY = searchList.contentY;
            if (rowBottom > nextY + searchList.height) {
                nextY = Math.min(maxScroll, rowBottom - searchList.height);
            } else if (rowTop < nextY) {
                nextY = Math.max(0, rowTop);
            }
            if (Math.abs(nextY - searchList.contentY) > 0.5) {
                searchScrollAnim.stop();
                searchScrollAnim.to = nextY;
                searchScrollAnim.start();
            }
        } else if (listViewMode) {
            browseList.positionViewAtIndex(selectedIdx, ListView.Contain);
        } else {
            appGrid.positionViewAtIndex(selectedIdx, GridView.Contain);
        }
    }

    // Click outside to close
    MouseArea {
        anchors.fill: parent
        onClicked: ShellState.closeOverlay()
    }

    // =========================================================================
    // Main Floating M3E Card
    // =========================================================================
    Rectangle {
        id: card
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: ShellState.dockMode === "off" ? 18 : 12
        width: launcherWin.morphStart ? ShellState.morphFromW : 680
        height: launcherWin.morphStart ? ShellState.morphFromH : 540
        radius: Theme.radiusExtraLarge
        color: Theme.glassSurface
        border.width: 1
        border.color: Theme.glassBorder
        clip: true

        Behavior on width {
            enabled: launcherWin.morphBehaviorsEnabled
            SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping; epsilon: 0.4 }
        }
        Behavior on height {
            enabled: launcherWin.morphBehaviorsEnabled
            SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping; epsilon: 0.4 }
        }

        MouseArea { anchors.fill: parent }

        transformOrigin: Item.Bottom
        state: "closed"
        opacity: 0.0
        scale: 0.88
        transform: Translate { id: cardTranslate; y: 16 }

        states: [
            State {
                name: "morph"
                PropertyChanges { target: card; opacity: 1.0; scale: 1.0 }
                PropertyChanges { target: cardTranslate; y: 0 }
            },
            State {
                name: "open"
                PropertyChanges { target: card; opacity: 1.0; scale: 1.0 }
                PropertyChanges { target: cardTranslate; y: 0 }
            },
            State {
                name: "closed"
                PropertyChanges { target: card; opacity: 0.0; scale: 0.88 }
                PropertyChanges { target: cardTranslate; y: 16 }
            }
        ]

        transitions: [
            Transition {
                from: "closed"; to: "open"
                ParallelAnimation {
                    NumberAnimation { target: card; property: "opacity"; from: 0.0; to: 1.0; duration: 45; easing.type: Easing.OutQuad }
                    SpringAnimation { target: card; property: "scale"; spring: 7.5; damping: 0.36; epsilon: 0.004 }
                    SpringAnimation { target: cardTranslate; property: "y"; spring: 7.5; damping: 0.36; epsilon: 0.004 }
                }
            },
            Transition {
                from: "open"; to: "closed"
                SequentialAnimation {
                    ParallelAnimation {
                        NumberAnimation { target: card; property: "opacity"; duration: 120; easing.type: Easing.OutQuad }
                        NumberAnimation { target: card; property: "scale"; duration: 130; easing.type: Easing.InCubic }
                        NumberAnimation { target: cardTranslate; property: "y"; duration: 130; easing.type: Easing.InCubic }
                    }
                    ScriptAction {
                        script: { if (!launcherWin.isOpen) launcherWin.windowVisible = false; }
                    }
                }
            }
        ]

        ParallelAnimation {
            id: launcherSlideAnim
            NumberAnimation { target: launcherContentSlide; property: "x"; from: launcherWin.morphSlideDir * 28; to: 0; duration: 210; easing.type: Easing.OutCubic }
            NumberAnimation { target: launcherContentCol; property: "opacity"; from: 0.0; to: 1.0; duration: 170; easing.type: Easing.OutQuad }
        }

        ColumnLayout {
            id: launcherContentCol
            anchors.fill: parent
            anchors.margins: 18
            spacing: 12
            transform: Translate { id: launcherContentSlide; x: 0 }

            // =================================================================
            // Search & Command Bar
            // =================================================================
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 46
                radius: Theme.radiusPill
                color: Theme.surfaceContainerHigh
                border.width: searchInput.activeFocus ? 1.5 : 1
                border.color: searchInput.activeFocus ? Theme.primary : Theme.glassBorder
                Behavior on border.color { ColorAnimation { duration: Motion.fast } }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 10
                    spacing: 10

                    Text {
                        id: searchModeIcon
                        text: launcherWin.queryMode === "bang" ? "󱐋"
                            : (launcherWin.queryMode === "calc" ? "󰪚"
                            : (launcherWin.queryMode === "run" ? "󰆍"
                            : (launcherWin.queryMode === "web" ? "󰖟" : "󰍉")))
                        color: Theme.primary
                        font.family: Theme.fontMono
                        font.pixelSize: 17
                        onTextChanged: modeIconPop.restart()
                        SequentialAnimation {
                            id: modeIconPop
                            NumberAnimation { target: searchModeIcon; property: "scale"; to: 0.72; duration: 60; easing.type: Easing.InQuad }
                            SpringAnimation { target: searchModeIcon; property: "scale"; to: 1.0; spring: Motion.popSpring; damping: Motion.popDamping; epsilon: 0.01 }
                        }
                    }

                    TextInput {
                        id: searchInput
                        Layout.fillWidth: true
                        color: Theme.fgSurface
                        selectionColor: Theme.primaryContainer
                        selectedTextColor: Theme.fgPrimaryContainer
                        font.family: Theme.fontSans
                        font.pixelSize: 14
                        clip: true

                        onTextChanged: launcherWin.query = text

                        Keys.onEscapePressed: {
                            if (searchInput.text.length > 0) searchInput.text = "";
                            else ShellState.closeOverlay();
                        }
                        Keys.onReturnPressed: launcherWin.launchSelected()
                        Keys.onEnterPressed: launcherWin.launchSelected()
                        Keys.onTabPressed: event => {
                            if (!launcherWin.isSearchMode) {
                                launcherWin.listViewMode = !launcherWin.listViewMode;
                            }
                            event.accepted = true;
                        }
                        Keys.onRightPressed: {
                            if (!launcherWin.isSearchMode && !launcherWin.listViewMode) {
                                if (launcherWin.selectedIdx + 1 < appModel.count) {
                                    launcherWin.selectedIdx++;
                                    launcherWin.ensureSelectedVisible();
                                }
                            }
                        }
                        Keys.onLeftPressed: {
                            if (!launcherWin.isSearchMode && !launcherWin.listViewMode) {
                                if (launcherWin.selectedIdx > 0) {
                                    launcherWin.selectedIdx--;
                                    launcherWin.ensureSelectedVisible();
                                }
                            }
                        }
                        Keys.onDownPressed: {
                            const maxCount = launcherWin.isSearchMode ? searchModel.count : appModel.count;
                            const step = (launcherWin.isSearchMode || launcherWin.listViewMode) ? 1 : 6;
                            if (maxCount > 0) {
                                launcherWin.selectedIdx = Math.min(maxCount - 1, launcherWin.selectedIdx + step);
                                launcherWin.ensureSelectedVisible();
                            }
                        }
                        Keys.onUpPressed: {
                            const step = (launcherWin.isSearchMode || launcherWin.listViewMode) ? 1 : 6;
                            launcherWin.selectedIdx = Math.max(0, launcherWin.selectedIdx - step);
                            launcherWin.ensureSelectedVisible();
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: searchInput.text.length === 0
                            text: "Search apps, !bang, = math, > run, ? web..."
                            color: Theme.fgSurfaceVariant
                            font.family: Theme.fontSans
                            font.pixelSize: 14
                        }
                    }

                    // Active prefix mode badge (animated pop-in/out)
                    Rectangle {
                        readonly property bool shown: launcherWin.isSearchMode && launcherWin.queryMode !== "search"
                        visible: opacity > 0.01 || Layout.preferredWidth > 1
                        opacity: shown ? 1.0 : 0.0
                        scale: shown ? 1.0 : 0.72
                        Layout.preferredHeight: 22
                        Layout.preferredWidth: shown ? (modeBadgeTxt.implicitWidth + 14) : 0
                        radius: 11
                        color: Theme.primaryContainer
                        clip: true

                        Behavior on Layout.preferredWidth { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping; epsilon: 0.5 } }
                        Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
                        Behavior on scale { SpringAnimation { spring: Motion.popSpring; damping: Motion.popDamping; epsilon: 0.01 } }

                        Text {
                            id: modeBadgeTxt
                            anchors.centerIn: parent
                            text: launcherWin.queryMode.toUpperCase()
                            color: Theme.fgPrimaryContainer
                            font.family: Theme.fontSans
                            font.pixelSize: 10
                            font.weight: Font.Bold
                        }
                    }

                    // Clear button (animated pop-in/out)
                    Rectangle {
                        readonly property bool shown: searchInput.text.length > 0
                        visible: opacity > 0.01 || Layout.preferredWidth > 1
                        opacity: shown ? 1.0 : 0.0
                        scale: shown ? (clrM.pressed ? 0.88 : 1.0) : 0.6
                        Layout.preferredWidth: shown ? 26 : 0
                        Layout.preferredHeight: 26
                        radius: 13
                        color: clrM.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                        Behavior on Layout.preferredWidth { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping; epsilon: 0.5 } }
                        Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
                        Behavior on scale { SpringAnimation { spring: Motion.popSpring; damping: Motion.popDamping; epsilon: 0.01 } }
                        Behavior on color { ColorAnimation { duration: Motion.fast } }
                        Text { anchors.centerIn: parent; text: "󰅖"; color: Theme.fgSurfaceVariant; font.family: Theme.fontMono; font.pixelSize: 13 }
                        MouseArea {
                            id: clrM
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: searchInput.text = ""
                        }
                    }

                    // Grid / List view toggle (Browse mode, animated)
                    Rectangle {
                        readonly property bool shown: !launcherWin.isSearchMode
                        visible: opacity > 0.01 || Layout.preferredWidth > 1
                        opacity: shown ? 1.0 : 0.0
                        scale: shown ? (viewToggleM.pressed ? 0.88 : 1.0) : 0.6
                        Layout.preferredWidth: shown ? 30 : 0
                        Layout.preferredHeight: 30
                        radius: 15
                        color: viewToggleM.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                        Behavior on Layout.preferredWidth { SpringAnimation { spring: Motion.morphSpring; damping: Motion.morphDamping; epsilon: 0.5 } }
                        Behavior on opacity { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
                        Behavior on scale { SpringAnimation { spring: Motion.popSpring; damping: Motion.popDamping; epsilon: 0.01 } }
                        Behavior on color { ColorAnimation { duration: Motion.fast } }
                        Text {
                            anchors.centerIn: parent
                            text: launcherWin.listViewMode ? "󰕰" : "󰉹"
                            color: Theme.fgSurfaceVariant
                            font.family: Theme.fontMono
                            font.pixelSize: 15
                        }
                        MouseArea {
                            id: viewToggleM
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: launcherWin.listViewMode = !launcherWin.listViewMode
                        }
                    }
                }
            }

            // =================================================================
            // Category Filter Chips (Browse mode only)
            // =================================================================
            Flickable {
                id: catBar
                readonly property bool shown: !launcherWin.isSearchMode
                opacity: shown ? 1.0 : 0.0
                enabled: shown
                Layout.fillWidth: true
                Layout.preferredHeight: shown ? 30 : 0
                Layout.bottomMargin: shown ? 0 : -12
                contentWidth: catRow.implicitWidth
                contentHeight: 30
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Behavior on Layout.preferredHeight { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                Behavior on Layout.bottomMargin { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

                Row {
                    id: catRow
                    spacing: 6
                    height: 30

                    Repeater {
                        model: launcherWin.availableCategories

                        delegate: Rectangle {
                            id: catChip
                            required property string modelData
                            readonly property bool active: launcherWin.activeCategory === modelData

                            height: 28
                            width: catTxt.implicitWidth + 22
                            radius: 14
                            anchors.verticalCenter: parent.verticalCenter
                            color: active
                                ? Theme.primaryContainer
                                : (catM.containsMouse ? Theme.surfaceContainerHighest : Theme.surfaceContainerHigh)
                            border.width: active ? 1 : 0
                            border.color: Theme.alpha(Theme.primary, 0.4)

                            scale: catM.pressed ? 0.94 : 1.0
                            Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                            Behavior on color { ColorAnimation { duration: Motion.fast } }

                            Text {
                                id: catTxt
                                anchors.centerIn: parent
                                text: catChip.modelData
                                color: catChip.active ? Theme.fgPrimaryContainer : Theme.fgSurfaceVariant
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                                font.weight: catChip.active ? Font.DemiBold : Font.Medium
                            }

                            MouseArea {
                                id: catM
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: launcherWin.activeCategory = catChip.modelData
                            }
                        }
                    }
                }
            }

            // =================================================================
            // Main Content Area (Browse Grid / Browse List / Spotlight Search)
            // =================================================================
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                // --- 1. Browse Mode: 6-column Expressive Grid ---
                GridView {
                    id: appGrid
                    readonly property bool shown: !launcherWin.isSearchMode && !launcherWin.listViewMode
                    visible: opacity > 0.01
                    opacity: shown ? 1.0 : 0.0
                    anchors.fill: parent
                    anchors.rightMargin: 6
                    clip: true
                    cellWidth: Math.floor(width / 6)
                    cellHeight: 88
                    model: appModel
                    boundsBehavior: Flickable.StopAtBounds

                    Behavior on opacity { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

                    add: Transition {
                        ParallelAnimation {
                            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 130; easing.type: Easing.OutCubic }
                            NumberAnimation { property: "scale"; from: 0.72; to: 1.0; duration: 180; easing.type: Easing.OutBack; easing.overshoot: 1.25 }
                        }
                    }
                    remove: Transition {
                        ParallelAnimation {
                            NumberAnimation { property: "opacity"; to: 0.0; duration: 90; easing.type: Easing.InCubic }
                            NumberAnimation { property: "scale"; to: 0.72; duration: 90; easing.type: Easing.InCubic }
                        }
                    }
                    move: Transition {
                        ParallelAnimation {
                            NumberAnimation { properties: "x,y"; duration: 160; easing.type: Easing.OutCubic }
                            NumberAnimation { property: "opacity"; to: 1.0; duration: 120; easing.type: Easing.OutCubic }
                            NumberAnimation { property: "scale"; to: 1.0; duration: 120; easing.type: Easing.OutCubic }
                        }
                    }
                    displaced: Transition {
                        ParallelAnimation {
                            NumberAnimation { properties: "x,y"; duration: 160; easing.type: Easing.OutCubic }
                            NumberAnimation { property: "opacity"; to: 1.0; duration: 120; easing.type: Easing.OutCubic }
                            NumberAnimation { property: "scale"; to: 1.0; duration: 120; easing.type: Easing.OutCubic }
                        }
                    }

                    ScrollBar.vertical: ScrollBar {
                        policy: ScrollBar.AsNeeded
                        width: 5
                        contentItem: Rectangle { implicitWidth: 5; radius: 3; color: Theme.primary; opacity: 0.75 }
                        background: Item {}
                    }

                    // Standalone gliding selection highlight
                    Rectangle {
                        id: gridHighlight
                        z: -1
                        readonly property bool active: appGrid.shown && appModel.count > 0 && launcherWin.selectedIdx >= 0 && launcherWin.selectedIdx < appModel.count
                        visible: opacity > 0.01
                        opacity: active ? 1.0 : 0.0
                        property real animX: (launcherWin.selectedIdx % 6) * appGrid.cellWidth + 4
                        property real animY: Math.floor(launcherWin.selectedIdx / 6) * appGrid.cellHeight + 4
                        Behavior on animX { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                        Behavior on animY { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                        Behavior on opacity { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

                        x: animX
                        y: animY - appGrid.contentY
                        width: Math.max(0, appGrid.cellWidth - 8)
                        height: appGrid.cellHeight - 8
                        radius: Theme.radiusMedium
                        color: Theme.alpha(Theme.primaryContainer, 0.85)
                    }

                    delegate: Item {
                        id: appCell
                        required property string appId
                        required property string appName
                        required property string appIcon
                        required property int index
                        readonly property bool isSelected: index === launcherWin.selectedIdx

                        width: appGrid.cellWidth
                        height: appGrid.cellHeight

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 4
                            radius: Theme.radiusMedium
                            color: (!appCell.isSelected && cellMouse.containsMouse)
                                ? Theme.alpha(Theme.surfaceContainerHigh, 0.8)
                                : "transparent"

                            scale: cellMouse.pressed ? 0.92 : (cellMouse.containsMouse ? 1.05 : 1.0)
                            Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                            Behavior on color { ColorAnimation { duration: Motion.fast } }

                            Column {
                                anchors.centerIn: parent
                                width: parent.width - 8
                                spacing: 6

                                Image {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: 42
                                    height: 42
                                    sourceSize.width: 84
                                    sourceSize.height: 84
                                    smooth: true
                                    mipmap: true
                                    source: appCell.appIcon
                                    onStatusChanged: {
                                        if (status === Image.Error && String(source) !== "image://icon/application-x-executable") {
                                            source = "image://icon/application-x-executable";
                                        }
                                    }
                                }

                                Item {
                                    id: labelClip
                                    width: parent.width
                                    height: nameText.implicitHeight
                                    clip: true

                                    readonly property bool isTruncated: nameText.implicitWidth > width + 1
                                    readonly property real overflow: isTruncated ? (Math.max(nameText.implicitWidth, nameText.paintedWidth) - width + 6) : 0
                                    readonly property bool shouldMarquee: isTruncated && (appCell.isSelected || cellMouse.containsMouse)

                                    onShouldMarqueeChanged: {
                                        if (!shouldMarquee) {
                                            marqueeAnim.stop();
                                            nameText.x = 0;
                                        }
                                    }

                                    Text {
                                        id: nameText
                                        x: 0
                                        width: labelClip.shouldMarquee ? implicitWidth : labelClip.width
                                        horizontalAlignment: labelClip.shouldMarquee ? Text.AlignLeft : Text.AlignHCenter
                                        elide: labelClip.shouldMarquee ? Text.ElideNone : Text.ElideRight
                                        text: appCell.appName
                                        color: appCell.isSelected ? Theme.fgPrimaryContainer : Theme.fgSurface
                                        font.family: Theme.fontSans
                                        font.pixelSize: 11
                                        font.weight: appCell.isSelected ? Font.DemiBold : Font.Normal
                                    }

                                    SequentialAnimation {
                                        id: marqueeAnim
                                        running: labelClip.shouldMarquee
                                        loops: Animation.Infinite
                                        PauseAnimation { duration: 350 }
                                        NumberAnimation { target: nameText; property: "x"; to: -labelClip.overflow; duration: Math.max(800, labelClip.overflow * 28); easing.type: Easing.InOutSine }
                                        PauseAnimation { duration: 700 }
                                        NumberAnimation { target: nameText; property: "x"; to: 0; duration: Math.max(600, labelClip.overflow * 20); easing.type: Easing.InOutSine }
                                        PauseAnimation { duration: 400 }
                                    }
                                }
                            }
                        }

                        MouseArea {
                            id: cellMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onPositionChanged: mouse => {
                                const pt = mapToItem(null, mouse.x, mouse.y);
                                if (launcherWin.lastMouseX < 0) { launcherWin.lastMouseX = pt.x; launcherWin.lastMouseY = pt.y; return; }
                                if (Math.abs(pt.x - launcherWin.lastMouseX) > 1.5 || Math.abs(pt.y - launcherWin.lastMouseY) > 1.5) {
                                    launcherWin.lastMouseX = pt.x;
                                    launcherWin.lastMouseY = pt.y;
                                    launcherWin.selectedIdx = appCell.index;
                                }
                            }
                            onClicked: mouse => {
                                if (mouse.button === Qt.RightButton) {
                                    const pt = appCell.mapToItem(null, mouse.x, mouse.y);
                                    ShellState.openAppMenu(appCell.appId, appCell.appName, pt.x, pt.y, false);
                                } else {
                                    launcherWin.launchById(appCell.appId);
                                }
                            }
                        }
                    }
                }

                // --- 2. Browse Mode: Compact List View ---
                ListView {
                    id: browseList
                    readonly property bool shown: !launcherWin.isSearchMode && launcherWin.listViewMode
                    visible: opacity > 0.01
                    opacity: shown ? 1.0 : 0.0
                    anchors.fill: parent
                    anchors.rightMargin: 6
                    clip: true
                    spacing: 4
                    model: appModel
                    boundsBehavior: Flickable.StopAtBounds

                    Behavior on opacity { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }

                    displaced: Transition {
                        NumberAnimation { properties: "x,y"; duration: 140; easing.type: Easing.OutCubic }
                    }

                    ScrollBar.vertical: ScrollBar {
                        policy: ScrollBar.AsNeeded
                        width: 5
                        contentItem: Rectangle { implicitWidth: 5; radius: 3; color: Theme.primary; opacity: 0.75 }
                        background: Item {}
                    }

                    delegate: Rectangle {
                        id: bRow
                        required property string appId
                        required property string appName
                        required property string appIcon
                        required property string appDesc
                        required property string appCat
                        required property int index
                        readonly property bool isSelected: index === launcherWin.selectedIdx

                        width: browseList.width - 8
                        height: 48
                        radius: Theme.radiusMedium
                        color: isSelected
                            ? Theme.alpha(Theme.primaryContainer, 0.85)
                            : (bRowM.containsMouse ? Theme.alpha(Theme.surfaceContainerHigh, 0.8) : "transparent")
                        scale: bRowM.pressed ? 0.97 : 1.0
                        Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }
                        Behavior on color { ColorAnimation { duration: Motion.fast } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 12

                            Image {
                                Layout.preferredWidth: 30
                                Layout.preferredHeight: 30
                                sourceSize.width: 60
                                sourceSize.height: 60
                                smooth: true
                                mipmap: true
                                source: bRow.appIcon
                                onStatusChanged: {
                                    if (status === Image.Error && String(source) !== "image://icon/application-x-executable") {
                                        source = "image://icon/application-x-executable";
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: bRow.appName
                                    color: bRow.isSelected ? Theme.fgPrimaryContainer : Theme.fgSurface
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                }
                                Text {
                                    Layout.fillWidth: true
                                    visible: bRow.appDesc.length > 0
                                    elide: Text.ElideRight
                                    text: bRow.appDesc
                                    color: bRow.isSelected ? Theme.alpha(Theme.fgPrimaryContainer, 0.8) : Theme.fgSurfaceVariant
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                }
                            }

                            Rectangle {
                                Layout.preferredHeight: 20
                                Layout.preferredWidth: bCatTxt.implicitWidth + 12
                                radius: 10
                                color: Theme.alpha(Theme.surfaceContainerHighest, 0.8)
                                Text {
                                    id: bCatTxt
                                    anchors.centerIn: parent
                                    text: bRow.appCat
                                    color: Theme.fgSurfaceVariant
                                    font.family: Theme.fontSans
                                    font.pixelSize: 10
                                    font.weight: Font.Medium
                                }
                            }
                        }

                        MouseArea {
                            id: bRowM
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onPositionChanged: mouse => {
                                const pt = mapToItem(null, mouse.x, mouse.y);
                                if (launcherWin.lastMouseX < 0) { launcherWin.lastMouseX = pt.x; launcherWin.lastMouseY = pt.y; return; }
                                if (Math.abs(pt.x - launcherWin.lastMouseX) > 1.5 || Math.abs(pt.y - launcherWin.lastMouseY) > 1.5) {
                                    launcherWin.lastMouseX = pt.x;
                                    launcherWin.lastMouseY = pt.y;
                                    launcherWin.selectedIdx = bRow.index;
                                }
                            }
                            onClicked: mouse => {
                                if (mouse.button === Qt.RightButton) {
                                    const pt = bRow.mapToItem(null, mouse.x, mouse.y);
                                    ShellState.openAppMenu(bRow.appId, bRow.appName, pt.x, pt.y, false);
                                } else {
                                    launcherWin.launchById(bRow.appId);
                                }
                            }
                        }
                    }
                }

                // --- 3. Search & Command Mode: Spotlight / Raycast Ranked List ---
                Item {
                    id: searchListWrap
                    readonly property bool shown: launcherWin.isSearchMode
                    visible: opacity > 0.01
                    opacity: shown ? 1.0 : 0.0
                    anchors.fill: parent
                    anchors.rightMargin: 6
                    clip: true

                    transform: Translate {
                        y: searchListWrap.shown ? 0 : 14
                        Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                    }
                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                    // Standalone highlight pill (never rides moving delegates or causes ListView auto-scroll)
                    Rectangle {
                        id: searchHighlight
                        readonly property bool active: searchModel.count > 0 && launcherWin.selectedIdx >= 0 && launcherWin.selectedIdx < searchModel.count
                        visible: opacity > 0.01
                        opacity: active ? 1.0 : 0.0
                        scale: active ? 1.0 : 0.94
                        readonly property bool firstIsCalc: searchModel.count > 0 && searchModel.get(0).kind === "calc"
                        property real animY: {
                            if (launcherWin.selectedIdx <= 0) return 0;
                            return (firstIsCalc ? 62 : 54) + (launcherWin.selectedIdx - 1) * 54;
                        }
                        Behavior on animY { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                        Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        Behavior on scale { SpringAnimation { spring: Motion.popSpring; damping: Motion.popDamping; epsilon: 0.005 } }

                        x: 0
                        y: animY - searchList.contentY
                        width: searchList.width - 8
                        height: (launcherWin.selectedIdx === 0 && firstIsCalc) ? 58 : 50
                        radius: Theme.radiusMedium
                        color: Theme.alpha(Theme.primaryContainer, 0.9)
                    }

                    NumberAnimation {
                        id: searchScrollAnim
                        target: searchList
                        property: "contentY"
                        duration: 150
                        easing.type: Easing.OutCubic
                    }

                    ListView {
                        id: searchList
                        anchors.fill: parent
                        spacing: 4
                        model: searchModel
                        currentIndex: -1
                        highlightFollowsCurrentItem: false
                        boundsBehavior: Flickable.StopAtBounds

                    add: Transition {
                        ParallelAnimation {
                            NumberAnimation { property: "opacity"; from: 0.0; to: 1.0; duration: 140; easing.type: Easing.OutCubic }
                            NumberAnimation { property: "scale"; from: 0.90; to: 1.0; duration: 200; easing.type: Easing.OutBack; easing.overshoot: 1.15 }
                            NumberAnimation { property: "x"; from: -10; to: 0; duration: 180; easing.type: Easing.OutCubic }
                        }
                    }
                    remove: Transition {
                        ParallelAnimation {
                            NumberAnimation { property: "opacity"; to: 0.0; duration: 100; easing.type: Easing.InCubic }
                            NumberAnimation { property: "scale"; to: 0.92; duration: 100; easing.type: Easing.InCubic }
                        }
                    }
                    move: Transition {
                        NumberAnimation { properties: "x,y"; duration: 200; easing.type: Easing.OutCubic }
                    }
                    displaced: Transition {
                        NumberAnimation { properties: "x,y"; duration: 200; easing.type: Easing.OutCubic }
                    }

                    ScrollBar.vertical: ScrollBar {
                        policy: ScrollBar.AsNeeded
                        width: 5
                        contentItem: Rectangle { implicitWidth: 5; radius: 3; color: Theme.primary; opacity: 0.75 }
                        background: Item {}
                    }

                    delegate: Rectangle {
                        id: sRow
                        required property string kind
                        required property string itemId
                        required property string titleHtml
                        required property string subtitle
                        required property string badge
                        required property string iconSource
                        required property string iconGlyph
                        required property int index
                        readonly property bool isSelected: index === launcherWin.selectedIdx
                        readonly property bool isCalc: kind === "calc"

                        width: searchList.width - 8
                        height: isCalc ? 58 : 50
                        radius: Theme.radiusMedium
                        color: isSelected
                            ? "transparent"
                            : (isCalc
                                ? Theme.alpha(Theme.surfaceContainerHigh, 0.9)
                                : (sRowM.containsMouse ? Theme.alpha(Theme.surfaceContainerHigh, 0.75) : "transparent"))
                        border.width: isCalc ? 1 : 0
                        border.color: Theme.alpha(Theme.primary, 0.35)
                        scale: sRowM.pressed ? 0.97 : 1.0
                        Behavior on scale { SpringAnimation { spring: Motion.spatialSpring; damping: Motion.spatialDamping } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 12

                            // App image or glyph icon badge
                            Item {
                                Layout.preferredWidth: 32
                                Layout.preferredHeight: 32

                                Image {
                                    anchors.fill: parent
                                    visible: sRow.iconSource.length > 0
                                    sourceSize.width: 64
                                    sourceSize.height: 64
                                    smooth: true
                                    mipmap: true
                                    source: sRow.iconSource
                                    onStatusChanged: {
                                        if (status === Image.Error && String(source) !== "image://icon/application-x-executable") {
                                            source = "image://icon/application-x-executable";
                                        }
                                    }
                                }

                                Rectangle {
                                    anchors.fill: parent
                                    visible: sRow.iconSource.length === 0
                                    radius: 10
                                    color: sRow.isSelected ? Theme.primary : Theme.surfaceContainerHighest
                                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                                    Text {
                                        anchors.centerIn: parent
                                        text: sRow.iconGlyph
                                        color: sRow.isSelected ? Theme.fgPrimary : Theme.primary
                                        font.family: Theme.fontMono
                                        font.pixelSize: 16
                                        Behavior on color { ColorAnimation { duration: Motion.fast } }
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1

                                // Per-digit animated calculator display (prefix/suffix diff + smooth Row.move)
                                Row {
                                    id: calcDigitsRow
                                    visible: sRow.isCalc
                                    Layout.fillWidth: true
                                    spacing: 0
                                    readonly property string displayStr: sRow.itemId.length > 0 ? sRow.itemId : "…"

                                    move: Transition {
                                        NumberAnimation { properties: "x"; duration: 160; easing.type: Easing.OutCubic }
                                    }

                                    ListModel { id: digitModel }

                                    function syncDigits(str) {
                                        const next = String(str || "…");
                                        let cur = "";
                                        for (let i = 0; i < digitModel.count; i++) cur += digitModel.get(i).ch;
                                        if (cur === next) return;

                                        // Longest common prefix
                                        let pre = 0;
                                        const minLen = Math.min(cur.length, next.length);
                                        while (pre < minLen && cur.charAt(pre) === next.charAt(pre)) pre++;

                                        // Longest common suffix (not overlapping prefix)
                                        let suf = 0;
                                        while (suf < (minLen - pre)
                                            && cur.charAt(cur.length - 1 - suf) === next.charAt(next.length - 1 - suf)) {
                                            suf++;
                                        }

                                        const oldMidLen = cur.length - pre - suf;
                                        const newMidLen = next.length - pre - suf;
                                        const sharedMid = Math.min(oldMidLen, newMidLen);

                                        // 1. Update overlapping middle characters in-place
                                        for (let i = 0; i < sharedMid; i++) {
                                            digitModel.setProperty(pre + i, "ch", next.charAt(pre + i));
                                        }
                                        // 2. Remove excess middle characters (suffix slides left)
                                        if (oldMidLen > newMidLen) {
                                            digitModel.remove(pre + sharedMid, oldMidLen - newMidLen);
                                        }
                                        // 3. Insert new middle characters (suffix slides right to make room)
                                        for (let i = sharedMid; i < newMidLen; i++) {
                                            digitModel.insert(pre + i, { ch: next.charAt(pre + i) });
                                        }
                                    }

                                    onDisplayStrChanged: syncDigits(displayStr)
                                    Component.onCompleted: syncDigits(displayStr)

                                    Repeater {
                                        model: digitModel

                                        delegate: Text {
                                            id: digitTxt
                                            required property string ch
                                            property bool initialized: false

                                            text: ch
                                            color: sRow.isSelected ? Theme.fgPrimaryContainer : Theme.fgSurface
                                            font.family: Theme.fontSans
                                            font.pixelSize: 16
                                            font.weight: Font.Bold
                                            transformOrigin: Item.Center
                                            transform: Translate { id: digitSlide; y: 0 }
                                            Behavior on color { ColorAnimation { duration: Motion.fast } }

                                            onChChanged: {
                                                if (initialized) digitTickAnim.restart();
                                            }
                                            Component.onCompleted: {
                                                initialized = true;
                                                digitTickAnim.restart();
                                            }

                                            ParallelAnimation {
                                                id: digitTickAnim
                                                NumberAnimation { target: digitSlide; property: "y"; from: 6; to: 0; duration: 150; easing.type: Easing.OutCubic }
                                                NumberAnimation { target: digitTxt; property: "opacity"; from: 0.25; to: 1.0; duration: 140; easing.type: Easing.OutCubic }
                                                SpringAnimation { target: digitTxt; property: "scale"; from: 0.82; to: 1.0; spring: Motion.popSpring; damping: Motion.popDamping; epsilon: 0.005 }
                                            }
                                        }
                                    }
                                }

                                Text {
                                    id: sTitleTxt
                                    visible: !sRow.isCalc
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    textFormat: Text.RichText
                                    text: sRow.titleHtml
                                    color: sRow.isSelected ? Theme.fgPrimaryContainer : Theme.fgSurface
                                    font.family: Theme.fontSans
                                    font.pixelSize: 13
                                    font.weight: Font.Medium
                                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    visible: sRow.subtitle.length > 0
                                    elide: Text.ElideRight
                                    text: sRow.subtitle
                                    color: sRow.isSelected ? Theme.alpha(Theme.fgPrimaryContainer, 0.8) : Theme.fgSurfaceVariant
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                                }
                            }

                            Rectangle {
                                Layout.preferredHeight: 20
                                Layout.preferredWidth: sBadgeTxt.implicitWidth + 12
                                radius: 10
                                color: sRow.isSelected ? Theme.alpha(Theme.primary, 0.22) : Theme.alpha(Theme.surfaceContainerHighest, 0.85)
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                                Text {
                                    id: sBadgeTxt
                                    anchors.centerIn: parent
                                    text: sRow.badge
                                    color: sRow.isSelected ? Theme.fgPrimaryContainer : Theme.fgSurfaceVariant
                                    font.family: Theme.fontSans
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                                }
                            }
                        }

                        MouseArea {
                            id: sRowM
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onPositionChanged: mouse => {
                                const pt = mapToItem(null, mouse.x, mouse.y);
                                if (launcherWin.lastMouseX < 0) { launcherWin.lastMouseX = pt.x; launcherWin.lastMouseY = pt.y; return; }
                                if (Math.abs(pt.x - launcherWin.lastMouseX) > 1.5 || Math.abs(pt.y - launcherWin.lastMouseY) > 1.5) {
                                    launcherWin.lastMouseX = pt.x;
                                    launcherWin.lastMouseY = pt.y;
                                    launcherWin.selectedIdx = sRow.index;
                                }
                            }
                            onClicked: mouse => {
                                if (mouse.button === Qt.RightButton && sRow.kind === "app") {
                                    const pt = sRow.mapToItem(null, mouse.x, mouse.y);
                                    const app = launcherWin.appLookup[sRow.itemId];
                                    ShellState.openAppMenu(sRow.itemId, app ? (app.name || sRow.itemId) : sRow.itemId, pt.x, pt.y, false);
                                } else {
                                    launcherWin.activateSearchItem(sRow.index);
                                }
                            }
                        }
                    }
                }
                }

                // Empty state
                Text {
                    anchors.centerIn: parent
                    visible: (!launcherWin.isSearchMode && appModel.count === 0) || (launcherWin.isSearchMode && searchModel.count === 0)
                    text: launcherWin.isSearchMode ? "No matching results" : ("No apps in " + launcherWin.activeCategory)
                    color: Theme.fgSurfaceVariant
                    font.family: Theme.fontSans
                    font.pixelSize: 13
                }
            }

            // =================================================================
            // Bottom Action & Shortcut Footer
            // =================================================================
            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 32
                radius: 12
                color: Theme.alpha(Theme.surfaceContainerHigh, 0.6)

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 8
                    spacing: 12

                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 16
                        clip: true

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.verticalCenterOffset: launcherWin.isSearchMode ? 0 : 6
                            opacity: launcherWin.isSearchMode ? 1.0 : 0.0
                            text: "↵ Run / Open   ·   ↑↓ Navigate   ·   Esc Clear"
                            color: Theme.fgSurfaceVariant
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                            Behavior on anchors.verticalCenterOffset { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.verticalCenterOffset: launcherWin.isSearchMode ? -6 : 0
                            opacity: launcherWin.isSearchMode ? 0.0 : 1.0
                            text: "↵ Launch   ·   Tab " + (launcherWin.listViewMode ? "Grid" : "List") + "   ·   Right-click Menu"
                            color: Theme.fgSurfaceVariant
                            font.family: Theme.fontSans
                            font.pixelSize: 11
                            Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                            Behavior on anchors.verticalCenterOffset { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                        }
                    }

                    // Quick system action buttons
                    Row {
                        spacing: 4
                        Repeater {
                            model: [
                                { icon: "󰸉", cmd: "cmd:wallpapers" },
                                { icon: "󰒓", cmd: "cmd:settings" },
                                { icon: "󰌾", cmd: "cmd:lock" },
                                { icon: "󰐥", cmd: "cmd:session" }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                width: 24
                                height: 24
                                radius: 12
                                color: qActM.containsMouse ? Theme.surfaceContainerHighest : "transparent"
                                scale: qActM.pressed ? 0.86 : (qActM.containsMouse ? 1.12 : 1.0)
                                Behavior on scale { SpringAnimation { spring: Motion.popSpring; damping: Motion.popDamping } }
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                                Text { anchors.centerIn: parent; text: modelData.icon; color: Theme.fgSurfaceVariant; font.family: Theme.fontMono; font.pixelSize: 13 }
                                MouseArea {
                                    id: qActM
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: launcherWin.executeSystemCommand(modelData.cmd)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
