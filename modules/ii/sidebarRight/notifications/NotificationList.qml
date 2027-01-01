import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import qs.modules.ii.overlay.transit
import "../../overlay/transit/transit.js" as TransitData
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
    property string selection: "list"
    readonly property bool showTrainNotice: !!Transit.pinnedDeparture
    readonly property var sections: [
        ...(root.showTimerNotice ? ["timer"] : []),
        ...(root.showTrainNotice ? ["train"] : []),
        ...(NowPlaying.available ? ["music"] : []),
        ...(Notifications.list.length ? ["list"] : []),
    ]
    signal openMusicRequested()
    signal openTrainRequested()
    signal focusRequested()
    signal openTimerRequested()
    readonly property bool showTimerNotice: !root.timerTabVisible
        && (TimerService.timerRunning || (root.timerPinnedPaused && !TimerService.timerAtStart && !TimerService.timerFinished))
    readonly property bool empty: root.sections.length === 0
    // What it needs to show everything; one line without notifications
    readonly property real liveHeight: (root.showTimerNotice ? timerNotice.implicitHeight + 6 : 0)
        + (root.showTrainNotice ? trainNotice.implicitHeight + 6 : 0)
        + (NowPlaying.available ? musicNotice.implicitHeight + 6 : 0)
    readonly property real listHeight: Notifications.list.length === 0 ? 0 : listview.contentHeight + 5
    readonly property real neededHeight: statusRow.implicitHeight + root.liveHeight + root.listHeight

    onTimerTabVisibleChanged: {
        if (root.timerTabVisible)
            root.timerPinnedPaused = false;
    }

    onShowTimerNoticeChanged: {
        if (root.showTimerNotice && root.selection !== "train")
            root.selection = "timer";
    }
    onSectionsChanged: {
        if (!root.selectionActive || !root.sections.includes(root.selection)) {
            const next = root.selection === "train" && NowPlaying.available ? "music"
                : ["train", "music"].includes(root.selection) && root.sections.includes("list") ? "list" : root.sections[0];
            root.selection = next ?? "list";
        }
    }
    onSelectionChanged: revealSelection()
    function revealSelection() {
        if (root.selection === "timer")
            live.contentY = 0;
        else if (root.selection === "train")
            live.contentY = Math.max(0, trainNotice.y + trainNotice.height - live.height);
        else if (root.selection === "music")
            live.contentY = Math.max(0, live.contentHeight - live.height);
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
        root.selection = root.sections[0] ?? "list";
        listview.resetSelection();
    }

    function moveSelection(delta) {
        if (root.selection === "list") {
            const first = listview.itemAtIndex(0);
            if (delta > 0 || listview.selectedIndex > 0 || (first?.expanded && first.indexOfSelected() > 0))
                return listview.moveSelection(delta);
        }
        const next = root.sections[root.sections.indexOf(root.selection) + delta];
        if (next) {
            root.selection = next;
            if (next === "list")
                listview.resetSelection();
        }
        return true;
    }

    function handleMusicKey(key) {
        if (root.selection !== "music")
            return false;
        if (key === Qt.Key_Return || key === Qt.Key_Enter)
            root.openMusicRequested();
        else if (key === Qt.Key_B || key === Qt.Key_N)
            NowPlaying.transport(key === Qt.Key_B ? "previous" : "next");
        else
            return false;
        return true;
    }

    function toggleSelectedExpanded() {
        if (root.selection === "music") {
            NowPlaying.transport("toggle");
            return true;
        }
        if (root.selection === "train") {
            root.openTrainRequested();
            return true;
        }
        if (root.selection === "timer") {
            if (TimerService.timerRunning)
                root.timerPinnedPaused = true;
            TimerService.toggleTimer();
            return true;
        }
        return listview.toggleSelectedExpanded();
    }

    function deleteSelected() {
        if (root.selection === "music")
            return true;
        if (root.selection === "train") {
            Transit.clearPin();
            return true;
        }
        if (root.selection === "timer") {
            root.timerPinnedPaused = false;
            TimerService.resetTimer();
            return true;
        }
        return listview.deleteSelected();
    }

    Flickable {
        id: live
        onHeightChanged: Qt.callLater(root.revealSelection)
        onContentHeightChanged: Qt.callLater(root.revealSelection)
        anchors.left: parent.left
        anchors.right: parent.right
        height: Math.max(0, Math.min(root.liveHeight, statusRow.y - (listview.count ? 48 : 0)))
        contentHeight: root.liveHeight
        contentWidth: width
        clip: true
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds

        // Fixed live items share a scroll area only when the panel is unusually short.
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
            readonly property bool selected: root.selectionActive && root.selection === "timer"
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
                            root.selection = "timer";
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

        Rectangle {
            id: trainNotice
            objectName: "pinnedTrainNotification"
            readonly property var pin: Transit.pinnedDeparture
            readonly property bool selected: root.selectionActive && root.selection === "train"
            readonly property color accent: pin ? Transit.statusColor(pin) : Appearance.colors.colSubtext
            visible: root.showTrainNotice
            y: root.showTimerNotice ? timerNotice.implicitHeight + 6 : 0
            width: live.width
            implicitHeight: 77
            radius: Appearance.rounding.verysmall
            color: selected ? "transparent" : ColorUtils.transparentize(Appearance.colors.colPrimary, trainMouse.containsMouse ? 0.87 : 0.94)
            border.width: selected ? 0 : 1
            border.color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.78)
            SelectionHighlight { visible: trainNotice.selected }
            MouseArea {
                id: trainMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.openTrainRequested()
            }
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 5
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 7
                    LineChip {
                        line: trainNotice.pin?.line ?? ""
                        mode: trainNotice.pin?.mode ?? "train"
                    }
                    StyledText {
                        Layout.maximumWidth: 140
                        elide: Text.ElideRight
                        text: trainNotice.pin?.destination ?? ""
                        font.weight: Font.Bold
                        font.strikeout: !!trainNotice.pin?.cancelled
                    }
                    MaterialSymbol {
                        text: "keep"
                        fill: 1
                        iconSize: 16
                        color: Appearance.colors.colPrimary
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Pinned")
                        elide: Text.ElideRight
                        color: Appearance.colors.colPrimary
                        font.pixelSize: Appearance.font.pixelSize.smaller
                    }
                    StyledText {
                        visible: !trainNotice.pin?.cancelled
                        text: trainNotice.pin ? TransitData.until(TransitData.departureTime(trainNotice.pin), Transit.now) : ""
                        color: trainNotice.accent
                        font.pixelSize: Appearance.font.pixelSize.large
                        font.weight: Font.Bold
                    }
                    RippleButton {
                        objectName: "unpinDeparture"
                        implicitWidth: 26
                        implicitHeight: 24
                        onClicked: Transit.clearPin()
                        contentItem: MaterialSymbol {
                            text: "close"
                            horizontalAlignment: Text.AlignHCenter
                            iconSize: 17
                        }
                        StyledToolTip { text: Translation.tr("Unpin train") }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: trainNotice.pin ? Transit.stopText(trainNotice.pin) : ""
                        font.pixelSize: Appearance.font.pixelSize.smallie
                        color: trainNotice.pin?.platformChanged ? Appearance.colors.colError : Appearance.colors.colSubtext
                    }
                    StyledText {
                        text: trainNotice.pin ? Transit.timeText(trainNotice.pin) + "   " + Transit.statusText(trainNotice.pin) : ""
                        font.pixelSize: Appearance.font.pixelSize.smallie
                        color: trainNotice.accent
                    }
                }
            }
        }

        NowPlayingCard {
            id: musicNotice
            objectName: "nowPlayingNotification"
            compact: true
            visible: NowPlaying.available
            selected: root.selectionActive && root.selection === "music"
            width: live.width
            y: trainNotice.y + (root.showTrainNotice ? trainNotice.height + 6 : 0)
            onInteracted: {
                root.selection = "music";
                root.focusRequested();
            }
            onOpenRequested: root.openMusicRequested()
        }
    }

    NotificationListView { // Scrollable window
        id: listview
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: live.bottom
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
        selectionActive: root.selectionActive && root.selection === "list"
        onItemInteracted: {
            root.selection = "list";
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
            showShortcutHints: root.showShortcutHints && !(root.selectionActive && root.selection === "music")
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
