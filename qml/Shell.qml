import QtQuick
import "theme"
import "components"

QtObject {
    id: shellRoot

    property string activeOverlay: ""

    function isTopShadeName(name) {
        return name === "calendar"
            || name === "media"
            || name === "keyboard"
            || name === "notifications"
            || name === "qs"
            || String(name || "").startsWith("plugin:");
    }

    function isBottomOverlayName(name) {
        return name === "launcher"
            || name === "wallpapers"
            || name === "session";
    }

    readonly property bool isTopShade: isTopShadeName(activeOverlay)
    readonly property bool isBottomOverlay: isBottomOverlayName(activeOverlay)

    // Lazy dynamic instances — compiled & created on first use, destroyed on close + Core.trimHeap().
    property var _compCache: ({})

    function loadComp(relPath) {
        if (_compCache[relPath]) return _compCache[relPath];
        const comp = Qt.createComponent(relPath, Component.PreferSynchronous, shellRoot);
        if (comp.status === Component.Ready) {
            _compCache[relPath] = comp;
            return comp;
        }
        console.warn("Shell.qml: failed to load", relPath, comp.errorString());
        return null;
    }

    function createLazy(relPath, props) {
        const comp = loadComp(relPath);
        if (!comp) return null;
        return comp.createObject(shellRoot, props || {});
    }

    property var shadeWin: null
    property var pluginPopupSpec: null
    property var barTipWin: null
    property var bottomWin: null
    property var settingsWin: null
    property var captureWin: null
    property var recPillWin: null
    property var polkitWin: null
    property var clipWin: null
    property var emojiWin: null
    property var lockWin: null
    property var osdWin: null
    property var toastWin: null
    property var menuWin: null

    function openCapture(mode) {
        closeOverlay();
        if (menuWin) menuWin.closeMenu();
        if (captureWin) {
            const old = captureWin;
            captureWin = null;
            old.destroy();
        }
        const obj = createLazy("components/CaptureOverlay.qml", { mode: mode || "screenshot" });
        if (obj) {
            obj.closedDone.connect(() => {
                if (shellRoot.captureWin === obj) shellRoot.captureWin = null;
                obj.destroy();
                Core.trimHeap();
            });
            captureWin = obj;
        }
    }

    function openSettings(tab) {
        closeOverlay();
        if (menuWin) menuWin.closeMenu();
        let t = (tab && tab.length > 0) ? String(tab) : "general";
        const low = t.toLowerCase();
        if (low === "bardock" || low === "bar" || low === "topbar") t = "bar";
        else if (low === "dock" || low === "taskbar") t = "dock";
        else if (low === "nightlight" || low === "night") t = "nightLight";
        else if (low === "screenshot" || low === "screenshots") t = "screenshots";
        else if (low === "template" || low === "templates") t = "templates";
        if (!settingsWin) {
            const obj = createLazy("components/SettingsWindow.qml", { activeTab: t });
            if (obj) {
                obj.requestOpenOverlay.connect(name => shellRoot.openOverlay(name));
                obj.requestOpenQsPage.connect(page => shellRoot.openQsPage(page));
                obj.requestCapture.connect(mode => shellRoot.openCapture(mode));
                obj.closedDone.connect(() => {
                    if (shellRoot.settingsWin === obj) shellRoot.settingsWin = null;
                    obj.destroy();
                    Core.trimHeap();
                });
                settingsWin = obj;
            }
        } else {
            settingsWin.selectTab(t);
            settingsWin.raise();
            settingsWin.requestActivate();
        }
    }

    function toggleSettings(tab) {
        if (settingsWin) {
            const obj = settingsWin;
            settingsWin = null;
            obj.destroy();
            Core.trimHeap();
        } else {
            openSettings(tab);
        }
    }

    // OSD startup arming (suppresses initial PipeWire / Backlight state burst at boot)
    property bool osdArmed: false
    property real lastVolume: -1
    property bool lastMuted: false
    property bool lastMicMuted: false
    property real lastBrightness: -1

    function toggleOverlay(name) {
        if (menuWin) menuWin.closeMenu();
        activeOverlay = (activeOverlay === name) ? "" : name;
    }

    function showBarTooltip(text, anchorX, fromBottom, barH) {
        if (!text || String(text).trim().length === 0) {
            hideBarTooltip(true);
            return;
        }
        if (activeOverlay.length > 0) return;
        if (!barTipWin) {
            const obj = createLazy("components/ShellToolTip.qml", {});
            if (obj) {
                obj.hiddenDone.connect(() => {
                    if (shellRoot.barTipWin === obj) shellRoot.barTipWin = null;
                    obj.destroy();
                    Core.trimHeap();
                });
                barTipWin = obj;
            }
        }
        if (barTipWin) {
            barTipWin.show(text, anchorX, fromBottom, barH);
        }
    }

    function hideBarTooltip(immediate) {
        if (barTipWin) {
            barTipWin.hide(Boolean(immediate));
        }
    }

    function openOverlay(name) {
        if (menuWin) menuWin.closeMenu();
        activeOverlay = name;
    }

    function openPluginPopup(slotRef, popupUrl, api, anchorX, reloadSeq) {
        if (menuWin) menuWin.closeMenu();
        const spec = {
            slotRef: slotRef,
            popupUrl: popupUrl,
            api: api,
            anchorX: anchorX,
            reloadSeq: reloadSeq
        };
        pluginPopupSpec = spec;
        if (shadeWin) {
            shadeWin.pluginPopupSpec = spec;
        }
        activeOverlay = slotRef;
    }

    function togglePluginPopup(slotRef, popupUrl, api, anchorX, reloadSeq) {
        if (activeOverlay === slotRef) {
            closeOverlay();
        } else {
            openPluginPopup(slotRef, popupUrl, api, anchorX, reloadSeq);
        }
    }

    // Open Quick Settings directly on a subpage (`wifi`, `bluetooth`, `audio`, `sysmon`, ...)
    function openQsPage(page) {
        if (menuWin) menuWin.closeMenu();
        if (shadeWin) {
            shadeWin.qsInitialPage = "";
            shadeWin.qsInitialPage = page;
        }
        if (activeOverlay !== "qs") {
            activeOverlay = "qs";
            if (shadeWin) {
                shadeWin.qsInitialPage = "";
                shadeWin.qsInitialPage = page;
            }
        }
    }

    function closeOverlay() {
        activeOverlay = "";
    }

    onActiveOverlayChanged: {
        if (activeOverlay.length > 0) {
            hideBarTooltip(true);
        }
        if (isTopShadeName(activeOverlay)) {
            if (!shadeWin) {
                const obj = createLazy("components/TopMorphShade.qml", {
                    activeShade: activeOverlay,
                    pluginPopupSpec: shellRoot.pluginPopupSpec
                });
                if (obj) {
                    obj.requestClose.connect(() => shellRoot.closeOverlay());
                    obj.requestOpenOverlay.connect(name => shellRoot.openOverlay(name));
                    obj.requestOpenSettings.connect(tab => shellRoot.openSettings(tab));
                    obj.closedDone.connect(() => {
                        if (shellRoot.shadeWin === obj) shellRoot.shadeWin = null;
                        if (shellRoot.activeOverlay === "") shellRoot.pluginPopupSpec = null;
                        obj.destroy();
                        Core.trimHeap();
                    });
                    shadeWin = obj;
                }
            } else {
                shadeWin.pluginPopupSpec = shellRoot.pluginPopupSpec;
                shadeWin.activeShade = activeOverlay;
            }
        } else if (shadeWin) {
            shadeWin.activeShade = "";
        }

        if (isBottomOverlayName(activeOverlay)) {
            if (!bottomWin) {
                const obj = createLazy("components/BottomMorphShade.qml", { activeOverlay: activeOverlay });
                if (obj) {
                    obj.requestClose.connect(() => shellRoot.closeOverlay());
                    obj.requestOpenOverlay.connect(name => shellRoot.openOverlay(name));
                    obj.requestOpenSettings.connect(tab => shellRoot.openSettings(tab));
                    obj.requestCapture.connect(mode => shellRoot.openCapture(mode));
                    obj.requestAppMenu.connect((appId, pinned, wins, anchorX) => shellRoot.openDockAppMenu(appId, pinned, wins, anchorX));
                    obj.closedDone.connect(() => {
                        if (shellRoot.bottomWin === obj) shellRoot.bottomWin = null;
                        obj.destroy();
                        Core.trimHeap();
                    });
                    bottomWin = obj;
                }
            } else {
                bottomWin.activeOverlay = activeOverlay;
            }
        } else if (bottomWin) {
            bottomWin.activeOverlay = "";
        }
    }

    function triggerOsd(iconName, val, muted, label) {
        if (!osdArmed) return;
        if (activeOverlay === "qs") return; // Don't double-flash OSD while dragging QS sliders
        if (!osdWin) {
            const obj = createLazy("components/OsdPopup.qml", {
                osdIconName: iconName,
                osdValue: Math.max(0, Math.min(1, val)),
                osdIsMuted: muted,
                osdLabel: label || (Math.round(Math.max(0, Math.min(1, val)) * 100) + "%"),
                active: true
            });
            if (obj) {
                obj.closedDone.connect(() => {
                    if (shellRoot.osdWin === obj) shellRoot.osdWin = null;
                    obj.destroy();
                    Core.trimHeap();
                });
                osdWin = obj;
            }
        } else {
            osdWin.show(iconName, val, muted, label);
        }
    }

    function showContextMenu(opts) {
        closeOverlay();
        if (!menuWin) {
            const obj = createLazy("components/ContextMenu.qml", {
                rootItems: opts.items || [],
                anchorX: opts.x || 0,
                anchorY: opts.y || 0,
                pointMode: Boolean(opts.point),
                fromBottom: (opts.fromBottom !== undefined) ? opts.fromBottom : Core.sideBySide,
                menuKind: opts.kind || "tray",
                trayService: opts.service || "",
                trayMenuPath: opts.menuPath || "",
                active: true
            });
            if (obj) {
                obj.requestClose.connect(() => obj.closeMenu());
                obj.itemTriggered.connect(entry => {
                    if (!entry) return;
                    if (entry.id === "launch") {
                        Core.dispatch("launcher.launch", { appId: entry.appId });
                    } else if (entry.id === "pin") {
                        Core.dispatch("dock.pinAppAt", { appId: entry.appId });
                    } else if (entry.id === "unpin") {
                        Core.dispatch("dock.unpinApp", { appId: entry.appId });
                    } else if (entry.id === "closeAll" && entry.winIds && entry.winIds.length > 0) {
                        for (let i = 0; i < entry.winIds.length; i++) {
                            Core.dispatch("umbriel.closeWindow", { id: entry.winIds[i] });
                        }
                    } else if (entry.id === "widgetsEdit") {
                        shellRoot.desktopWidgets.startEditing();
                    } else if (entry.id === "widgetsToggle") {
                        const cur = Boolean(Core.config && Core.config.desktopWidgetsVisible);
                        Core.dispatch("config.set", { desktopWidgetsVisible: !cur });
                    } else if (entry.id === "wallpapers") {
                        shellRoot.openOverlay("wallpapers");
                    } else if (entry.id === "settings") {
                        shellRoot.openSettings("general");
                    }
                });
                obj.closedDone.connect(() => {
                    if (shellRoot.menuWin === obj) shellRoot.menuWin = null;
                    obj.destroy();
                    Core.trimHeap();
                });
                menuWin = obj;
            }
        } else {
            menuWin.openMenu(opts);
        }
    }

    // Desktop right-click menu (pointer-anchored)
    function openDesktopMenu(x, y) {
        const widgets = (Core.config && Core.config.desktopWidgets) ? Core.config.desktopWidgets : [];
        const visible = Boolean(Core.config && Core.config.desktopWidgetsVisible);
        const items = [
            { id: "widgetsEdit", label: "Edit desktop widgets", glyph: "󰏫" }
        ];
        if (widgets.length > 0) {
            items.push({
                id: "widgetsToggle",
                label: visible ? "Hide desktop widgets" : "Show desktop widgets",
                glyph: visible ? "󰈉" : "󰈈"
            });
        }
        items.push({ isSeparator: true });
        items.push({ id: "wallpapers", label: "Change wallpaper", glyph: "󰸉" });
        items.push({ id: "settings", label: "Settings", glyph: "󰒓" });
        showContextMenu({ kind: "custom", point: true, x: x, y: y, items: items });
    }

    function openDockAppMenu(appId, pinned, wins, anchorX) {
        const items = [
            { id: "launch", label: "New Window", glyph: "󰏌", appId: appId }
        ];
        if (pinned) {
            items.push({ id: "unpin", label: "Unpin from taskbar", glyph: "󰐄", appId: appId });
        } else {
            items.push({ id: "pin", label: "Pin to taskbar", glyph: "󰐃", appId: appId });
        }
        if (wins && wins.length > 0) {
            items.push({ isSeparator: true });
            const closeLabel = wins.length > 1 ? ("Close all (" + wins.length + ")") : "Close window";
            const winIds = [];
            for (let i = 0; i < wins.length; i++) winIds.push(wins[i].id);
            items.push({ id: "closeAll", label: closeLabel, glyph: "󰅖", danger: true, winIds: winIds });
        }
        showContextMenu({
            kind: "custom",
            x: anchorX,
            fromBottom: true,
            items: items
        });
    }

    // ── Always-Alive Chrome: Static WallpaperLayer (standalone), TopBar + BottomDock, then deferred DesktopWidgets ──
    property WallpaperLayer wallpaperLayer: WallpaperLayer {}

    property TopBar topBar: TopBar {
        activeOverlay: shellRoot.activeOverlay
        onToggleOverlay: name => shellRoot.toggleOverlay(name)
        onCloseOverlay: shellRoot.closeOverlay()
        onOpenPluginPopup: (slotRef, popupUrl, api, anchorX, reloadSeq) => shellRoot.openPluginPopup(slotRef, popupUrl, api, anchorX, reloadSeq)
        onTogglePluginPopup: (slotRef, popupUrl, api, anchorX, reloadSeq) => shellRoot.togglePluginPopup(slotRef, popupUrl, api, anchorX, reloadSeq)
        onTooltipRequested: (text, anchorX, fromBottom, barH) => shellRoot.showBarTooltip(text, anchorX, fromBottom, barH)
        onTooltipDismissed: immediate => shellRoot.hideBarTooltip(immediate)
    }

    property BottomDock bottomDock: BottomDock {
        bottomOverlayOpen: shellRoot.activeOverlay === "launcher"
            || shellRoot.activeOverlay === "wallpapers"
            || shellRoot.activeOverlay === "session"
        suppressHover: Core.sideBySide && shellRoot.isTopShade
        onToggleLauncher: shellRoot.toggleOverlay("launcher")
        onRequestAppMenu: (appId, pinned, wins, anchorX) => shellRoot.openDockAppMenu(appId, pinned, wins, anchorX)
    }

    property DesktopWidgets desktopWidgets: DesktopWidgets {
        onDesktopMenuRequested: (x, y) => shellRoot.openDesktopMenu(x, y)
    }

    function openClipboard() {
        closeOverlay();
        if (menuWin) menuWin.closeMenu();
        if (clipWin) {
            clipWin.closeAnimated();
            return;
        }
        const obj = createLazy("components/ClipboardPopup.qml", {});
        if (obj) {
            obj.closedDone.connect(() => {
                if (shellRoot.clipWin === obj) shellRoot.clipWin = null;
                obj.destroy();
                Core.trimHeap();
            });
            clipWin = obj;
        }
    }

    function openEmoji() {
        closeOverlay();
        if (menuWin) menuWin.closeMenu();
        if (emojiWin) {
            emojiWin.closeAnimated();
            return;
        }
        const obj = createLazy("components/EmojiPickerPopup.qml", {});
        if (obj) {
            obj.closedDone.connect(() => {
                if (shellRoot.emojiWin === obj) shellRoot.emojiWin = null;
                obj.destroy();
                Core.trimHeap();
            });
            emojiWin = obj;
        }
    }

    // Preload only LockScreen + wallpaper pixmap asynchronously after startup settles so locking/suspend stays instant.
    property bool _lockWarmed: false
    property string _warmWallPath: (Core.wallpaper && Core.wallpaper.current) ? String(Core.wallpaper.current) : ""
    property Image _lockWallCache: Image {
        visible: false
        width: 1
        height: 1
        asynchronous: true
        cache: true
        fillMode: Image.PreserveAspectCrop
        source: (shellRoot._lockWarmed && shellRoot._warmWallPath.length > 0)
            ? ("file://" + shellRoot._warmWallPath)
            : ""
        sourceSize: Qt.size(Math.max(1, Screen.width), Math.max(1, Screen.height))
    }

    property Timer lockPreloadTimer: Timer {
        interval: 900
        running: true
        repeat: false
        onTriggered: {
            shellRoot._lockWarmed = true;
            const path = "components/LockScreen.qml";
            if (shellRoot._compCache[path]) return;
            const comp = Qt.createComponent(Qt.resolvedUrl(path), Component.PreferSynchronous);
            if (comp.status === Component.Ready) {
                shellRoot._compCache[path] = comp;
            }
        }
    }

    // ── OSD Arming Timer ──
    property Timer osdArmTimer: Timer {
        interval: 2200
        running: true
        repeat: false
        onTriggered: {
            if (Core.audio) {
                shellRoot.lastVolume = Number(Core.audio.volume || 0);
                shellRoot.lastMuted = Boolean(Core.audio.muted);
                shellRoot.lastMicMuted = Boolean(Core.audio.micMuted);
            }
            if (Core.backlight) {
                shellRoot.lastBrightness = Number(Core.backlight.brightness || 1);
            }
            shellRoot.osdArmed = true;
        }
    }

    // ── Core Signal Connections ──
    property Connections coreConn: Connections {
        target: Core

        function onAudioChanged() {
            if (!Core.audio) return;
            const vol = Number(Core.audio.volume || 0);
            const muted = Boolean(Core.audio.muted);
            const micMuted = Boolean(Core.audio.micMuted);

            if (!shellRoot.osdArmed) {
                shellRoot.lastVolume = vol;
                shellRoot.lastMuted = muted;
                shellRoot.lastMicMuted = micMuted;
                return;
            }
            if (muted !== shellRoot.lastMuted) {
                shellRoot.lastMuted = muted;
                shellRoot.lastVolume = vol;
                shellRoot.triggerOsd("volume", vol, muted, muted ? "Muted" : "");
            } else if (Math.abs(vol - shellRoot.lastVolume) >= 0.008) {
                shellRoot.lastVolume = vol;
                shellRoot.triggerOsd("volume", vol, muted, "");
            } else if (micMuted !== shellRoot.lastMicMuted) {
                shellRoot.lastMicMuted = micMuted;
                shellRoot.triggerOsd("mic", micMuted ? 0 : 1, micMuted, micMuted ? "Mic off" : "Mic on");
            }
        }

        function onBacklightChanged() {
            if (!Core.backlight || !Core.backlight.available) return;
            const br = Number(Core.backlight.brightness || 0);
            if (!shellRoot.osdArmed) {
                shellRoot.lastBrightness = br;
                return;
            }
            if (Math.abs(br - shellRoot.lastBrightness) >= 0.015) {
                shellRoot.lastBrightness = br;
                shellRoot.triggerOsd("brightness", br, false, "");
            }
        }

        function onToastEvent(ev) {
            if (!ev) return;
            if (ev.kind === "added" && ev.entry) {
                const isDnd = Boolean(Core.notifications && Core.notifications.dnd);
                if (isDnd || shellRoot.activeOverlay === "notifications") return;
                if (!shellRoot.toastWin) {
                    const obj = shellRoot.createLazy("components/NotificationToasts.qml", {
                        suppressed: Qt.binding(() => shellRoot.activeOverlay === "notifications")
                    });
                    if (obj) {
                        obj.emptyDone.connect(() => {
                            if (shellRoot.toastWin === obj) shellRoot.toastWin = null;
                            obj.destroy();
                            Core.trimHeap();
                        });
                        shellRoot.toastWin = obj;
                    }
                }
                if (shellRoot.toastWin) {
                    shellRoot.toastWin.pushEntry(ev.entry);
                }
            } else if (ev.kind === "closed" && shellRoot.toastWin) {
                shellRoot.toastWin.markClosing(ev.id);
            }
        }

        function onTrayMenuReady(menu) {
            if (!menu) return;
            shellRoot.showContextMenu({
                kind: "tray",
                service: menu.service || "",
                menuPath: menu.menuPath || "",
                x: menu.x || 0,
                fromBottom: Core.sideBySide,
                items: menu.items || []
            });
        }

        function onRecordingChanged() {
            const active = Boolean(Core.recording && Core.recording.active);
            if (active && !shellRoot.recPillWin) {
                shellRoot.recPillWin = shellRoot.createLazy("components/RecordingPill.qml", {});
            } else if (!active && shellRoot.recPillWin) {
                const old = shellRoot.recPillWin;
                shellRoot.recPillWin = null;
                old.destroy();
                Core.trimHeap();
            }
        }

        function onPolkitChanged() {
            const active = Boolean(Core.polkit && Core.polkit.active);
            if (active && !shellRoot.polkitWin) {
                const obj = shellRoot.createLazy("components/PolkitOverlay.qml", {});
                if (obj) {
                    obj.closedDone.connect(() => {
                        if (shellRoot.polkitWin === obj) shellRoot.polkitWin = null;
                        obj.destroy();
                        Core.trimHeap();
                    });
                    shellRoot.polkitWin = obj;
                }
            }
        }

        function onLockStateChanged() {
            const locked = Boolean(Core.lockState && Core.lockState.locked);
            if (locked && !shellRoot.lockWin) {
                shellRoot.closeOverlay();
                if (shellRoot.menuWin) shellRoot.menuWin.closeMenu();
                const obj = shellRoot.createLazy("components/LockScreen.qml", {});
                if (obj) {
                    obj.unlockedDone.connect(() => {
                        if (shellRoot.lockWin === obj) shellRoot.lockWin = null;
                        obj.destroy();
                        Core.trimHeap();
                    });
                    shellRoot.lockWin = obj;
                }
            }
        }

        function onIpcCommand(cmd) {
            if (cmd === "close") {
                shellRoot.closeOverlay();
                if (shellRoot.menuWin) shellRoot.menuWin.closeMenu();
                if (shellRoot.captureWin) shellRoot.captureWin.closeClean();
            } else if (cmd === "screenshot" || cmd === "toggle screenshot") {
                shellRoot.openCapture("screenshot");
            } else if (cmd === "record" || cmd === "toggle record") {
                if (Core.recording && Core.recording.active) Core.dispatch("capture.stopRecord", {});
                else shellRoot.openCapture("record");
            } else if (cmd === "stop-record") {
                Core.dispatch("capture.stopRecord", {});
            } else if (cmd === "colorpicker" || cmd === "toggle colorpicker" || cmd === "color") {
                shellRoot.openCapture("colorpicker");
            } else if (cmd === "test-polkit" || cmd === "polkit-test") {
                Core.dispatch("polkit.test", {});
            } else if (cmd === "clipboard" || cmd === "toggle clipboard") {
                shellRoot.openClipboard();
            } else if (cmd === "emoji" || cmd === "toggle emoji") {
                shellRoot.openEmoji();
            } else if (cmd === "lock") {
                Core.dispatch("session.lock", {});
            } else if (cmd === "toggle launcher" || cmd === "launcher") {
                shellRoot.toggleOverlay("launcher");
            } else if (cmd === "toggle wallpapers" || cmd === "wallpapers") {
                shellRoot.toggleOverlay("wallpapers");
            } else if (cmd === "toggle session" || cmd === "session") {
                shellRoot.toggleOverlay("session");
            } else if (cmd === "toggle settings" || cmd === "settings") {
                shellRoot.toggleSettings("general");
            } else if (cmd.startsWith("settings ")) {
                shellRoot.openSettings(cmd.slice("settings ".length).trim());
            } else if (cmd.startsWith("qs ")) {
                shellRoot.openQsPage(cmd.slice(3).trim());
            } else if (cmd === "toggle qs" || cmd === "toggle quicksettings") {
                shellRoot.toggleOverlay("qs");
            } else if (cmd === "toggle calendar") {
                shellRoot.toggleOverlay("calendar");
            } else if (cmd === "toggle media") {
                shellRoot.toggleOverlay("media");
            } else if (cmd === "toggle keyboard") {
                shellRoot.toggleOverlay("keyboard");
            } else if (cmd === "toggle notifications" || cmd === "toggle notifs") {
                shellRoot.toggleOverlay("notifications");
            } else if (cmd === "toggle dock" || cmd === "dock") {
                const cur = (Core.config && Core.config.dockMode) ? Core.config.dockMode : "popup";
                const next = cur === "popup" ? "always" : (cur === "always" ? "off" : "popup");
                Core.dispatch("dock.setMode", { mode: next });
            } else if (cmd.startsWith("dock-mode ")) {
                const mode = cmd.slice("dock-mode ".length).trim();
                Core.dispatch("dock.setMode", { mode: mode });
            } else if (cmd === "widgets" || cmd === "widgets-toggle" || cmd === "toggle widgets") {
                const cur = Boolean(Core.config && Core.config.desktopWidgetsVisible);
                Core.dispatch("config.set", { desktopWidgetsVisible: !cur });
            } else if (cmd === "widgets-edit") {
                shellRoot.closeOverlay();
                shellRoot.desktopWidgets.startEditing();
            }
        }
    }
}
