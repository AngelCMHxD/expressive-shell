pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Helium-style 100% local !bang resolver with cached ~13k+ bang catalog
Singleton {
    id: root

    readonly property string cachePath: Quickshell.env("HOME") + "/.cache/expressive-shell/bangs.json"
    property int catalogCount: 0

    // Built-in starter bangs (available instantly offline before full catalog loads)
    readonly property var starterBangs: ({
        "yt":     ["YouTube",            "https://www.youtube.com/results?search_query={{{s}}}"],
        "gh":     ["GitHub",             "https://github.com/search?q={{{s}}}"],
        "g":      ["Google",             "https://www.google.com/search?q={{{s}}}"],
        "gi":     ["Google Images",      "https://www.google.com/search?tbm=isch&q={{{s}}}"],
        "maps":   ["Google Maps",        "https://www.google.com/maps/search/{{{s}}}"],
        "tr":     ["Google Translate",   "https://translate.google.com/?sl=auto&tl=en&text={{{s}}}"],
        "w":      ["Wikipedia",          "https://en.wikipedia.org/w/index.php?search={{{s}}}"],
        "r":      ["Reddit",             "https://www.reddit.com/search/?q={{{s}}}"],
        "aw":     ["Arch Wiki",          "https://wiki.archlinux.org/index.php?search={{{s}}}"],
        "aur":    ["Arch AUR",           "https://aur.archlinux.org/packages?K={{{s}}}"],
        "mdn":    ["MDN Web Docs",       "https://developer.mozilla.org/en-US/search?q={{{s}}}"],
        "npm":    ["npm",                "https://www.npmjs.com/search?q={{{s}}}"],
        "pypi":   ["PyPI",               "https://pypi.org/search/?q={{{s}}}"],
        "crates": ["crates.io",          "https://crates.io/search?q={{{s}}}"],
        "so":     ["Stack Overflow",     "https://stackoverflow.com/search?q={{{s}}}"],
        "ddg":    ["DuckDuckGo",         "https://duckduckgo.com/?q={{{s}}}"],
        "imdb":   ["IMDb",               "https://www.imdb.com/find/?q={{{s}}}"],
        "wa":     ["WolframAlpha",       "https://www.wolframalpha.com/input?i={{{s}}}"],
        "amz":    ["Amazon",             "https://www.amazon.com/s?k={{{s}}}"],
        "sp":     ["Spotify",            "https://open.spotify.com/search/{{{s}}}"],
        "tw":     ["Twitch",             "https://www.twitch.tv/search?term={{{s}}}"],
        "nix":    ["NixOS Packages",     "https://search.nixos.org/packages?query={{{s}}}"],
        "proton": ["ProtonDB",           "https://www.protondb.com/search?q={{{s}}}"],
        "steam":  ["Steam",              "https://store.steampowered.com/search/?term={{{s}}}"]
    })

    // Active lookup map: trigger -> [siteName, urlTemplate]
    property var bangMap: starterBangs

    function lookup(trigger) {
        const key = String(trigger || "").toLowerCase();
        if (!key) return null;
        return bangMap[key] || starterBangs[key] || null;
    }

    // Parse Helium-style bang at start (`!yt lofi`) OR end (`lofi !yt`)
    function parse(raw) {
        const s = String(raw || "").trim();
        if (!s || s.indexOf("!") === -1) return null;

        // Leading bang: `!trigger` or `!trigger query...`
        const lead = /^!([a-zA-Z0-9_-]+)(?:\s+([\s\S]*))?$/.exec(s);
        if (lead) {
            const trigger = lead[1].toLowerCase();
            const query = (lead[2] || "").trim();
            const entry = lookup(trigger);
            return { trigger: trigger, query: query, entry: entry, position: "start" };
        }

        // Trailing bang: `query... !trigger`
        const trail = /^([\s\S]+?)\s+!([a-zA-Z0-9_-]+)$/.exec(s);
        if (trail) {
            const query = (trail[1] || "").trim();
            const trigger = trail[2].toLowerCase();
            const entry = lookup(trigger);
            if (entry) {
                return { trigger: trigger, query: query, entry: entry, position: "end" };
            }
        }

        return null;
    }

    function resolveUrl(entry, query) {
        if (!entry || !entry[1]) return "";
        const tmpl = String(entry[1]);
        const q = String(query || "").trim();
        if (q.length > 0) {
            return tmpl.replace(/\{\{\{s\}\}\}/g, encodeURIComponent(q));
        }
        // Empty query -> open site homepage (Helium behavior)
        const m = /^(https?:\/\/[^\/]+)/i.exec(tmpl);
        return m ? m[1] : tmpl.replace(/\{\{\{s\}\}\}/g, "");
    }

    // Fast prefix/substring autocomplete over starter + cached catalog
    function suggest(prefix, limit) {
        const p = String(prefix || "").toLowerCase();
        const max = limit || 12;
        const out = [];
        const seen = {};

        // 1. Starter bangs first (most commonly used)
        const starterKeys = Object.keys(starterBangs);
        for (let i = 0; i < starterKeys.length && out.length < max; i++) {
            const k = starterKeys[i];
            const e = starterBangs[k];
            if (!p || k.startsWith(p) || e[0].toLowerCase().indexOf(p) !== -1) {
                seen[k] = true;
                out.push({ trigger: k, name: e[0], url: e[1] });
            }
        }
        if (out.length >= max) return out;

        // 2. Full cached catalog prefix matches
        const keys = Object.keys(bangMap);
        for (let i = 0; i < keys.length && out.length < max; i++) {
            const k = keys[i];
            if (seen[k]) continue;
            if (!p || k.startsWith(p)) {
                const e = bangMap[k];
                seen[k] = true;
                out.push({ trigger: k, name: e[0], url: e[1] });
            }
        }
        return out;
    }

    FileView {
        id: bangCacheFile
        path: root.cachePath
        onLoaded: {
            try {
                const raw = text();
                if (!raw || !raw.trim()) return;
                const parsed = JSON.parse(raw);
                if (parsed && typeof parsed === "object") {
                    // Merge starter bangs on top so popular shortcuts are always present
                    const merged = Object.assign({}, parsed, root.starterBangs);
                    root.bangMap = merged;
                    root.catalogCount = Object.keys(merged).length;
                }
            } catch (e) {}
        }
    }

    // Background fetch & compact cache if missing or >14 days old
    Timer {
        interval: 4000
        repeat: false
        running: true
        onTriggered: syncProc.running = true
    }

    Process {
        id: syncProc
        command: [
            "python3", "-c",
            "import os, time, json, urllib.request; " +
            "p = os.path.expanduser('~/.cache/expressive-shell/bangs.json'); " +
            "os.makedirs(os.path.dirname(p), exist_ok=True); " +
            "if os.path.exists(p) and (time.time() - os.path.getmtime(p)) < 14*86400 and os.path.getsize(p) > 10000: raise SystemExit(0); " +
            "req = urllib.request.Request('https://duckduckgo.com/bang.js', headers={'User-Agent': 'ExpressiveShell/1.0'}); " +
            "data = json.loads(urllib.request.urlopen(req, timeout=15).read().decode('utf-8')); " +
            "compact = {b['t'].lower(): [b.get('s', b['t']), b['u']] for b in data if b.get('t') and b.get('u')}; " +
            "tmp = p + '.tmp'; " +
            "open(tmp, 'w', encoding='utf-8').write(json.dumps(compact, separators=(',', ':'))); " +
            "os.replace(tmp, p)",
        ]
        onExited: (code) => {
            if (code === 0) bangCacheFile.reload();
        }
    }
}
