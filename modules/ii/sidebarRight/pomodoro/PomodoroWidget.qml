import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root

    function exitFocusMode() {
        timerTab.clearInput();
    }

    function handleKey(event) {
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            return false;

        if (event.key >= Qt.Key_0 && event.key <= Qt.Key_9) {
            const digit = String(event.key - Qt.Key_0);
            if (tabBar.currentIndex !== 0) {
                tabBar.setCurrentIndex(0);
                swipeView.setCurrentIndex(0);
            }
            timerTab.appendDigit(digit);
            return true;
        }

        if (event.key === Qt.Key_Backspace) {
            if (tabBar.currentIndex === 0 && timerTab.hasInput) {
                timerTab.backspaceDigit();
                return true;
            }
            return true;
        }

        if (event.key === Qt.Key_Space || ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && tabBar.currentIndex === 0 && timerTab.hasInput)) {
            if (tabBar.currentIndex === 0) {
                if (timerTab.hasInput)
                    timerTab.commitInputAndStart();
                else
                    TimerService.togglePomodoro();
            } else {
                TimerService.toggleStopwatch();
            }
            return true;
        }

        if (event.key === Qt.Key_Left || event.key === Qt.Key_H || event.key === Qt.Key_PageUp) {
            tabBar.setCurrentIndex(0);
            swipeView.setCurrentIndex(0);
            return true;
        }

        if (event.key === Qt.Key_Right || event.key === Qt.Key_L || event.key === Qt.Key_PageDown) {
            timerTab.clearInput();
            tabBar.setCurrentIndex(1);
            swipeView.setCurrentIndex(1);
            return true;
        }

        if (event.key === Qt.Key_E || event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
            const nextIndex = (tabBar.currentIndex + 1) % 2;
            if (nextIndex !== 0)
                timerTab.clearInput();
            tabBar.setCurrentIndex(nextIndex);
            swipeView.setCurrentIndex(nextIndex);
            return true;
        }

        if (event.key === Qt.Key_R) {
            if (tabBar.currentIndex === 0) {
                timerTab.clearInput();
                TimerService.resetPomodoro();
            } else {
                TimerService.stopwatchReset();
            }
            return true;
        }

        return false;
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        SecondaryTabBar {
            id: tabBar
            currentIndex: swipeView.currentIndex

            SecondaryTabButton {
                focusPolicy: Qt.NoFocus
                buttonIcon: "search_activity"
                buttonText: (TimerService.isCustomTimer || timerTab.hasInput)
                    ? Translation.tr("Timer")
                    : Translation.tr("Pomodoro")
            }

            SecondaryTabButton {
                focusPolicy: Qt.NoFocus
                buttonIcon: "timer"
                buttonText: Translation.tr("Stopwatch")
            }
        }

        SwipeView {
            id: swipeView
            Layout.topMargin: 10
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10
            clip: true
            currentIndex: tabBar.currentIndex

            PomodoroTimer {
                id: timerTab
            }
            Stopwatch {}
        }
    }
}
