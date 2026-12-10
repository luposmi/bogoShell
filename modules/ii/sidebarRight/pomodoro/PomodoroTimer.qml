import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell

Item {
    id: root

    property string inputDigits: ""
    readonly property bool hasInput: inputDigits.length > 0

    implicitHeight: contentColumn.implicitHeight
    implicitWidth: contentColumn.implicitWidth

    function appendDigit(digit) {
        const d = String(digit || "");
        if (d.length !== 1 || d < "0" || d > "9")
            return;
        if (root.inputDigits.length === 0 && d === "0")
            return;
        if (root.inputDigits.length >= 6)
            return;
        root.inputDigits += d;
    }

    function backspaceDigit() {
        if (root.inputDigits.length > 0)
            root.inputDigits = root.inputDigits.slice(0, -1);
    }

    function clearInput() {
        root.inputDigits = "";
    }

    function parsedInputSeconds() {
        if (root.inputDigits.length === 0)
            return 0;
        const padded = root.inputDigits.padStart(6, "0");
        const hours = parseInt(padded.slice(0, 2), 10) || 0;
        const minutes = parseInt(padded.slice(2, 4), 10) || 0;
        const seconds = parseInt(padded.slice(4, 6), 10) || 0;
        return hours * 3600 + minutes * 60 + seconds;
    }

    function commitInputAndStart() {
        const secs = root.parsedInputSeconds();
        root.inputDigits = "";
        if (secs > 0) {
            TimerService.startCustomTimer(secs);
            return true;
        }
        return false;
    }

    function formattedInputHtml() {
        const padded = root.inputDigits.padStart(6, "0");
        const showHours = root.inputDigits.length > 4;
        const raw = showHours ? padded : padded.slice(2);
        const typedStart = raw.length - root.inputDigits.length;
        const mutedCol = Appearance.colors.colSubtext;
        const activeCol = Appearance.colors.colPrimary;
        let out = "";
        for (let i = 0; i < raw.length; i++) {
            if (i > 0 && (i % 2) === 0) {
                const colonCol = i > typedStart ? activeCol : mutedCol;
                out += `<font color="${colonCol}">:</font>`;
            }
            const charCol = i >= typedStart ? activeCol : mutedCol;
            out += `<font color="${charCol}">${raw.charAt(i)}</font>`;
        }
        return out;
    }

    function formattedRemainingTime() {
        const total = Math.max(0, Math.floor(TimerService.pomodoroSecondsLeft));
        const hours = Math.floor(total / 3600);
        const minutes = Math.floor((total % 3600) / 60).toString().padStart(2, "0");
        const seconds = (total % 60).toString().padStart(2, "0");
        if (hours > 0)
            return `${hours.toString().padStart(2, "0")}:${minutes}:${seconds}`;
        return `${minutes}:${seconds}`;
    }

    readonly property bool showingHours: root.hasInput
        ? root.inputDigits.length > 4
        : Math.floor(TimerService.pomodoroSecondsLeft) >= 3600

    ColumnLayout {
        id: contentColumn
        anchors.fill: parent
        spacing: 0

        // The Pomodoro / countdown timer circle
        CircularProgress {
            Layout.alignment: Qt.AlignHCenter
            lineWidth: 8
            value: {
                if (root.hasInput)
                    return 1;
                return TimerService.pomodoroLapDuration > 0
                    ? TimerService.pomodoroSecondsLeft / TimerService.pomodoroLapDuration
                    : 0;
            }
            implicitSize: 200
            enableAnimation: true

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 0

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: root.hasInput ? root.formattedInputHtml() : root.formattedRemainingTime()
                    textFormat: root.hasInput ? Text.StyledText : Text.PlainText
                    font.pixelSize: root.showingHours ? 30 : 40
                    color: Appearance.m3colors.m3onSurface
                }
                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: {
                        if (root.hasInput)
                            return Translation.tr("Space to start");
                        if (TimerService.isCustomTimer)
                            return Translation.tr("Timer");
                        return TimerService.pomodoroLongBreak ? Translation.tr("Long break")
                            : TimerService.pomodoroBreak ? Translation.tr("Break")
                            : Translation.tr("Focus");
                    }
                    font.pixelSize: Appearance.font.pixelSize.normal
                    color: root.hasInput ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                }
            }

            Rectangle {
                visible: !TimerService.isCustomTimer && !root.hasInput
                radius: Appearance.rounding.full
                color: Appearance.colors.colMenuChromeOverlay

                anchors {
                    right: parent.right
                    bottom: parent.bottom
                }
                implicitWidth: 36
                implicitHeight: implicitWidth

                StyledText {
                    id: cycleText
                    anchors.centerIn: parent
                    color: Appearance.colors.colOnLayer2
                    text: TimerService.pomodoroCycle + 1
                }
            }
        }

        // The Start/Stop and Reset buttons
        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: 10

            RippleButton {
                focusPolicy: Qt.NoFocus
                contentItem: StyledText {
                    anchors.centerIn: parent
                    horizontalAlignment: Text.AlignHCenter
                    text: {
                        if (root.hasInput)
                            return Translation.tr("Start");
                        if (TimerService.pomodoroRunning)
                            return Translation.tr("Pause");
                        if (TimerService.isCustomTimer) {
                            return (TimerService.pomodoroSecondsLeft === 0 || TimerService.pomodoroSecondsLeft === TimerService.customDuration)
                                ? Translation.tr("Start") : Translation.tr("Resume");
                        }
                        return (TimerService.pomodoroSecondsLeft === TimerService.focusTime)
                            ? Translation.tr("Start") : Translation.tr("Resume");
                    }
                    color: (!root.hasInput && TimerService.pomodoroRunning)
                        ? Appearance.colors.colOnSecondaryContainer
                        : Appearance.colors.colOnPrimary
                }
                implicitHeight: 35
                implicitWidth: 90
                font.pixelSize: Appearance.font.pixelSize.larger
                onClicked: {
                    if (root.hasInput)
                        root.commitInputAndStart();
                    else
                        TimerService.togglePomodoro();
                }
                colBackground: (!root.hasInput && TimerService.pomodoroRunning)
                    ? Appearance.colors.colSecondaryContainer
                    : Appearance.colors.colPrimary
                colBackgroundHover: (!root.hasInput && TimerService.pomodoroRunning)
                    ? Appearance.colors.colSecondaryContainer
                    : Appearance.colors.colPrimary
            }

            RippleButton {
                focusPolicy: Qt.NoFocus
                implicitHeight: 35
                implicitWidth: 90

                onClicked: {
                    if (root.hasInput)
                        root.clearInput();
                    else
                        TimerService.resetPomodoro();
                }
                enabled: root.hasInput
                    || TimerService.isCustomTimer
                    || (TimerService.pomodoroSecondsLeft < TimerService.pomodoroLapDuration)
                    || TimerService.pomodoroCycle > 0
                    || TimerService.pomodoroBreak

                font.pixelSize: Appearance.font.pixelSize.larger
                colBackground: Appearance.colors.colErrorContainer
                colBackgroundHover: Appearance.colors.colErrorContainerHover
                colRipple: Appearance.colors.colErrorContainerActive

                contentItem: StyledText {
                    anchors.centerIn: parent
                    horizontalAlignment: Text.AlignHCenter
                    text: root.hasInput ? Translation.tr("Clear") : Translation.tr("Reset")
                    color: Appearance.colors.colOnErrorContainer
                }
            }
        }
    }
}
