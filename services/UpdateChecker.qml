pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../theme"

Singleton {
    id: root

    readonly property string repoDir: Quickshell.env("HOME") + "/.config/quickshell"
    readonly property string ntfyTopic: "expressive-shell-updates-angelcmhxd"
    readonly property int cooldownMs: 60000

    property bool updateAvailable: false
    property int commitsBehind: 0
    property string latestSha: ""
    property string latestSubject: ""
    property bool checking: false
    property bool updating: false

    property double _lastFetchMs: 0
    property string _lastNotifiedSha: ""
    property bool _pendingCheck: false

    function _schedulePendingCheck() {
        root._pendingCheck = true;
        if (!cooldownTimer.running) {
            const remaining = root.cooldownMs - (Date.now() - root._lastFetchMs);
            cooldownTimer.interval = Math.max(1000, remaining);
            cooldownTimer.restart();
        }
    }

    function requestCheck(force) {
        const now = Date.now();
        if (root.updating) return;
        if (root.checking) {
            // Queue a follow-up check if a webhook push arrives mid-fetch
            root._schedulePendingCheck();
            return;
        }
        if (!force && (now - root._lastFetchMs) < root.cooldownMs) {
            // Schedule one deferred check once the 60s cooldown finishes
            root._schedulePendingCheck();
            return;
        }
        root._pendingCheck = false;
        cooldownTimer.stop();
        root._lastFetchMs = now;
        root.checking = true;
        checkProc.running = true;
    }

    function applyUpdate() {
        if (root.updating) return;
        root.updating = true;
        // Run pull + restart in a detached shell so Quickshell's file-watcher hot-reload
        // during `git pull` cannot cancel the restart step.
        Quickshell.execDetached([
            "sh", "-c",
            "if GIT_TERMINAL_PROMPT=0 git -C \"$1\" -c url.https://github.com/.insteadOf=git@github.com: -c url.https://github.com/.insteadOf=ssh://git@github.com/ pull --ff-only; then " +
            "  notify-send -a 'Expressive Shell' -i system-software-update 'Expressive Shell updated' 'Restarting shell...'; " +
            "  sleep 0.25; " +
            "  pkill -x qs 2>/dev/null || true; " +
            "  pkill -x quickshell 2>/dev/null || true; " +
            "  for _ in 1 2 3 4 5 6 7 8 9 10; do " +
            "    pgrep -x qs >/dev/null 2>&1 || pgrep -x quickshell >/dev/null 2>&1 || break; " +
            "    sleep 0.1; " +
            "  done; " +
            "  exec qs; " +
            "else " +
            "  notify-send -a 'Expressive Shell' -i dialog-warning 'Expressive Shell update failed' 'Could not fast-forward ~/.config/quickshell (check local changes).'; " +
            "fi",
            "sh", root.repoDir
        ]);
    }

    function simulateUpdate() {
        root.commitsBehind = 1;
        root.latestSha = "test000";
        root.latestSubject = "Test update (simulated)";
        root.updateAvailable = true;
        root._sendUpdateNotification(1, root.latestSubject);
    }

    // Initial check shortly after shell startup (catches pushes while PC was off)
    Timer {
        id: startupTimer
        interval: 8000
        repeat: false
        running: true
        onTriggered: root.requestCheck(true)
    }

    Timer {
        id: cooldownTimer
        repeat: false
        onTriggered: {
            if (root._pendingCheck) {
                root._pendingCheck = false;
                root.requestCheck(true);
            }
        }
    }

    // Wait 3s after webhook push so GitHub's HTTPS mirror has the new commit ready
    Timer {
        id: sseFetchDelayTimer
        interval: 3000
        repeat: false
        onTriggered: root.requestCheck(false)
    }

    // Reconnect SSE stream after network drops or suspend/resume
    Timer {
        id: sseReconnectTimer
        interval: 15000
        repeat: false
        onTriggered: {
            if (!sseProc.running) sseProc.running = true;
        }
    }

    // Lightweight NDJSON stream listener on ntfy.sh (zero polling)
    Process {
        id: sseProc
        running: true
        command: [
            "curl", "-sN", "--no-buffer",
            "--connect-timeout", "15",
            "--speed-limit", "1", "--speed-time", "90",
            "https://ntfy.sh/" + root.ntfyTopic + "/json"
        ]
        stdout: SplitParser {
            onRead: line => {
                const payload = String(line || "").trim();
                if (!payload || payload[0] !== "{") return;
                try {
                    const ev = JSON.parse(payload);
                    if (ev.event === "message") {
                        sseFetchDelayTimer.restart();
                    }
                } catch (e) {}
            }
        }
        onExited: sseReconnectTimer.restart()
    }

    // Verify actual upstream commits directly from GitHub (spoof-proof)
    Process {
        id: checkProc
        command: [
            "sh", "-c",
            "cd \"$1\" 2>/dev/null && [ -d .git ] || exit 0; " +
            "GIT_TERMINAL_PROMPT=0 git -c url.https://github.com/.insteadOf=git@github.com: -c url.https://github.com/.insteadOf=ssh://git@github.com/ fetch -q origin 2>/dev/null || exit 0; " +
            "UP=$(git rev-parse --abbrev-ref --symbolic-full-name @{u} 2>/dev/null || echo origin/main); " +
            "git rev-parse --verify -q \"$UP\" >/dev/null 2>&1 || exit 0; " +
            "BEHIND=$(git rev-list --count HEAD..\"$UP\" 2>/dev/null || echo 0); " +
            "SHA=$(git rev-parse --short \"$UP\" 2>/dev/null || echo ''); " +
            "SUBJ=$(git log -1 --pretty=%s \"$UP\" 2>/dev/null || echo ''); " +
            "python3 -c 'import json,sys; print(json.dumps({\"behind\":int(sys.argv[1]),\"sha\":sys.argv[2],\"subject\":sys.argv[3]}))' \"$BEHIND\" \"$SHA\" \"$SUBJ\"",
            "sh", root.repoDir
        ]
        stdout: SplitParser {
            onRead: line => {
                if (!line || !line.trim()) return;
                try {
                    const d = JSON.parse(line);
                    const behind = Number(d.behind || 0);
                    root.commitsBehind = behind;
                    root.updateAvailable = behind > 0;
                    root.latestSha = String(d.sha || "");
                    root.latestSubject = String(d.subject || "");

                    if (behind > 0 && root.latestSha !== root._lastNotifiedSha) {
                        root._lastNotifiedSha = root.latestSha;
                        if (ShellState.autoApplyUpdates) {
                            root.applyUpdate();
                        } else {
                            root._sendUpdateNotification(behind, root.latestSubject);
                        }
                    }
                } catch (e) {}
            }
        }
        onExited: {
            root.checking = false;
            if (root._pendingCheck && !cooldownTimer.running) {
                root._schedulePendingCheck();
            }
        }
    }

    function _sendUpdateNotification(behind, subject) {
        const countText = behind === 1 ? "1 new commit" : (behind + " new commits");
        const body = subject
            ? (countText + ": " + subject + "\nOpen Quick Settings to update.")
            : (countText + ". Open Quick Settings to update.");
        Quickshell.execDetached([
            "notify-send",
            "-a", "Expressive Shell",
            "-i", "system-software-update",
            "-h", "string:desktop-entry:expressive-shell-update",
            "Expressive Shell update available",
            body
        ]);
    }
}
