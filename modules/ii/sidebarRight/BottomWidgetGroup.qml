pragma ComponentBehavior: Bound
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import qs.modules.ii.sidebarRight.calendar
import qs.modules.ii.sidebarRight.timer
import QtQuick
import QtQuick.Layouts

Rectangle {
    id: root
    radius: Appearance.rounding.small
    color: Appearance.colors.colMenuSection
    clip: true

    SectionTint {
        shown: focusFrame.shown
        radius: root.radius
    }

    SectionFocusFrame {
        id: focusFrame
        focused: root.focused && !root.dayViewOpen
        radius: root.radius
    }

    readonly property real baseHeight: 316
    // Room the notifications leave. A tab that can use it (wantedExtraHeight) grows into it.
    property real spareHeight: 0
    readonly property real extraHeight: {
        if (root.collapsed)
            return 0;
        const wanted = tabStack.item?.wantedExtraHeight ?? 0;
        if (tabStack.item?.fillSpareHeight)
            return root.spareHeight >= Math.min(120, wanted) ? root.spareHeight : 0;
        if (wanted <= root.spareHeight)
            return wanted;
        return root.spareHeight >= 120 ? root.spareHeight : 0;
    }
    implicitHeight: collapsed ? collapsedBottomWidgetGroupRow.implicitHeight : root.baseHeight + root.extraHeight
    property int selectedTab: Math.min(Persistent.states.sidebar.bottomGroup.tab, root.tabs.length - 1)
    property int previousIndex: -1
    property bool collapsed: Persistent.states.sidebar.bottomGroup.collapsed
    property bool dayViewOpen: false
    property bool weekViewOpen: false
    property bool showShortcutHints: false
    property bool showCalendarShortcutHints: false
    property bool focused: false
    property bool suppressTabSwitchAnim: false
    readonly property int weekViewColumns: dayViewLoader.item?.visibleDayCount ?? 5
    readonly property bool timerTabVisible: !root.collapsed && !root.dayViewOpen
        && (root.tabs[root.selectedTab]?.type === "timer")
    property date selectedDay: new Date()
    signal dayViewBackRequested()
    signal focusRequested()

    function openDayView(date) {
        if (date)
            root.selectedDay = new Date(date.getFullYear(), date.getMonth(), date.getDate());
        // Move focus to BottomWidgetGroup synchronously before hiding the clicked
        // CalendarDayButton so GlobalFocusGrab never sees activeFocus drop.
        root.forceActiveFocus();
        root.weekViewOpen = false;
        root.dayViewOpen = true;
    }

    function openWeekView(date) {
        if (date)
            root.selectedDay = new Date(date.getFullYear(), date.getMonth(), date.getDate());
        root.forceActiveFocus();
        root.weekViewOpen = true;
        root.dayViewOpen = true;
    }

    function closeDayView() {
        root.forceActiveFocus();
        root.weekViewOpen = false;
        root.dayViewOpen = false;
    }

    function selectTabByType(tabType) {
        for (let i = 0; i < root.tabs.length; i++) {
            if (root.tabs[i].type === tabType) {
                const alreadyVisible = !root.dayViewOpen && !root.collapsed && root.selectedTab === i;
                if (alreadyVisible)
                    return true;
                if (root.dayViewOpen)
                    root.closeDayView();
                if (root.collapsed)
                    root.setCollapsed(false);
                root.suppressTabSwitchAnim = true;
                root.selectedTab = i;
                Persistent.states.sidebar.bottomGroup.tab = i;
                root.suppressTabSwitchAnim = false;
                return true;
            }
        }
        return false;
    }

    function handleKey(event) {
        if (root.dayViewOpen || root.collapsed)
            return false;
        if (tabStack.item && typeof tabStack.item.handleKey === "function")
            return tabStack.item.handleKey(event);
        return false;
    }

    function exitFocusMode() {
        if (tabStack.item && typeof tabStack.item.exitFocusMode === "function")
            tabStack.item.exitFocusMode();
    }

    function handleExpandedCalendarKey(event) {
        const timeline = dayViewLoader.item;
        if (!timeline || (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)))
            return false;
        // G, then MMDD (or MDD): go to a day; GT: today. Any other key cancels and then does its usual thing.
        if (timeline.gotoMode) {
            if (event.key >= Qt.Key_0 && event.key <= Qt.Key_9 && !(event.modifiers & Qt.ShiftModifier)) {
                timeline.gotoDigit(String(event.key - Qt.Key_0));
                return true;
            }
            if (event.key === Qt.Key_Backspace) {
                timeline.gotoBackspace();
                return true;
            }
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                timeline.gotoConfirm();
                return true;
            }
            if (event.key === Qt.Key_T && event.modifiers === Qt.NoModifier) { // gt: go to today
                timeline.cancelGoto();
                timeline.jumpToToday();
                return true;
            }
            if (event.key === Qt.Key_Shift)
                return true;
            timeline.cancelGoto();
        }
        if (event.key === Qt.Key_G && event.modifiers === Qt.NoModifier) {
            if (!event.isAutoRepeat)
                timeline.startGoto();
            return true;
        }
        if (event.key === Qt.Key_S && event.modifiers === Qt.NoModifier) {
            if (!event.isAutoRepeat)
                timeline.toggleInspect();
            return true;
        }
        if (timeline.inspectMode) {
            const shift = Boolean(event.modifiers & Qt.ShiftModifier);
            switch (event.key) {
                case Qt.Key_J:
                case Qt.Key_Down:
                    if (shift)
                        timeline.scrollInspectedDetails(1);
                    else
                        timeline.inspectMove(0, 1);
                    return true;
                case Qt.Key_K:
                case Qt.Key_Up:
                    if (shift)
                        timeline.scrollInspectedDetails(-1);
                    else
                        timeline.inspectMove(0, -1);
                    return true;
                case Qt.Key_H:
                case Qt.Key_Left: timeline.inspectMove(-1, 0); return true;
                case Qt.Key_L:
                case Qt.Key_Right: timeline.inspectMove(1, 0); return true;
            }
        }
        switch (event.key) {
            case Qt.Key_H:
            case Qt.Key_Left: timeline.shiftDay(-1); return true;
            case Qt.Key_L:
            case Qt.Key_Right: timeline.shiftDay(1); return true;
            case Qt.Key_T:
                if (event.modifiers !== Qt.NoModifier)
                    return false;
                if (!event.isAutoRepeat)
                    timeline.toggleDueTasks();
                return true;
            default: return false;
        }
    }

    // Esc cancels a started "go to day" and leaves the calendar's inspect mode before closing the calendar itself
    function exitCalendarInspect() {
        const timeline = dayViewLoader.item;
        if (root.dayViewOpen && timeline?.gotoMode) {
            timeline.cancelGoto();
            return true;
        }
        if (!root.dayViewOpen || !timeline || !timeline.inspectMode)
            return false;
        timeline.exitInspect();
        return true;
    }

    function dismissActiveTabSubView() {
        if (tabStack.item && typeof tabStack.item.dismissSubView === "function")
            return tabStack.item.dismissSubView();
        return false;
    }
    property var tabs: [
        {
            "type": "calendar",
            "name": Translation.tr("Cal"),
            "shortcutKey": "c",
            "icon": "calendar_month",
            "widget": "calendar/CalendarWidget.qml"
        },
        {
            "type": "timer",
            "name": Translation.tr("Timer"),
            "shortcutKey": "t",
            "icon": "schedule",
            "widget": "timer/TimerWidget.qml"
        },
        {
            "type": "home",
            "name": Translation.tr("Home"),
            "shortcutKey": "h",
            "icon": "home",
            "widget": "home/HomeWidget.qml"
        },
    ]

    Behavior on implicitHeight {
        NumberAnimation {
            duration: Appearance.animation.elementMove.duration
            easing.type: Appearance.animation.elementMove.type
            easing.bezierCurve: Appearance.animation.elementMove.bezierCurve
        }
    }

    function setCollapsed(state) {
        Persistent.states.sidebar.bottomGroup.collapsed = state;
        if (collapsed) {
            bottomWidgetGroupRow.opacity = 0;
        } else {
            collapsedBottomWidgetGroupRow.opacity = 0;
        }
        collapseCleanFadeTimer.start();
    }

    Timer {
        id: collapseCleanFadeTimer
        interval: Appearance.animation.elementMove.duration / 2
        repeat: false
        onTriggered: {
            if (collapsed)
                collapsedBottomWidgetGroupRow.opacity = 1;
            else
                bottomWidgetGroupRow.opacity = 1;
        }
    }

    Keys.onPressed: event => {
        if (root.dayViewOpen)
            return;
        if ((event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp) && event.modifiers === Qt.ControlModifier) {
            if (event.key === Qt.Key_PageDown) {
                root.selectedTab = Math.min(root.selectedTab + 1, root.tabs.length - 1);
            } else if (event.key === Qt.Key_PageUp) {
                root.selectedTab = Math.max(root.selectedTab - 1, 0);
            }
            event.accepted = true;
        }
    }

    // The thing when collapsed
    RowLayout {
        id: collapsedBottomWidgetGroupRow
        opacity: (!root.dayViewOpen && collapsed) ? 1 : 0
        visible: !root.dayViewOpen && opacity > 0
        Behavior on opacity {
            NumberAnimation {
                id: collapsedBottomWidgetGroupRowFade
                duration: Appearance.animation.elementMove.duration / 2
                easing.type: Appearance.animation.elementMove.type
                easing.bezierCurve: Appearance.animation.elementMove.bezierCurve
            }
        }

        spacing: 10

        CalendarHeaderButton {
            Layout.margins: 6
            Layout.rightMargin: 0
            implicitWidth: 26
            implicitHeight: 26
            buttonRadius: Appearance.rounding.verysmall
            downAction: () => {
                root.setCollapsed(false);
            }
            contentItem: MaterialSymbol {
                text: "keyboard_arrow_up"
                iconSize: Appearance.font.pixelSize.larger
                horizontalAlignment: Text.AlignHCenter
                color: Appearance.colors.colOnLayer1
            }
        }

        StyledText {
            property int remainingTasks: Taskwarrior.activeTasks.length + Taskwarrior.todayTasks.length
            Layout.margins: 6
            Layout.leftMargin: 0
            text: Translation.tr("%1   •   %2 tasks").arg(DateTime.collapsedCalendarFormat).arg(remainingTasks)
            font.pixelSize: Appearance.font.pixelSize.small
            color: Appearance.colors.colOnLayer1
        }
    }

    function formattedTabLabel(label, key) {
        const text = String(label || "");
        if (!root.showShortcutHints || !key || key.length === 0)
            return text;
        const idx = text.toLowerCase().indexOf(key.toLowerCase());
        if (idx === -1)
            return StringUtils.escapeHtml(text);
        return StringUtils.escapeHtml(text.slice(0, idx))
            + "<u>" + StringUtils.escapeHtml(text.slice(idx, idx + 1)) + "</u>"
            + StringUtils.escapeHtml(text.slice(idx + 1));
    }

    // The thing when expanded
    RowLayout {
        id: bottomWidgetGroupRow

        opacity: (!root.dayViewOpen && !collapsed) ? 1 : 0
        visible: !root.dayViewOpen && opacity > 0
        Behavior on opacity {
            NumberAnimation {
                id: bottomWidgetGroupRowFade
                duration: Appearance.animation.elementMove.duration / 2
                easing.type: Appearance.animation.elementMove.type
                easing.bezierCurve: Appearance.animation.elementMove.bezierCurve
            }
        }

        anchors.fill: parent
        spacing: 8

        // Compact vertical desktop tab rail. The extra room above it belongs to the tab, over the full width.
        Rectangle {
            id: tabRail
            Layout.fillHeight: false
            Layout.preferredHeight: Math.min(parent.height, root.baseHeight)
            Layout.alignment: Qt.AlignBottom
            Layout.fillWidth: false
            implicitWidth: 58
            topLeftRadius: root.extraHeight > 0 ? 0 : root.radius
            bottomLeftRadius: root.radius
            topRightRadius: 0
            bottomRightRadius: 0
            color: Appearance.colors.colMenuChromeOverlay

            Rectangle {
                anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
                width: 1
                color: Appearance.colors.colOutlineVariant
            }

            // Collapse button
            CalendarHeaderButton {
                id: collapseButton
                anchors {
                    horizontalCenter: parent.horizontalCenter
                    horizontalCenterOffset: -0.5
                    top: parent.top
                    topMargin: 6
                }
                implicitWidth: 26
                implicitHeight: 26
                buttonRadius: Appearance.rounding.verysmall
                downAction: () => {
                    root.setCollapsed(true);
                }
                contentItem: MaterialSymbol {
                    text: "keyboard_arrow_down"
                    iconSize: Appearance.font.pixelSize.larger
                    horizontalAlignment: Text.AlignHCenter
                    color: Appearance.colors.colOnLayer1
                }
            }

            // Vertical tab buttons centered symmetrically below the collapse button
            Item {
                anchors {
                    left: parent.left
                    right: parent.right
                    rightMargin: 1
                    top: collapseButton.bottom
                    bottom: parent.bottom
                }

                ColumnLayout {
                    anchors {
                        left: parent.left
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                        leftMargin: 5
                        rightMargin: 5
                    }
                    spacing: 4

                    Repeater {
                        model: root.tabs
                        delegate: Item {
                            id: tabButton
                            required property int index
                            required property var modelData
                            readonly property bool active: root.selectedTab === index

                            Layout.fillWidth: true
                            implicitHeight: 46

                            Rectangle {
                                anchors.fill: parent
                                radius: Appearance.rounding.verysmall
                                color: !tabButton.active && tabMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"

                                Behavior on color {
                                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                                }
                            }
                            SectionTint { // As in SelectionHighlight
                                visible: tabButton.active
                                radius: Appearance.rounding.verysmall
                                fromLeft: true
                                strength: 0.25
                                endStrength: 0.07
                                reach: width
                            }

                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 1

                                MaterialSymbol {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: tabButton.modelData.icon
                                    iconSize: 22
                                    fill: tabButton.active ? 1 : 0
                                    color: tabButton.active ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                                }

                                StyledText {
                                    Layout.alignment: Qt.AlignHCenter
                                    text: root.formattedTabLabel(tabButton.modelData.name, tabButton.modelData.shortcutKey ?? "")
                                    textFormat: (root.showShortcutHints && (tabButton.modelData.shortcutKey ?? "").length > 0) ? Text.StyledText : Text.PlainText
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    font.weight: tabButton.active ? Font.Bold : Font.Normal
                                    color: tabButton.active ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer1
                                }
                            }

                            MouseArea {
                                id: tabMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onPressed: {
                                    root.selectedTab = tabButton.index;
                                    Persistent.states.sidebar.bottomGroup.tab = tabButton.index;
                                    root.focusRequested();
                                }
                            }
                        }
                    }
                }
            }
        }

        // Content area
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.rightMargin: 8
            // implicitHeight: tabStack.implicitHeight

            Loader {
                id: tabStack
                anchors.fill: parent
                anchors.bottomMargin: -anchors.topMargin

                Binding {
                    target: tabStack.item
                    property: "sectionFocused"
                    value: root.focused && !root.dayViewOpen
                    when: tabStack.item !== null && tabStack.item.sectionFocused !== undefined
                }

                Binding {
                    target: tabStack.item
                    property: "extraHeight"
                    value: root.extraHeight
                    when: tabStack.item?.extraHeight !== undefined
                }
                Binding {
                    target: tabStack.item
                    property: "monthHeight"
                    value: root.baseHeight
                    when: tabStack.item?.monthHeight !== undefined
                }
                Binding {
                    target: tabStack.item
                    property: "railWidth"
                    value: tabRail.width + bottomWidgetGroupRow.spacing
                    when: tabStack.item?.railWidth !== undefined
                }

                Component.onCompleted: {
                    tabStack.source = root.tabs[root.selectedTab].widget;
                }

                Connections {
                    target: root
                    function onSelectedTabChanged() {
                        if (root.currentTab > root.previousIndex)
                            tabSwitchBehavior.animation.down = true;
                        else if (root.currentTab < root.previousIndex)
                            tabSwitchBehavior.animation.down = false;
                        tabStack.source = root.tabs[root.selectedTab].widget;
                    }
                }

                Connections {
                    target: tabStack.item
                    ignoreUnknownSignals: true
                    function onDaySelected(selectedDate) {
                        root.openDayView(selectedDate);
                    }
                    function onWeekSelected(referenceDate) {
                        root.openWeekView(referenceDate);
                    }
                }

                Behavior on source {
                    id: tabSwitchBehavior
                    enabled: !root.suppressTabSwitchAnim
                    animation: TabSwitchAnim {
                        id: upAnim
                        down: true
                    }
                }
            }
        }
    }

    // Pass-through press detector so clicking inside the bottom widget selects it
    // for keyboard input without intercepting child buttons or scrollable lists.
    MouseArea {
        anchors.fill: parent
        z: 100
        enabled: !root.dayViewOpen && !root.collapsed
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onPressed: mouse => {
            root.focusRequested();
            mouse.accepted = false;
        }
    }

    // Expanded hourly calendar day view
    Loader {
        id: dayViewLoader
        active: root.dayViewOpen
        visible: active
        anchors {
            fill: parent
            margins: 12
        }
        sourceComponent: CalendarDayTimeline {
            objectName: "expandedCalendarTimeline"
            showShortcutHints: root.showCalendarShortcutHints
            selectedDate: root.selectedDay
            showBackButton: true
            showWeekToggle: true
            weekMode: root.weekViewOpen
            onWeekModeChanged: root.weekViewOpen = weekMode
            onBackRequested: root.dayViewBackRequested()
            onDateSelected: newDate => root.selectedDay = newDate
        }
    }

    component TabSwitchAnim: SequentialAnimation {
        id: switchAnim
        property bool down: false
        ParallelAnimation {
            PropertyAnimation {
                target: tabStack
                properties: "opacity"
                to: 0
                duration: Appearance.animation.elementMoveFast.duration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
            }
            PropertyAnimation {
                target: tabStack.anchors
                properties: "topMargin"
                to: 10 * (switchAnim.down ? -1 : 1)
                duration: Appearance.animation.elementMoveFast.duration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
            }
        }
        PropertyAction {
            target: tabStack
            property: "source"
            value: root.tabs[root.selectedTab].widget
        } // The source change happens here
        ParallelAnimation {
            PropertyAnimation {
                target: tabStack.anchors
                properties: "topMargin"
                from: 10 * -(switchAnim.down ? -1 : 1)
                to: 0
                duration: Appearance.animation.elementMoveFast.duration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animation.elementMoveEnter.bezierCurve
            }
            PropertyAnimation {
                target: tabStack
                properties: "opacity"
                to: 1
                duration: Appearance.animation.elementMoveFast.duration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Appearance.animation.elementMoveEnter.bezierCurve
            }
        }
        ScriptAction {
            script: {
                root.previousIndex = root.selectedTab;
            }
        }
    }
}
