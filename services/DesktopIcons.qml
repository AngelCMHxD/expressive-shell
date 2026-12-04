pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "../theme"

Singleton {
    id: root

    property var items: []
    property string desktopDir: ""

    function resolveIcon(iconName, isDir) {
        if (iconName && iconName.length > 0) {
            if (iconName.startsWith("/") || iconName.startsWith("file://")) {
                return iconName.startsWith("/") ? ("file://" + iconName) : iconName;
            }
            const p = Quickshell.iconPath(iconName, true);
            if (p) return p;
        }
        return Quickshell.iconPath(isDir ? "folder" : "text-x-generic", true) || "";
    }

    Process {
        id: scanProc
        command: [
            "python3", "-c",
            "import configparser, json, mimetypes, os, subprocess\n" +
            "try:\n" +
            "    ddir = subprocess.check_output(['xdg-user-dir', 'DESKTOP'], text=True, stderr=subprocess.DEVNULL).strip()\n" +
            "except Exception:\n" +
            "    ddir = ''\n" +
            "if not ddir or not os.path.isdir(ddir):\n" +
            "    ddir = os.path.expanduser('~/Desktop')\n" +
            "out = []\n" +
            "if os.path.isdir(ddir):\n" +
            "    names = sorted(os.listdir(ddir), key=lambda s: (not os.path.isdir(os.path.join(ddir, s)), s.lower()))\n" +
            "    for name in names:\n" +
            "        if name.startswith('.'): continue\n" +
            "        full = os.path.join(ddir, name)\n" +
            "        is_dir = os.path.isdir(full)\n" +
            "        is_desktop = (not is_dir) and name.endswith('.desktop')\n" +
            "        label = name\n" +
            "        icon = 'folder' if is_dir else 'text-x-generic'\n" +
            "        exec_cmd = ''\n" +
            "        thumb = ''\n" +
            "        if is_desktop:\n" +
            "            cp = configparser.ConfigParser(interpolation=None)\n" +
            "            try:\n" +
            "                cp.read(full, encoding='utf-8')\n" +
            "                if cp.has_section('Desktop Entry'):\n" +
            "                    sec = cp['Desktop Entry']\n" +
            "                    label = sec.get('Name', name[:-8])\n" +
            "                    icon = sec.get('Icon', 'application-x-executable')\n" +
            "                    exec_cmd = sec.get('Exec', '')\n" +
            "            except Exception:\n" +
            "                label = name[:-8]\n" +
            "        elif not is_dir:\n" +
            "            mime, _ = mimetypes.guess_type(full)\n" +
            "            if mime:\n" +
            "                if mime.startswith('image/'):\n" +
            "                    thumb = 'file://' + full\n" +
            "                    icon = 'image-x-generic'\n" +
            "                else:\n" +
            "                    icon = mime.replace('/', '-')\n" +
            "        out.append({'name': name, 'label': label, 'path': full, 'isDir': is_dir, 'isDesktop': is_desktop, 'icon': icon, 'thumb': thumb, 'execCmd': exec_cmd})\n" +
            "print(json.dumps({'dir': ddir, 'items': out}))"
        ]
        stdout: SplitParser {
            onRead: line => {
                if (!line || !line.trim()) return;
                try {
                    const data = JSON.parse(line);
                    root.desktopDir = data.dir || "";
                    const list = Array.isArray(data.items) ? data.items : [];
                    root.items = list.map((it, idx) => ({
                        idx: idx,
                        name: it.name,
                        label: it.label,
                        path: it.path,
                        isDir: Boolean(it.isDir),
                        isDesktop: Boolean(it.isDesktop),
                        iconSource: it.thumb || root.resolveIcon(it.icon, it.isDir),
                        isThumb: Boolean(it.thumb),
                        execCmd: it.execCmd || ""
                    }));
                } catch (e) {}
            }
        }
    }

    function refresh() {
        if (!scanProc.running) scanProc.running = true;
    }

    function openItem(item) {
        if (!item) return;
        if (item.isDesktop) {
            // Try gio launch first, fallback to stripped Exec
            ShellState.execApp([
                "sh", "-c",
                "gio launch \"$1\" >/dev/null 2>&1 || gtk-launch \"$(basename \"$1\")\" >/dev/null 2>&1 || sh -c \"$(printf '%s' \"$2\" | sed 's/ %[fFuUdDnNickvm]//g')\" &",
                "_", item.path, item.execCmd || ""
            ]);
        } else {
            ShellState.execApp(["xdg-open", item.path]);
        }
    }

    function trashItem(item) {
        if (!item) return;
        Quickshell.execDetached(["sh", "-c", "gio trash \"$1\" 2>/dev/null || rm -rf \"$1\"", "_", item.path]);
        refreshDelay.restart();
    }

    function moveItemsToFolder(paths, destDir) {
        if (!paths || paths.length === 0 || !destDir) return;
        Quickshell.execDetached(["mv", "-t", destDir, ...paths]);
        refreshDelay.restart();
    }

    function copyItemsToFolder(paths, destDir) {
        if (!paths || paths.length === 0 || !destDir) return;
        Quickshell.execDetached(["cp", "-r", "-t", destDir, ...paths]);
        refreshDelay.restart();
    }

    function openDesktopFolder() {
        if (desktopDir) Quickshell.execDetached(["xdg-open", desktopDir]);
    }

    Timer {
        id: refreshDelay
        interval: 250
        onTriggered: root.refresh()
    }

    Component.onCompleted: refresh()

    Timer {
        interval: 5000
        running: true
        repeat: true
        onTriggered: root.refresh()
    }
}
