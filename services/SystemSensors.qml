pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Temperatures, GPU load, network throughput and disk usage, for the overlay's resources widget.
 * The sensors are found once by their hwmon name (hwmon numbers change between boots). Values are
 * polled only while something uses them: call addUser() when showing them, removeUser() after.
 * Values that are not available stay NaN.
 */
Singleton {
    id: root

    property int users: 0
    function addUser() {
        root.users++;
    }
    function removeUser() {
        root.users = Math.max(0, root.users - 1);
    }

    property real cpuTemp: NaN // °C
    property real gpuTemp: NaN
    property real nvmeTemp: NaN
    property real gpuBusy: NaN // 0-1
    property list<real> gpuBusyHistory: []
    property real netDown: 0 // Bytes per second, all interfaces but loopback
    property real netUp: 0
    property real diskUsed: 0 // Bytes, of the root file system
    property real diskTotal: 0

    // Sensor files: cpuTemp, gpuTemp, nvmeTemp, gpuBusy
    property var paths: ({})
    property var previousNet: null

    function readNumber(file) {
        if (!file.path)
            return NaN;
        file.reload();
        const value = parseFloat(file.text());
        return Number.isFinite(value) ? value : NaN;
    }

    function update() {
        root.cpuTemp = root.readNumber(cpuTempFile) / 1000;
        root.gpuTemp = root.readNumber(gpuTempFile) / 1000;
        root.nvmeTemp = root.readNumber(nvmeTempFile) / 1000;
        root.gpuBusy = root.readNumber(gpuBusyFile) / 100;
        if (Number.isFinite(root.gpuBusy)) {
            const history = [...root.gpuBusyHistory, root.gpuBusy];
            root.gpuBusyHistory = history.slice(-ResourceUsage.historyLength);
        }

        netFile.reload();
        let rx = 0;
        let tx = 0;
        for (const line of netFile.text().split("\n").slice(2)) {
            const [name, data] = line.split(":");
            if (!data || name.trim() === "lo")
                continue;
            const fields = data.trim().split(/\s+/).map(Number);
            rx += fields[0];
            tx += fields[8];
        }
        const now = Date.now();
        if (root.previousNet) {
            const seconds = (now - root.previousNet.time) / 1000;
            root.netDown = Math.max(0, (rx - root.previousNet.rx) / seconds);
            root.netUp = Math.max(0, (tx - root.previousNet.tx) / seconds);
        }
        root.previousNet = { rx: rx, tx: tx, time: now };
    }

    Timer {
        running: root.users > 0
        interval: 2000
        repeat: true
        triggeredOnStart: true
        onTriggered: root.update()
        onRunningChanged: {
            if (running) {
                root.previousNet = null;
                diskProbe.running = true;
            }
        }
    }

    Timer { // Disk usage changes slowly
        running: root.users > 0
        interval: 60000
        repeat: true
        onTriggered: diskProbe.running = true
    }

    FileView { id: cpuTempFile; path: root.paths.cpuTemp ?? "" }
    FileView { id: gpuTempFile; path: root.paths.gpuTemp ?? "" }
    FileView { id: nvmeTempFile; path: root.paths.nvmeTemp ?? "" }
    FileView { id: gpuBusyFile; path: root.paths.gpuBusy ?? "" }
    FileView { id: netFile; path: "/proc/net/dev" }

    Process {
        id: findSensors
        running: true
        command: ["sh", "-c", 'for d in /sys/class/hwmon/hwmon*; do echo "$(cat "$d/name") $d"; done; '
            + 'for f in /sys/class/drm/card*/device/gpu_busy_percent; do [ -e "$f" ] && echo "gpu_busy $f"; done']
        stdout: StdioCollector {
            onStreamFinished: {
                const paths = {};
                for (const line of text.trim().split("\n")) {
                    const [name, path] = line.split(" ");
                    const key = { k10temp: "cpuTemp", coretemp: "cpuTemp", amdgpu: "gpuTemp", nvme: "nvmeTemp", gpu_busy: "gpuBusy" }[name];
                    if (key && !paths[key]) // The first one, e.g. of several NVMe drives
                        paths[key] = name === "gpu_busy" ? path : `${path}/temp1_input`;
                }
                root.paths = paths;
                if (root.users > 0)
                    Qt.callLater(root.update);
            }
        }
    }

    Process {
        id: diskProbe
        command: ["df", "-B1", "--output=size,used", "/"]
        environment: ({ LC_ALL: "C" })
        stdout: StdioCollector {
            onStreamFinished: {
                const [size, used] = (text.trim().split("\n")[1] ?? "").trim().split(/\s+/).map(Number);
                if (size > 0) {
                    root.diskTotal = size;
                    root.diskUsed = used;
                }
            }
        }
    }
}
