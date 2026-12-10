import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root
    property bool sectionFocused: false
    readonly property var activeTasks: Taskwarrior.activeTasks || []
    readonly property var todayTasks: Taskwarrior.todayTasks || []

    function currentTaskList() {
        return tabBar.currentIndex === 0 ? activeTaskList : todayTaskList;
    }

    function toggleTab() {
        const nextIndex = (tabBar.currentIndex + 1) % 2;
        tabBar.setCurrentIndex(nextIndex);
        swipeView.setCurrentIndex(nextIndex);
    }

    function handleKey(event) {
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            return false;

        if (event.key === Qt.Key_Down || event.key === Qt.Key_J) {
            currentTaskList().moveSelection(1);
            return true;
        }
        if (event.key === Qt.Key_Up || event.key === Qt.Key_K) {
            currentTaskList().moveSelection(-1);
            return true;
        }
        if (event.key === Qt.Key_S) {
            const task = currentTaskList().selectedTask();
            if (task && !Taskwarrior.pendingStates[task.uuid])
                Taskwarrior.toggleStartTask(task);
            return true;
        }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            const task = currentTaskList().selectedTask();
            if (task && !Taskwarrior.pendingStates[task.uuid])
                Taskwarrior.completeTask(task.uuid);
            return true;
        }
        if (event.key === Qt.Key_Left || event.key === Qt.Key_H || event.key === Qt.Key_PageUp) {
            tabBar.setCurrentIndex(0);
            swipeView.setCurrentIndex(0);
            return true;
        }
        if (event.key === Qt.Key_Right || event.key === Qt.Key_L || event.key === Qt.Key_PageDown) {
            tabBar.setCurrentIndex(1);
            swipeView.setCurrentIndex(1);
            return true;
        }
        if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab || event.key === Qt.Key_T) {
            root.toggleTab();
            return true;
        }
        return false;
    }

    Component.onCompleted: {
        Taskwarrior.refresh();
    }

    Connections {
        target: GlobalStates
        function onSidebarRightOpenChanged() {
            if (GlobalStates.sidebarRightOpen) {
                Taskwarrior.refresh();
                activeTaskList.resetSelection();
                todayTaskList.resetSelection();
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        SecondaryTabBar {
            id: tabBar
            currentIndex: swipeView.currentIndex

            SecondaryTabButton {
                focusPolicy: Qt.NoFocus
                buttonIcon: "play_circle"
                buttonText: root.activeTasks.length > 0
                    ? Translation.tr("Active (%1)").arg(root.activeTasks.length)
                    : Translation.tr("Active")
            }

            SecondaryTabButton {
                focusPolicy: Qt.NoFocus
                buttonIcon: "today"
                buttonText: root.todayTasks.length > 0
                    ? Translation.tr("Today (%1)").arg(root.todayTasks.length)
                    : Translation.tr("Today")
            }
        }

        SwipeView {
            id: swipeView
            Layout.topMargin: 8
            Layout.bottomMargin: 8
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 10
            clip: true
            currentIndex: tabBar.currentIndex

            TaskList {
                id: activeTaskList
                selectionActive: root.sectionFocused && tabBar.currentIndex === 0
                emptyPlaceholderIcon: "play_circle"
                emptyPlaceholderText: Translation.tr("No active tasks")
                taskList: root.activeTasks
            }

            TaskList {
                id: todayTaskList
                selectionActive: root.sectionFocused && tabBar.currentIndex === 1
                emptyPlaceholderIcon: "today"
                emptyPlaceholderText: Translation.tr("No tasks due today")
                taskList: root.todayTasks
            }
        }
    }
}
