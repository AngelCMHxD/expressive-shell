pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../theme"

Singleton {
    id: root

    property var workspaces: []
    property var windows: []
    property bool overviewOpen: false
    property var keyboardLayouts: []
    property int currentKeyboardLayoutIndex: 0

    readonly property bool hasMultipleKeyboardLayouts: keyboardLayouts.length > 1
    readonly property string currentKeyboardLayoutName: (keyboardLayouts.length > 0 && currentKeyboardLayoutIndex >= 0 && currentKeyboardLayoutIndex < keyboardLayouts.length)
        ? String(keyboardLayouts[currentKeyboardLayoutIndex])
        : ""
    readonly property string currentKeyboardLayoutCode: layoutShortCode(currentKeyboardLayoutName)

    // Live subscription to Umbriel JSON-line events
    Process {
        id: subProc
        command: ["umbriel", "subscribe", "workspaces,windows,overview,keyboard_layout"]
        running: true

        stdout: SplitParser {
            onRead: line => {
                if (!line || !line.trim()) return;
                try {
                    const msg = JSON.parse(line);
                    if (msg.event === "workspaces" && Array.isArray(msg.data)) {
                        root.workspaces = msg.data;
                    } else if (msg.event === "windows" && Array.isArray(msg.data)) {
                        root.windows = msg.data;
                    } else if (msg.event === "overview") {
                        root.overviewOpen = Boolean(msg.data && msg.data.open);
                    } else if (msg.event === "keyboard_layout" && msg.data) {
                        if (Array.isArray(msg.data.names)) {
                            root.keyboardLayouts = msg.data.names;
                        }
                        if (typeof msg.data.current_index === "number") {
                            root.currentKeyboardLayoutIndex = msg.data.current_index;
                        }
                    }
                } catch (e) {
                    console.warn("Umbriel: JSON parse error:", e);
                }
            }
        }

        onExited: (code, status) => {
            reconnectTimer.restart();
        }
    }

    Timer {
        id: reconnectTimer
        interval: 1500
        onTriggered: subProc.running = true
    }

    // Helpers
    function msg(args) {
        Quickshell.execDetached(["umbriel", "msg", ...args]);
    }

    function switchWorkspace(indexOrName) {
        msg(["workspace-switch", String(indexOrName)]);
    }

    function nextWorkspace() {
        msg(["workspace-next"]);
    }

    function previousWorkspace() {
        msg(["workspace-previous"]);
    }

    function focusWindow(winId) {
        msg(["window-focus", String(winId)]);
    }

    function terminateWindow(win) {
        if (!win) return;
        if (win.id !== undefined) {
            msg(["window-close", String(win.id)]);
        }
        Quickshell.execDetached(["bash", Quickshell.shellPath("scripts/end-task.sh"), String(win.app_id || ""), String(win.pid || "")]);
    }

    function openAppLocation(appId) {
        if (!appId) return;
        const entry = DesktopEntries.heuristicLookup(appId);
        let exe = "";
        if (entry && entry.command && entry.command.length > 0) {
            exe = String(entry.command[0] || "");
            if (exe === "env" || exe === "/usr/bin/env") {
                for (let i = 1; i < entry.command.length; i++) {
                    const tok = String(entry.command[i] || "");
                    if (tok && tok.indexOf("=") === -1) { exe = tok; break; }
                }
            }
        }
        if (!exe) {
            const raw = String(appId).trim();
            const parts = raw.split(".");
            exe = parts[parts.length - 1] || raw;
        }
        Quickshell.execDetached([
            "sh", "-c",
            "p=$(command -v \"$1\" 2>/dev/null || true); " +
            "if [ -n \"$p\" ]; then " +
            "  real=$(readlink -f \"$p\" 2>/dev/null || echo \"$p\"); " +
            "  dir=$(dirname \"$real\"); " +
            "  exec xdg-open \"$dir\"; " +
            "elif [ -d \"$HOME/.local/share/flatpak/app/$2\" ]; then " +
            "  exec xdg-open \"$HOME/.local/share/flatpak/app/$2\"; " +
            "elif [ -d \"/var/lib/flatpak/app/$2\" ]; then " +
            "  exec xdg-open \"/var/lib/flatpak/app/$2\"; " +
            "fi",
            "--", exe, String(appId)
        ]);
    }

    function terminateApp(appId) {
        if (!appId) return;
        const wins = windows.filter(w => w.app_id === appId && !w.scratchpad);
        const pids = [];
        for (const w of wins) {
            const pid = Number(w.pid);
            if (!isNaN(pid) && pid > 0 && pids.indexOf(pid) === -1) {
                pids.push(pid);
            }
        }
        for (const w of wins) {
            if (w.id !== undefined) msg(["window-close", String(w.id)]);
        }
        Quickshell.execDetached(["bash", Quickshell.shellPath("scripts/end-task.sh"), String(appId), ...pids.map(p => String(p))]);
    }

    function toggleOverview() {
        msg(["overview-toggle"]);
    }

    function toggleScratchpad(name) {
        msg(["scratchpad-toggle", String(name)]);
    }

    function nextKeyboardLayout() {
        msg(["keyboard-layout-next"]);
    }

    function selectKeyboardLayout(targetIndex) {
        const n = keyboardLayouts.length;
        if (n <= 1) return;
        const steps = ((targetIndex - currentKeyboardLayoutIndex) % n + n) % n;
        if (steps <= 0) return;
        if (steps === 1) {
            nextKeyboardLayout();
            return;
        }
        Quickshell.execDetached([
            "sh", "-c",
            "i=0; while [ \"$i\" -lt " + steps + " ]; do umbriel msg keyboard-layout-next; i=$((i+1)); done"
        ]);
    }

    function layoutShortCode(name) {
        if (!name) return "";
        const s = String(name).trim();
        const low = s.toLowerCase();

        // Specific country / regional overrides first (matches Expressive Shell e.g. GB, US, LA, BR)
        if (low.indexOf("uk") !== -1 || low.indexOf("united kingdom") !== -1 || low.indexOf("british") !== -1) return "GB";
        if (low.indexOf("english (us") !== -1 || low === "us" || low.indexOf("american") !== -1) return "US";
        if (low.indexOf("latin american") !== -1) {
            const hasOtherSpanish = keyboardLayouts.some(l => {
                const ll = String(l).toLowerCase();
                return ll.indexOf("spanish") !== -1 && ll.indexOf("latin american") === -1;
            });
            return hasOtherSpanish ? "LA" : "ES";
        }
        if (low.indexOf("brazil") !== -1) return "BR";
        if (low.indexOf("canadian") !== -1) return "CA";
        if (low.indexOf("swiss") !== -1) return "CH";
        if (low.indexOf("belgian") !== -1) return "BE";

        const map = [
            ["english", "US"],
            ["spanish", "ES"],
            ["español", "ES"],
            ["french", "FR"],
            ["français", "FR"],
            ["german", "DE"],
            ["deutsch", "DE"],
            ["italian", "IT"],
            ["portuguese", "PT"],
            ["japanese", "あ"],
            ["日本語", "あ"],
            ["korean", "한"],
            ["chinese", "中"],
            ["russian", "RU"],
            ["ukrainian", "UA"],
            ["polish", "PL"],
            ["dutch", "NL"],
            ["swedish", "SE"],
            ["norwegian", "NO"],
            ["danish", "DK"],
            ["finnish", "FI"],
            ["turkish", "TR"],
            ["czech", "CZ"],
            ["hungarian", "HU"],
            ["romanian", "RO"],
            ["greek", "EL"],
            ["hebrew", "HE"],
            ["arabic", "AR"],
            ["vietnamese", "VI"],
            ["thai", "TH"],
            ["hindi", "HI"],
            ["esperanto", "EO"],
            ["colemak", "CM"],
            ["dvorak", "DV"]
        ];
        for (let i = 0; i < map.length; i++) {
            if (low.indexOf(map[i][0]) !== -1) return map[i][1];
        }
        return s.replace(/[^A-Za-z0-9]/g, "").slice(0, 2).toUpperCase() || s.slice(0, 2).toUpperCase();
    }

    readonly property string focusedOutput: {
        const fws = (workspaces || []).find(ws => ws.focused);
        if (fws && fws.output) return fws.output;
        const fw = (windows || []).find(w => w.focused || w.active);
        if (fw && fw.output) return fw.output;
        const aws = (workspaces || []).find(ws => ws.active);
        if (aws && aws.output) return aws.output;
        return "";
    }

    function isFocusedOutput(screen) {
        if (!screen || !focusedOutput) return true;
        return screen.name === focusedOutput;
    }

    // Pin the output where an overlay is activated so moving the cursor across
    // monitors never drags open panels to another screen.
    Connections {
        target: ShellState
        function onActiveOverlayChanged() {
            if (!ShellState.activeOverlay) {
                ShellState.activeOverlayOutput = "";
            } else if (!ShellState.activeOverlayOutput) {
                ShellState.activeOverlayOutput = root.focusedOutput;
            }
        }
    }

    function isOverlayOutput(screen) {
        if (!screen) return true;
        const target = ShellState.activeOverlayOutput || focusedOutput;
        if (!target) return true;
        return screen.name === target;
    }

    function workspacesForOutput(outputName) {
        return workspaces.filter(ws => !outputName || ws.output === outputName);
    }

    function windowsInWorkspace(wsId) {
        return windows
            .filter(w => w.workspace === wsId && !w.scratchpad)
            .sort((a, b) => {
                const colA = (a.column !== undefined && a.column >= 0) ? a.column : 999;
                const colB = (b.column !== undefined && b.column >= 0) ? b.column : 999;
                if (colA !== colB) return colA - colB;
                const rowA = (a.row !== undefined && a.row >= 0) ? a.row : 999;
                const rowB = (b.row !== undefined && b.row >= 0) ? b.row : 999;
                if (rowA !== rowB) return rowA - rowB;
                return String(a.id).localeCompare(String(b.id));
            });
    }

    function scratchpadWindows(name) {
        return windows.filter(w => w.scratchpad && (!name || w.scratchpad === name));
    }

    function hasMaximizedOnOutput(outputName) {
        return windows.some(w =>
            w.visible &&
            (!outputName || w.output === outputName) &&
            (w.maximized || w.maximized_to_edges || w.fullscreen)
        );
    }

    function hasFullscreenOnOutput(outputName) {
        return windows.some(w =>
            w.visible &&
            (w.active || w.focused) &&
            (!outputName || w.output === outputName) &&
            Boolean(w.fullscreen)
        );
    }

    function _resolveIconName(name) {
        if (!name) return "";
        const s = String(name).trim();
        if (!s) return "";
        if (s.startsWith("/")) return "file://" + s;
        if (s.startsWith("file://") || s.startsWith("image://")) return s;
        return Quickshell.iconPath(s, false) || "";
    }

    function iconForAppId(appId) {
        const fallback = _resolveIconName("application-x-executable")
            || _resolveIconName("system-run")
            || _resolveIconName("application-default-icon")
            || _resolveIconName("exec")
            || "";
        if (!appId) return fallback;

        const overrides = {
            "com.discord.libdiscord": "discord",
            "com.mitchellh.ghostty": "com.mitchellh.ghostty",
            "helium": "helium-browser",
            "dev.zed.Zed": "zed",
            "md.obsidian.Obsidian": "obsidian",
            "spotify": "spotify-launcher",
            "slick": "slack",
            "reaper": "cockos-reaper",
            "sunbird": "thunderbird"
        };

        const raw = String(appId).trim();
        const low = raw.toLowerCase();

        const ov = overrides[raw] || overrides[low];
        if (ov) {
            const p = _resolveIconName(ov);
            if (p) return p;
        }

        const entry = DesktopEntries.heuristicLookup(raw) || DesktopEntries.heuristicLookup(low);
        if (entry && entry.icon) {
            const p = _resolveIconName(entry.icon);
            if (p) return p;
        }

        const base = raw.indexOf(".") !== -1 ? raw.split(".").pop() : "";
        const candidates = [raw, low, base, base.toLowerCase()];
        for (let i = 0; i < candidates.length; i++) {
            const p = _resolveIconName(candidates[i]);
            if (p) return p;
        }

        return fallback;
    }

    function launchAppId(appId) {
        if (appId === "com.discord.libdiscord") {
            toggleScratchpad("discord");
            return;
        }
        const existing = windows.find(w => w.app_id === appId);
        if (existing) {
            focusWindow(existing.id);
            return;
        }
        const entry = DesktopEntries.heuristicLookup(appId);
        if (entry) {
            ShellState.launchDesktopEntry(entry);
        } else {
            ShellState.execApp(["sh", "-c", appId]);
        }
    }
}
