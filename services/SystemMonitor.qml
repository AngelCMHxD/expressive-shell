pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    // Static system info
    property string cpuModel: "CPU"
    property string gpuModel: ""
    property string osName: "Linux"
    property string kernelVersion: ""
    property string compositorName: Quickshell.env("XDG_CURRENT_DESKTOP") || "Wayland"

    // Live metrics
    property real cpuPercent: 0
    property int cpuTempC: 0
    property bool hasCpuTemp: false
    property int gpuPercent: 0
    property bool hasGpu: false
    property int gpuTempC: 0
    property bool hasGpuTemp: false
    property real memUsedGiB: 0
    property real memTotalGiB: 0
    property int memPercent: 0
    property real swapUsedGiB: 0
    property real swapTotalGiB: 0
    property real diskUsedGB: 0
    property real diskTotalGB: 0
    property int diskPercent: 0
    property string loadAvg: "0.00 / 0.00 / 0.00"
    property string uptimeText: ""
    property real netRxKBps: 0
    property real netTxKBps: 0

    // Rolling history (up to 60 samples)
    readonly property int maxSamples: 60
    property var cpuHistory: []
    property var tempHistory: []
    property var gpuHistory: []
    property var gpuTempHistory: []
    property var memHistory: []
    property var rxHistory: []
    property var txHistory: []

    property real _prevCpuTotal: 0
    property real _prevCpuIdle: 0
    property real _prevRxBytes: -1
    property real _prevTxBytes: -1
    property real _prevNetTime: 0

    function _pushSample(arr, val) {
        const next = arr.slice();
        next.push(val);
        if (next.length > maxSamples) next.shift();
        return next;
    }

    function formatRate(kbps) {
        if (kbps >= 1024) return (kbps / 1024).toFixed(1) + " MB/s";
        return kbps.toFixed(1) + " kB/s";
    }

    // Fetch static info once on startup
    Process {
        id: staticInfoProc
        running: true
        command: [
            "python3", "-c",
            "import json, os, subprocess\n" +
            "cpu = 'CPU'\n" +
            "try:\n" +
            "    for l in open('/proc/cpuinfo'):\n" +
            "        if l.startswith('model name'):\n" +
            "            cpu = l.split(':', 1)[1].strip(); break\n" +
            "except Exception: pass\n" +
            "os_name = 'Linux'\n" +
            "try:\n" +
            "    kv = {}\n" +
            "    for l in open('/etc/os-release'):\n" +
            "        if '=' in l:\n" +
            "            k, v = l.strip().split('=', 1)\n" +
            "            kv[k] = v.strip('\"')\n" +
            "    os_name = kv.get('PRETTY_NAME') or kv.get('NAME') or 'Linux'\n" +
            "except Exception: pass\n" +
            "gpu = ''\n" +
            "try:\n" +
            "    out = subprocess.check_output(['lspci'], text=True, stderr=subprocess.DEVNULL)\n" +
            "    for l in out.splitlines():\n" +
            "        if 'VGA compatible controller' in l or '3D controller' in l or 'Display controller' in l:\n" +
            "            desc = l.split(':', 2)[-1].strip()\n" +
            "            if '[' in desc and ']' in desc:\n" +
            "                inner = desc.split('[', 1)[1].split(']', 1)[0]\n" +
            "                gpu = ('AMD ' + inner) if 'AMD' in desc and 'AMD' not in inner else inner\n" +
            "            else:\n" +
            "                gpu = desc.split('(')[0].strip()\n" +
            "            break\n" +
            "except Exception: pass\n" +
            "print(json.dumps({'cpu': cpu, 'gpu': gpu, 'os': os_name, 'kernel': 'Linux ' + os.uname().release}))"
        ]
        stdout: SplitParser {
            onRead: line => {
                if (!line || !line.trim()) return;
                try {
                    const d = JSON.parse(line);
                    if (d.cpu) root.cpuModel = d.cpu;
                    if (d.gpu) root.gpuModel = d.gpu;
                    if (d.os) root.osName = d.os;
                    if (d.kernel) root.kernelVersion = d.kernel;
                } catch (e) {}
            }
        }
    }

    // Poll dynamic metrics every 1.5s
    Process {
        id: pollProc
        command: [
            "python3", "-c",
            "import glob, json, os, shutil, time\n" +
            "# CPU stat\n" +
            "cpu_total = cpu_idle = 0\n" +
            "try:\n" +
            "    parts = open('/proc/stat').readline().split()[1:]\n" +
            "    vals = [int(x) for x in parts]\n" +
            "    cpu_idle = vals[3] + (vals[4] if len(vals) > 4 else 0)\n" +
            "    cpu_total = sum(vals)\n" +
            "except Exception: pass\n" +
            "# CPU temp (prefer k10temp / coretemp / zenpower / acpitz)\n" +
            "temp_c = -1\n" +
            "temps = {}\n" +
            "for h in glob.glob('/sys/class/hwmon/hwmon*'):\n" +
            "    try:\n" +
            "        name = open(h + '/name').read().strip()\n" +
            "        tfile = h + '/temp1_input'\n" +
            "        if os.path.exists(tfile):\n" +
            "            temps[name] = int(open(tfile).read().strip()) // 1000\n" +
            "    except Exception: pass\n" +
            "for key in ('k10temp', 'coretemp', 'zenpower', 'cpu_thermal', 'acpitz'):\n" +
            "    if key in temps:\n" +
            "        temp_c = temps[key]; break\n" +
            "# GPU busy percent & temp\n" +
            "gpu_pct = -1\n" +
            "for g in sorted(glob.glob('/sys/class/drm/card*/device/gpu_busy_percent')):\n" +
            "    try:\n" +
            "        gpu_pct = int(open(g).read().strip()); break\n" +
            "    except Exception: pass\n" +
            "gpu_temp = temps.get('amdgpu', -1)\n" +
            "# Meminfo\n" +
            "mem = {}\n" +
            "try:\n" +
            "    for l in open('/proc/meminfo'):\n" +
            "        k, v = l.split(':', 1)\n" +
            "        mem[k] = int(v.strip().split()[0])\n" +
            "except Exception: pass\n" +
            "mt = mem.get('MemTotal', 0)\n" +
            "ma = mem.get('MemAvailable', mem.get('MemFree', 0))\n" +
            "mu = max(0, mt - ma)\n" +
            "st = mem.get('SwapTotal', 0)\n" +
            "sf = mem.get('SwapFree', 0)\n" +
            "su = max(0, st - sf)\n" +
            "# Loadavg\n" +
            "la = '0.00 / 0.00 / 0.00'\n" +
            "try:\n" +
            "    p = open('/proc/loadavg').read().split()[:3]\n" +
            "    la = f'{p[0]} / {p[1]} / {p[2]}'\n" +
            "except Exception: pass\n" +
            "# Uptime\n" +
            "up = ''\n" +
            "try:\n" +
            "    sec = int(float(open('/proc/uptime').read().split()[0]))\n" +
            "    d, rem = divmod(sec, 86400)\n" +
            "    h, rem = divmod(rem, 3600)\n" +
            "    m = rem // 60\n" +
            "    parts = []\n" +
            "    if d > 0: parts.append(f'{d} day' + ('s' if d != 1 else ''))\n" +
            "    if h > 0: parts.append(f'{h} hour' + ('s' if h != 1 else ''))\n" +
            "    if m > 0 or not parts: parts.append(f'{m} minute' + ('s' if m != 1 else ''))\n" +
            "    up = 'Up ' + ' '.join(parts)\n" +
            "except Exception: pass\n" +
            "# Disk /\n" +
            "du = dt = dp = 0\n" +
            "try:\n" +
            "    u = shutil.disk_usage('/')\n" +
            "    dt = round(u.total / 1e9, 1)\n" +
            "    du = round(u.used / 1e9, 1)\n" +
            "    dp = round((u.used / u.total) * 100) if u.total else 0\n" +
            "except Exception: pass\n" +
            "# Net bytes (exclude lo)\n" +
            "rx = tx = 0\n" +
            "try:\n" +
            "    for l in open('/proc/net/dev').readlines()[2:]:\n" +
            "        iface, data = l.split(':', 1)\n" +
            "        if iface.strip() == 'lo': continue\n" +
            "        cols = data.split()\n" +
            "        rx += int(cols[0]); tx += int(cols[8])\n" +
            "except Exception: pass\n" +
            "print(json.dumps({\n" +
            "    'ct': cpu_total, 'ci': cpu_idle, 'temp': temp_c,\n" +
            "    'gp': gpu_pct, 'gt': gpu_temp,\n" +
            "    'mu': round(mu / 1048576, 1), 'mt': round(mt / 1048576, 1),\n" +
            "    'mp': round((mu / mt) * 100) if mt else 0,\n" +
            "    'su': round(su / 1048576, 1), 'st': round(st / 1048576, 1),\n" +
            "    'la': la, 'up': up,\n" +
            "    'du': du, 'dt': dt, 'dp': dp,\n" +
            "    'rx': rx, 'tx': tx, 'ts': time.monotonic()\n" +
            "}))"
        ]
        stdout: SplitParser {
            onRead: line => {
                if (!line || !line.trim()) return;
                try {
                    const d = JSON.parse(line);
                    if (root._prevCpuTotal > 0 && d.ct > root._prevCpuTotal) {
                        const dt = d.ct - root._prevCpuTotal;
                        const di = d.ci - root._prevCpuIdle;
                        root.cpuPercent = Math.max(0, Math.min(100, Math.round(((dt - di) / dt) * 100)));
                    }
                    root._prevCpuTotal = d.ct;
                    root._prevCpuIdle = d.ci;

                    root.hasCpuTemp = d.temp >= 0;
                    if (d.temp >= 0) root.cpuTempC = d.temp;
                    root.hasGpu = d.gp >= 0;
                    if (d.gp >= 0) root.gpuPercent = d.gp;
                    root.hasGpuTemp = d.gt >= 0;
                    if (d.gt >= 0) root.gpuTempC = d.gt;

                    root.memUsedGiB = d.mu;
                    root.memTotalGiB = d.mt;
                    root.memPercent = d.mp;
                    root.swapUsedGiB = d.su;
                    root.swapTotalGiB = d.st;
                    root.loadAvg = d.la;
                    root.uptimeText = d.up;
                    root.diskUsedGB = d.du;
                    root.diskTotalGB = d.dt;
                    root.diskPercent = d.dp;

                    if (root._prevRxBytes >= 0 && d.ts > root._prevNetTime) {
                        const secs = d.ts - root._prevNetTime;
                        root.netRxKBps = Math.max(0, (d.rx - root._prevRxBytes) / 1024 / secs);
                        root.netTxKBps = Math.max(0, (d.tx - root._prevTxBytes) / 1024 / secs);
                    }
                    root._prevRxBytes = d.rx;
                    root._prevTxBytes = d.tx;
                    root._prevNetTime = d.ts;

                    root.cpuHistory = root._pushSample(root.cpuHistory, root.cpuPercent);
                    root.tempHistory = root._pushSample(root.tempHistory, root.hasCpuTemp ? root.cpuTempC : 0);
                    root.gpuHistory = root._pushSample(root.gpuHistory, root.hasGpu ? root.gpuPercent : 0);
                    root.gpuTempHistory = root._pushSample(root.gpuTempHistory, root.hasGpuTemp ? root.gpuTempC : 0);
                    root.memHistory = root._pushSample(root.memHistory, root.memPercent);
                    root.rxHistory = root._pushSample(root.rxHistory, root.netRxKBps);
                    root.txHistory = root._pushSample(root.txHistory, root.netTxKBps);
                } catch (e) {}
            }
        }
    }

    function refresh() {
        if (!pollProc.running) pollProc.running = true;
    }

    Component.onCompleted: refresh()

    Timer {
        interval: 1500
        running: true
        repeat: true
        onTriggered: root.refresh()
    }
}
