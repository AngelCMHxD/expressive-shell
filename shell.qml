//@ pragma UseQApplication
import QtQuick
import Quickshell
import Quickshell.Io
import "theme"
import "services"
import "components"

ShellRoot {
    id: root

    property bool _restarting: false
    property string _qtIconTheme: ""
    property bool _qtIconThemeInit: false
    property string _gtkIconTheme: ""
    property bool _gtkIconThemeInit: false

    function _parseIniKey(content, key) {
        const re = new RegExp("^\\s*" + key + "\\s*=\\s*(.+?)\\s*$", "m");
        const m = String(content || "").match(re);
        return m ? m[1].trim() : "";
    }

    function restartShell() {
        if (root._restarting) return;
        root._restarting = true;
        Quickshell.execDetached([
            "sh", "-c",
            "sleep 0.15; " +
            "pkill -x qs 2>/dev/null || true; " +
            "pkill -x quickshell 2>/dev/null || true; " +
            "for _ in 1 2 3 4 5 6 7 8 9 10; do " +
            "  pgrep -x qs >/dev/null 2>&1 || pgrep -x quickshell >/dev/null 2>&1 || break; " +
            "  sleep 0.1; " +
            "done; " +
            "exec qs"
        ]);
        Qt.quit();
    }

    Timer {
        id: iconRestartTimer
        interval: 300
        repeat: false
        onTriggered: root.restartShell()
    }

    Connections {
        target: ShellState
        function onRestartRequested() {
            root.restartShell();
        }
    }

    FileView {
        id: qt6ctWatch
        path: Quickshell.env("HOME") + "/.config/qt6ct/qt6ct.conf"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const theme = root._parseIniKey(text(), "icon_theme");
            if (!root._qtIconThemeInit) {
                root._qtIconTheme = theme;
                root._qtIconThemeInit = true;
            } else if (theme !== root._qtIconTheme) {
                root._qtIconTheme = theme;
                iconRestartTimer.restart();
            }
        }
    }

    FileView {
        id: gtk3Watch
        path: Quickshell.env("HOME") + "/.config/gtk-3.0/settings.ini"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const theme = root._parseIniKey(text(), "gtk-icon-theme-name");
            if (!root._gtkIconThemeInit) {
                root._gtkIconTheme = theme;
                root._gtkIconThemeInit = true;
            } else if (theme !== root._gtkIconTheme) {
                root._gtkIconTheme = theme;
                iconRestartTimer.restart();
            }
        }
    }

    // Instantiate background update checker (ntfy.sh SSE + startup check)
    readonly property var _updateChecker: UpdateChecker
    readonly property var _bangs: Bangs

    // Native Wayland session lock (automatically spans all monitors)
    LockScreen {}

    // Native Polkit authentication agent (toggleable in Shell settings)
    Loader {
        active: ShellState.polkitEnabled
        sourceComponent: PolkitOverlay {}
    }

    // Spawn shell surfaces per connected monitor
    Variants {
        model: Quickshell.screens

        delegate: Scope {
            id: screenScope
            required property var modelData

            WallpaperLayer {
                modelData: screenScope.modelData
            }

            TopBar {
                modelData: screenScope.modelData
            }

            BottomDock {
                modelData: screenScope.modelData
            }

            EmojiPickerPopup {
                modelData: screenScope.modelData
            }

            DesktopWidget {
                modelData: screenScope.modelData
            }

            DesktopIconsLayer {
                modelData: screenScope.modelData
            }

            QuickSettingsShade {
                modelData: screenScope.modelData
            }

            CalendarShade {
                modelData: screenScope.modelData
            }

            NotificationsShade {
                modelData: screenScope.modelData
            }

            KeyboardShade {
                modelData: screenScope.modelData
            }

            MediaShade {
                modelData: screenScope.modelData
            }

            NotificationToasts {
                modelData: screenScope.modelData
            }

            OsdPopup {
                modelData: screenScope.modelData
            }

            LauncherPopup {
                modelData: screenScope.modelData
            }

            ClipboardPopup {
                modelData: screenScope.modelData
            }

            WallpaperPicker {
                modelData: screenScope.modelData
            }

            SessionOverlay {
                modelData: screenScope.modelData
            }

            ScreenshotOverlay {
                modelData: screenScope.modelData
            }

            ColorPickerOverlay {
                modelData: screenScope.modelData
            }

            UmbrielSettingsPopup {
                modelData: screenScope.modelData
            }

            AppContextMenu {
                modelData: screenScope.modelData
            }

            TrayContextMenu {
                modelData: screenScope.modelData
            }
        }
    }

    // IPC hooks: `qs ipc call shell <fn> [arg]`
    IpcHandler {
        target: "shell"

        function help(): string {
            return [
                "qs ipc call shell <command> [arg]",
                "",
                "Commands:",
                "  help                         Show this help message",
                "  lock                         Lock the session",
                "  toggle <target>              Toggle an overlay or setting:",
                "                                 launcher, clipboard, emoji, wallpapers, quicksettings,",
                "                                 notifications, calendar, keyboard, media,",
                "                                 session, screenshot, colorpicker, sysmon, umbriel, theme, widgets, awww",
                "  nextWallpaper                Switch to the next random wallpaper",
                "  cycleDock                    Cycle dock mode (always -> popup -> off)",
                "  setDock <always|popup|off>   Set dock mode explicitly",
                "  testNotification             Send a test notification toast",
                "  pushMockNotification <json>  Push a custom JSON notification",
                "  checkUpdates                 Check for Expressive Shell updates now",
                "  updateShell                  Pull latest Expressive Shell and restart",
                "  testUpdate                   Simulate an available update locally",
                "  restart                      Restart the shell to refresh icons/theme"
            ].join("\n");
        }

        function checkUpdates(): string {
            UpdateChecker.requestCheck(true);
            return "checking";
        }

        function updateShell(): string {
            UpdateChecker.applyUpdate();
            return "updating";
        }

        function testUpdate(): string {
            UpdateChecker.simulateUpdate();
            return "simulated";
        }

        function restart(): string {
            iconRestartTimer.restart();
            return "restarting";
        }

        function lock(): string {
            ShellState.lock();
            return "locked";
        }

        function toggle(name: string): string {
            const key = String(name || "").toLowerCase().trim();
            if (key === "help" || key === "") {
                return help();
            }
            if (key === "screenshot" || key === "colorpicker") {
                if (!ShellState.hasGrim) {
                    Notifications.pushMock(JSON.stringify({
                        appName: key === "colorpicker" ? "Color Picker" : "Screenshot",
                        appIcon: key === "colorpicker" ? "color-picker" : "applets-screenshooter",
                        summary: (key === "colorpicker" ? "Color Picker" : "Screenshot") + " unavailable",
                        body: "Install `grim` & `wl-clipboard` to use this tool."
                    }));
                    return "missing_grim";
                }
                ShellState.toggleOverlay(key);
                return ShellState.activeOverlay;
            }
            if (key === "theme") {
                ShellState.darkMode = !ShellState.darkMode;
                return ShellState.darkMode ? "dark" : "light";
            }
            if (key === "widgets") {
                ShellState.desktopWidgetsVisible = !ShellState.desktopWidgetsVisible;
                return String(ShellState.desktopWidgetsVisible);
            }
            if (key === "icons" || key === "desktopicons") {
                ShellState.desktopIconsVisible = !ShellState.desktopIconsVisible;
                return String(ShellState.desktopIconsVisible);
            }
            if (key === "awww") {
                Wallpaper.toggleAwww();
                return String(Wallpaper.useAwww);
            }
            if (key === "sysmon" || key === "system") {
                if (ShellState.activeOverlay !== "quicksettings") {
                    ShellState.qsInitialPage = "sysmon";
                }
                ShellState.toggleOverlay("quicksettings");
                return ShellState.activeOverlay;
            }
            if (key === "launcher" || key === "clipboard" || key === "emoji" || key === "wallpapers"
                || key === "quicksettings" || key === "notifications"
                || key === "calendar" || key === "keyboard"
                || key === "media" || key === "session" || key === "umbriel") {
                ShellState.toggleOverlay(key);
                return ShellState.activeOverlay;
            }
            return "unknown:" + key;
        }

        function nextWallpaper(): string {
            Wallpaper.randomNext();
            return Wallpaper.currentWallpaper;
        }

        function cycleDock(): string {
            ShellState.cycleDockMode();
            return ShellState.dockMode;
        }

        function setDock(mode: string): string {
            if (mode === "always" || mode === "popup" || mode === "off") {
                ShellState.dockMode = mode;
            }
            return ShellState.dockMode;
        }

        function testNotification(): string {
            Notifications.pushTest("Hello from Quickshell", "M3 Expressive pop-in notifications are live!");
            return "sent";
        }

        function pushMockNotification(payloadJson: string): string {
            Notifications.pushMock(payloadJson);
            return "ok";
        }
    }
}
