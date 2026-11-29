import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.ii.bar as Bar

MouseArea {
    id: root
    property real remindAfterHours: 10 * 24 // 10 days
    property real warnAfterHours: 30 * 24

    property double lastUpgradeEpoch: 0
    property string lastUpgradeDate: ""
    property double nowEpoch: Date.now() / 1000

    readonly property double elapsedHours: lastUpgradeEpoch > 0 ? Math.max(0, (nowEpoch - lastUpgradeEpoch) / 3600) : 0
    readonly property int elapsedDays: Math.floor(elapsedHours / 24)
    readonly property bool shouldRemind: lastUpgradeEpoch > 0 && elapsedHours >= remindAfterHours
    readonly property bool isWarning: lastUpgradeEpoch > 0 && elapsedHours >= warnAfterHours
    readonly property string ageText: {
        if (lastUpgradeEpoch <= 0)
            return Translation.tr("Unknown");
        if (elapsedDays >= 1)
            return `${elapsedDays} ${elapsedDays === 1 ? "day" : "days"} ago (${lastUpgradeDate})`;
        const hrs = Math.floor(elapsedHours);
        return `${hrs}h ago (${lastUpgradeDate})`;
    }

    function refresh() {
        root.nowEpoch = Date.now() / 1000;
        if (!checkProc.running)
            checkProc.running = true;
    }

    visible: shouldRemind
    implicitWidth: Appearance.sizes.verticalBarWidth
    implicitHeight: shouldRemind ? (archIcon.height + 6) : 0
    hoverEnabled: !Config.options.bar.tooltips.clickToShow
    acceptedButtons: Qt.LeftButton
    cursorShape: Qt.PointingHandCursor

    onPressed: event => {
        if (event.button === Qt.LeftButton) {
            event.accepted = true;
            Quickshell.execDetached([
                "alacritty", "-e", "bash", "-c",
                "sudo pacman -Syu; qs -c ii ipc call bar refreshUpdates; echo; read -n 1 -s -r -p 'Press any key to close...'"
            ]);
        }
    }

    Process {
        id: checkProc
        command: [
            "bash", "-c",
            "line=$(grep 'starting full system upgrade' /var/log/pacman.log 2>/dev/null | tail -n 1); ts=$(printf '%s' \"$line\" | sed -n 's/^\\[\\([^]]*\\)\\].*/\\1/p'); [ -n \"$ts\" ] && printf '%s %s\\n' \"$(date -d \"$ts\" +%s)\" \"${ts%%T*}\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.replace(/^\s+|\s+$/g, "").split(" ");
                const epoch = parseFloat(parts[0]);
                if (!isNaN(epoch) && epoch > 0) {
                    root.lastUpgradeEpoch = epoch;
                    root.lastUpgradeDate = parts[1] ?? "";
                }
                root.nowEpoch = Date.now() / 1000;
            }
        }
    }

    Timer {
        interval: 15 * 60 * 1000
        running: true
        repeat: true
        onTriggered: root.refresh()
    }

    Component.onCompleted: root.refresh()

    CustomIcon {
        id: archIcon
        anchors.centerIn: parent
        width: 18
        height: 18
        source: "arch-symbolic"
        colorize: true
        color: root.isWarning ? Appearance.colors.colError : Appearance.colors.colPrimary
    }

    Bar.StyledPopup {
        hoverTarget: root

        Column {
            anchors.centerIn: parent
            spacing: 4

            Bar.StyledPopupHeaderRow {
                icon: "system_update_alt"
                label: Translation.tr("System update")
            }

            StyledText {
                color: Appearance.colors.colOnSurfaceVariant
                text: Translation.tr("Last upgrade: %1").arg(root.ageText)
            }

            StyledText {
                color: Appearance.colors.colSubtext
                font.pixelSize: Appearance.font.pixelSize.smaller
                text: Translation.tr("Click to run sudo pacman -Syu")
            }
        }
    }
}
