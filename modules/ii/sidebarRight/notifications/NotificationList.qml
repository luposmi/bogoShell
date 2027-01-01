import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root
    property bool showShortcutHints: false
    property bool selectionActive: false
    property bool timerTabVisible: false
    property bool timerPinnedPaused: false
    property bool timerSelected: false
    signal focusRequested()
    signal openTimerRequested()
    readonly property bool showTimerNotice: !root.timerTabVisible
        && (TimerService.timerRunning || (root.timerPinnedPaused && !TimerService.timerAtStart && !TimerService.timerFinished))
    readonly property bool empty: Notifications.list.length === 0 && !root.showTimerNotice
    // What it needs to show everything; one line without notifications
    readonly property real timerHeight: timerNotice.visible ? timerNotice.implicitHeight + 6 : 0
    readonly property real listHeight: Notifications.list.length === 0 ? 0 : listview.contentHeight + 5
    readonly property real neededHeight: statusRow.implicitHeight + root.timerHeight + root.listHeight

    onTimerTabVisibleChanged: {
        if (root.timerTabVisible)
            root.timerPinnedPaused = false;
    }

    onShowTimerNoticeChanged: {
        root.timerSelected = root.showTimerNotice;
    }

    Connections {
        target: TimerService
        function onTimerRunningChanged() {
            if (TimerService.timerRunning)
                root.timerPinnedPaused = false;
        }
        function onTimerAtStartChanged() {
            if (TimerService.timerAtStart)
                root.timerPinnedPaused = false;
        }
        function onTimerFinishedChanged() {
            if (TimerService.timerFinished)
                root.timerPinnedPaused = false;
        }
    }

    function resetSelection() {
        root.timerSelected = root.showTimerNotice;
        listview.resetSelection();
    }

    function moveSelection(delta) {
        if (root.showTimerNotice) {
            if (delta > 0 && root.timerSelected) {
                if (listview.count > 0) {
                    root.timerSelected = false;
                    listview.selectedIndex = 0;
                    listview.positionViewAtBeginning();
                    listview.itemAtIndex(0)?.enter?.(1);
                }
                return true;
            }
            if (delta < 0) {
                if (root.timerSelected)
                    return true;
                if (listview.count === 0) {
                    root.timerSelected = true;
                    return true;
                }
                const first = listview.itemAtIndex(0);
                const insideExpandedFirst = listview.selectedIndex === 0 && first && first.expanded && first.indexOfSelected() > 0;
                if (listview.selectedIndex === 0 && !insideExpandedFirst) {
                    root.timerSelected = true;
                    return true;
                }
            }
        }
        return listview.moveSelection(delta);
    }

    function toggleSelectedExpanded() {
        if (root.showTimerNotice && root.timerSelected) {
            if (TimerService.timerRunning)
                root.timerPinnedPaused = true;
            TimerService.toggleTimer();
            return true;
        }
        return listview.toggleSelectedExpanded();
    }

    function deleteSelected() {
        if (root.showTimerNotice && root.timerSelected) {
            root.timerPinnedPaused = false;
            root.timerSelected = false;
            TimerService.resetTimer();
            return true;
        }
        return listview.deleteSelected();
    }

    Rectangle {
        id: timerNotice
        objectName: "activeTimerNotification"
        visible: root.showTimerNotice
        anchors {
            top: parent.top
            left: parent.left
            right: parent.right
        }
        implicitHeight: timerColumn.implicitHeight + 8
        radius: Appearance.rounding.verysmall
        readonly property bool selected: root.selectionActive && root.timerSelected
        color: timerNotice.selected ? "transparent"
            : timerCardMouse.containsMouse
                ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.87)
                : ColorUtils.transparentize(Appearance.colors.colPrimary, 0.94)
        border.width: timerNotice.selected ? 0 : 1
        border.color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.78)

        Behavior on color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }

        SelectionHighlight {
            visible: timerNotice.selected
        }

        MouseArea {
            id: timerCardMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.openTimerRequested()
        }

        ColumnLayout {
            id: timerColumn
            anchors {
                left: parent.left
                right: parent.right
                top: parent.top
                bottomMargin: 8
            }
            spacing: 2

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 10
                Layout.rightMargin: 6
                implicitHeight: 28
                spacing: 7

                MaterialSymbol {
                    text: "hourglass_top"
                    iconSize: 18
                    color: Appearance.colors.colPrimary
                }
                StyledText {
                    text: Translation.tr("Timer")
                    font.pixelSize: Appearance.font.pixelSize.smallie
                    font.weight: Font.Bold
                    color: Appearance.colors.colPrimary
                }
                StyledText {
                    Layout.fillWidth: true
                    text: TimerService.timerRunning ? Translation.tr("Running") : Translation.tr("Paused")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
                RippleButton {
                    objectName: "activeTimerToggleButton"
                    implicitWidth: 26
                    implicitHeight: 24
                    buttonRadius: Appearance.rounding.verysmall
                    colBackgroundHover: Appearance.colors.colMenuButtonHover
                    colRipple: Appearance.colors.colMenuButtonActive
                    onClicked: {
                        root.timerSelected = true;
                        if (TimerService.timerRunning)
                            root.timerPinnedPaused = true;
                        TimerService.toggleTimer();
                    }
                    contentItem: MaterialSymbol {
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: TimerService.timerRunning ? "pause" : "play_arrow"
                        iconSize: 17
                        color: Appearance.colors.colOnLayer0
                    }
                    StyledToolTip {
                        text: TimerService.timerRunning ? Translation.tr("Pause timer") : Translation.tr("Resume timer")
                    }
                }
                RippleButton {
                    objectName: "activeTimerResetButton"
                    implicitWidth: 26
                    implicitHeight: 24
                    buttonRadius: Appearance.rounding.verysmall
                    colBackgroundHover: Appearance.colors.colMenuButtonHover
                    colRipple: Appearance.colors.colMenuButtonActive
                    onClicked: {
                        root.timerPinnedPaused = false;
                        TimerService.resetTimer();
                    }
                    contentItem: MaterialSymbol {
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: "close"
                        iconSize: 17
                        color: Appearance.colors.colSubtext
                    }
                    StyledToolTip {
                        text: Translation.tr("Cancel timer")
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 10
                Layout.rightMargin: 10
                spacing: 10

                StyledText {
                    objectName: "activeTimerRemainingText"
                    text: TimerService.formattedRemainingTime
                    font.family: Appearance.font.family.numbers
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.Bold
                    color: Appearance.colors.colOnLayer0
                }
                Item {
                    Layout.fillWidth: true
                    implicitHeight: 4

                    Rectangle {
                        anchors.fill: parent
                        radius: 2
                        color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.55)
                    }
                    Rectangle {
                        anchors {
                            left: parent.left
                            top: parent.top
                            bottom: parent.bottom
                        }
                        width: Math.round(parent.width * Math.max(0, Math.min(1, TimerService.timerSecondsLeft / TimerService.timerDuration)))
                        radius: 2
                        color: TimerService.timerRunning ? Appearance.colors.colPrimary : Appearance.colors.colSubtext

                        Behavior on width {
                            NumberAnimation {
                                duration: 200
                                easing.type: Easing.OutQuad
                            }
                        }
                    }
                }
                StyledText {
                    visible: TimerService.timerRunning && TimerService.timerEndTimeMs > 0
                    text: Qt.locale().toString(new Date(TimerService.timerEndTimeMs), Config.options?.time.format ?? "hh:mm")
                    font.family: Appearance.font.family.numbers
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }
        }
    }

    NotificationListView { // Scrollable window
        id: listview
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: timerNotice.visible ? timerNotice.bottom : parent.top
        anchors.topMargin: timerNotice.visible ? 6 : 0
        anchors.bottom: statusRow.top
        anchors.bottomMargin: 5

        clip: true
        layer.enabled: true
        layer.effect: OpacityMask {
            maskSource: Rectangle {
                width: listview.width
                height: listview.height
                radius: Appearance.rounding.verysmall
            }
        }

        popup: false
        selectionActive: root.selectionActive && !root.timerSelected
        onItemInteracted: {
            root.timerSelected = false;
            root.focusRequested();
        }
    }

    // Placeholder when list is empty
    PagePlaceholder {
        shown: root.empty && root.height > 140
        icon: "notifications_active"
        description: Translation.tr("Nothing")
        shape: MaterialShape.Shape.Ghostish
        descriptionHorizontalAlignment: Text.AlignHCenter
    }

    StyledText {
        anchors {
            left: parent.left
            leftMargin: 8
            verticalCenter: statusRow.verticalCenter
        }
        visible: root.empty && root.height <= 140
        text: Translation.tr("No notifications")
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: Appearance.colors.colOnLayer1
        opacity: 0.7
    }

    ButtonGroup {
        id: statusRow
        anchors {
            right: parent.right
            bottom: parent.bottom
        }
        spacing: 4

        NotificationStatusButton {
            Layout.fillWidth: false
            buttonIcon: "notifications_paused"
            shortcutKey: "n"
            showShortcutHints: root.showShortcutHints
            toggled: Notifications.silent
            onClicked: () => {
                Notifications.silent = !Notifications.silent;
            }
        }
        NotificationStatusButton {
            Layout.fillWidth: false
            buttonIcon: "delete_sweep"
            shortcutKey: "d"
            showShortcutHints: root.showShortcutHints
            onClicked: () => {
                Notifications.discardAllNotifications()
            }
        }
    }
}
