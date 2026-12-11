pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import "../theme"

Singleton {
    id: root

    property var selectedPlayer: null
    property var _lastPlayer: null

    readonly property var players: {
        const raw = Mpris.players.values || [];
        const out = [];
        for (let i = 0; i < raw.length; i++) {
            const p = raw[i];
            if (!p) continue;
            if (p.playbackState === MprisPlaybackState.Stopped && !p.canPlay && !p.canPause && !p.trackTitle) continue;
            out.push(p);
        }
        return out;
    }
    readonly property int playerCount: players.length

    onPlayersChanged: {
        if (selectedPlayer && players.indexOf(selectedPlayer) === -1) selectedPlayer = null;
        if (_lastPlayer && players.indexOf(_lastPlayer) === -1) _lastPlayer = null;
    }

    readonly property var _playingPlayer: {
        const list = players;
        if (!list) return null;
        for (let i = 0; i < list.length; i++) {
            if (list[i].isPlaying) return list[i];
        }
        return null;
    }

    on_PlayingPlayerChanged: {
        if (_playingPlayer) _lastPlayer = _playingPlayer;
    }

    readonly property var activePlayer: {
        const list = players;
        if (!list || list.length === 0) return null;
        if (selectedPlayer && list.indexOf(selectedPlayer) !== -1) return selectedPlayer;
        if (_playingPlayer) return _playingPlayer;
        if (_lastPlayer && list.indexOf(_lastPlayer) !== -1) return _lastPlayer;
        return list[0];
    }

    function selectPlayer(player) {
        selectedPlayer = player;
        _lastPlayer = player;
        syncPosition();
    }

    readonly property bool hasPlayer: activePlayer !== null
    readonly property bool isPlaying: activePlayer ? activePlayer.isPlaying : false
    readonly property string title: activePlayer ? (activePlayer.trackTitle || activePlayer.identity || "Unknown") : ""
    readonly property string artist: activePlayer ? (activePlayer.trackArtist || "") : ""
    readonly property string artUrl: activePlayer ? (activePlayer.trackArtUrl || "") : ""
    readonly property string playerIdentity: activePlayer ? (activePlayer.identity || "") : ""
    readonly property string playerDesktopEntry: activePlayer ? (activePlayer.desktopEntry || "") : ""
    function iconForPlayer(player) {
        if (!player) return "";
        const candidates = [player.desktopEntry || "", player.identity || ""];
        for (let i = 0; i < candidates.length; i++) {
            const raw = String(candidates[i] || "").trim();
            if (!raw) continue;
            const low = raw.toLowerCase();
            if (low.indexOf("helium") !== -1 || low.indexOf("chromium") !== -1) {
                const hp = Quickshell.iconPath("helium-browser", true) || Quickshell.iconPath("chromium", true);
                if (hp) return hp;
            }
            if (low.indexOf("spotify") !== -1) {
                const sp = Quickshell.iconPath("spotify-launcher", true) || Quickshell.iconPath("spotify", true);
                if (sp) return sp;
            }
            const entry = DesktopEntries.heuristicLookup(raw);
            if (entry && entry.icon) {
                const ep = Quickshell.iconPath(entry.icon, true);
                if (ep) return ep;
            }
            const direct = Quickshell.iconPath(raw, true) || Quickshell.iconPath(low, true);
            if (direct) return direct;
        }
        return "";
    }

    readonly property string playerIconSource: iconForPlayer(activePlayer)
    readonly property real length: activePlayer ? activePlayer.length : 0

    property real livePosition: 0
    readonly property real progress: length > 0 ? Math.max(0, Math.min(1, livePosition / length)) : 0

    function syncPosition() {
        livePosition = activePlayer ? activePlayer.position : 0;
    }

    onActivePlayerChanged: syncPosition()

    Timer {
        interval: 1000
        running: root.hasPlayer && root.isPlaying
        repeat: true
        onTriggered: {
            if (root.activePlayer) {
                root.activePlayer.positionChanged();
                root.livePosition = root.activePlayer.position;
            }
        }
    }

    function togglePlay() {
        if (activePlayer) activePlayer.togglePlaying();
    }

    function next() {
        if (activePlayer && activePlayer.canGoNext) activePlayer.next();
    }

    function previous() {
        if (activePlayer && activePlayer.canGoPrevious) activePlayer.previous();
    }

    function focusActivePlayerWindow() {
        if (!activePlayer) return;
        const entry = String(activePlayer.desktopEntry || "").toLowerCase();
        const ident = String(activePlayer.identity || "").toLowerCase();
        const wins = Umbriel.windows || [];
        let match = null;
        for (let i = 0; i < wins.length; i++) {
            const w = wins[i];
            if (!w || w.scratchpad) continue;
            const aid = String(w.app_id || "").toLowerCase();
            const ttl = String(w.title || "").toLowerCase();
            if ((entry && (aid === entry || aid.indexOf(entry) !== -1 || entry.indexOf(aid) !== -1))
                || (ident && (aid.indexOf(ident) !== -1 || ttl.indexOf(ident) !== -1))) {
                match = w;
                break;
            }
        }
        if (match) {
            Umbriel.focusWindow(match.id);
        }
    }

    function seekToFraction(frac) {
        if (!activePlayer || !activePlayer.canSeek || length <= 0) return;
        const target = Math.max(0, Math.min(length, frac * length));
        activePlayer.position = target;
        livePosition = target;
    }

    // Real-time 24-band FFT audio spectrum from default PipeWire sink monitor
    property var spectrum: []

    readonly property bool vizActive: root.hasPlayer && root.isPlaying && ShellState.mediaVisualizer

    onVizActiveChanged: {
        if (!vizActive) spectrum = [];
    }

    Process {
        id: vizProc
        running: root.vizActive
        command: [
            "python3", "-c",
            "import json, math, signal, subprocess, sys\n" +
            "import numpy as np\n" +
            "try:\n" +
            "    sink = subprocess.check_output(['pactl', 'get-default-sink'], text=True, stderr=subprocess.DEVNULL).strip()\n" +
            "except Exception:\n" +
            "    sys.exit(0)\n" +
            "if not sink: sys.exit(0)\n" +
            "p = subprocess.Popen(['parec', '--format=s16le', '--rate=22050', '--channels=1', '--latency-msec=30', '-d', sink + '.monitor'], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)\n" +
            "def cleanup(*_):\n" +
            "    p.terminate(); sys.exit(0)\n" +
            "signal.signal(signal.SIGTERM, cleanup)\n" +
            "N = 512; bands = 24; prev = [0.0]*bands\n" +
            "win = np.hanning(N)\n" +
            "freqs = np.fft.rfftfreq(N, 1.0/22050)\n" +
            "edges = np.geomspace(60, 9500, bands + 1)\n" +
            "masks = [(freqs >= edges[i]) & (freqs < edges[i+1]) for i in range(bands)]\n" +
            "try:\n" +
            "    while True:\n" +
            "        raw = p.stdout.read(N * 2)\n" +
            "        if len(raw) < N * 2: break\n" +
            "        samples = np.frombuffer(raw, dtype=np.int16).astype(np.float32) / 32768.0\n" +
            "        mag = np.abs(np.fft.rfft(samples * win))\n" +
            "        out = []\n" +
            "        for i in range(bands):\n" +
            "            v = float(np.mean(mag[masks[i]])) if np.any(masks[i]) else 0.0\n" +
            "            db = 20.0 * math.log10(max(v, 1e-4) / 8.0)\n" +
            "            norm = max(0.0, min(1.0, (db + 42.0) / 38.0))\n" +
            "            prev[i] = prev[i] * 0.55 + norm * 0.45 if norm < prev[i] else prev[i] * 0.25 + norm * 0.75\n" +
            "            out.append(round(prev[i], 3))\n" +
            "        print(json.dumps(out), flush=True)\n" +
            "finally:\n" +
            "    p.terminate()"
        ]
        stdout: SplitParser {
            onRead: line => {
                if (!line || !line.trim()) return;
                try {
                    const arr = JSON.parse(line);
                    if (Array.isArray(arr)) root.spectrum = arr;
                } catch (e) {}
            }
        }
    }
}
