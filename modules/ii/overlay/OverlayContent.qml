import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.common.widgets.widgetCanvas

Item {
    id: root
    focus: true
    readonly property bool usePasswordChars: !PolkitService.flow?.responseVisible ?? true

    // Keyboard: the focused widget gets each key first (its own keys, leaving a mode with Esc);
    // the rest are the overlay's: number keys focus (and open) a widget, Tab cycles the open ones,
    // p pins, c makes a pinned widget clickable, x closes the widget, ? the hints, Esc the overlay.
    readonly property list<string> openWidgets: OverlayContext.availableWidgets.map(w => w.identifier)
        .filter(id => Persistent.states.overlay.open.includes(id))
    readonly property var focusedItem: OverlayContext.widget(OverlayContext.focusedWidget)
    readonly property var visibleParts: [taskbar, hintBar, ...OverlayContext.widgetItems].filter(part => part?.visible)

    function focusWidget(identifier) {
        if (!Persistent.states.overlay.open.includes(identifier))
            Persistent.states.overlay.open = [...Persistent.states.overlay.open, identifier];
        OverlayContext.focusedWidget = identifier;
    }
    function ensureFocusedWidget() {
        if (!root.openWidgets.includes(OverlayContext.focusedWidget))
            OverlayContext.focusedWidget = root.openWidgets[0] ?? "";
    }
    onOpenWidgetsChanged: ensureFocusedWidget()
    Connections {
        target: GlobalStates
        function onOverlayOpenChanged() {
            if (GlobalStates.overlayOpen) {
                root.ensureFocusedWidget();
                root.forceActiveFocus();
            }
        }
    }
    Connections {
        target: OverlayContext
        function onRequestKeyFocus() {
            root.forceActiveFocus();
        }
    }

    readonly property var globalHints: [
        { keys: [`1-${Math.min(9, OverlayContext.availableWidgets.length)}`], label: Translation.tr("Widget (again: close)") },
        { keys: ["Tab"], label: Translation.tr("Next") },
        { keys: ["p"], label: Translation.tr("Pin") },
        { keys: ["c"], label: Translation.tr("Clickable when pinned") },
        { keys: ["x"], label: Translation.tr("Close widget") },
        { keys: ["?"], label: Translation.tr("Hints") },
        { keys: ["Esc"], label: Translation.tr("Close") },
    ]

    // A short message in the hint bar's place (why a widget did not close)
    property string notice: ""
    function showNotice(text) {
        root.notice = text;
        noticeTimer.restart();
    }
    Timer {
        id: noticeTimer
        interval: 2500
        onTriggered: root.notice = ""
    }

    Keys.onPressed: event => root.handleKey(event)
    function handleKey(event) {
        const widget = root.focusedItem;
        if (widget) {
            event.accepted = false;
            widget.keyPressed(event);
            if (event.accepted)
                return;
        }
        event.accepted = true;
        const plain = !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier));
        const number = event.key - Qt.Key_0;
        if (event.key === Qt.Key_Escape) {
            GlobalStates.overlayOpen = false;
        } else if (plain && number >= 1 && number <= 9 && number <= OverlayContext.availableWidgets.length) {
            const identifier = OverlayContext.availableWidgets[number - 1].identifier;
            if (widget && OverlayContext.focusedWidget === identifier) { // Again: close it, unless it should stay
                if (widget.closeBlocker)
                    root.showNotice(widget.closeBlocker);
                else
                    widget.close();
            } else {
                root.focusWidget(identifier);
            }
        } else if ((event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) && root.openWidgets.length > 0) {
            const step = event.key === Qt.Key_Backtab ? root.openWidgets.length - 1 : 1;
            const index = root.openWidgets.indexOf(OverlayContext.focusedWidget);
            OverlayContext.focusedWidget = root.openWidgets[(Math.max(index, 0) + step) % root.openWidgets.length];
        } else if (event.key === Qt.Key_Question) {
            Persistent.states.overlay.showHints = !Persistent.states.overlay.showHints;
        } else if (plain && widget && event.key === Qt.Key_P) {
            widget.togglePinned();
        } else if (plain && widget && event.key === Qt.Key_C && widget.pinned) {
            widget.toggleClickthrough();
        } else if (plain && widget && event.key === Qt.Key_X) {
            widget.close();
        } else {
            event.accepted = false;
        }
    }

    property real initScale: Config.options.overlay.openingZoomAnimation ? 1.08 : 1.000001
    scale: initScale
    Component.onCompleted: {
        root.ensureFocusedWidget();
        scale = 1
    }
    Behavior on scale {
        animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(this)
    }

    Rectangle {
        id: bg
        anchors.fill: parent
        color: ColorUtils.transparentize(Appearance.m3colors.m3scrim, 0.86)
        visible: Config.options.overlay.darkenScreen && opacity > 0
        opacity: (GlobalStates.overlayOpen && root.scale !== initScale) ? 1 : 0
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }
    }

    WidgetCanvas {
        anchors.fill: parent
        onClicked: GlobalStates.overlayOpen = false

        OverlayTaskbar {
            id: taskbar
            anchors {
                horizontalCenter: parent.horizontalCenter
                top: parent.top
                topMargin: 50
            }
        }

        // The hint rows of every open widget, unseen: the area the widgets keep out of is as wide as the
        // widest, so it does not change when another widget gets the keyboard
        Item {
            id: hintMeasure
            opacity: 0 // Not visible: false, a Row leaves out invisible children
            property real widest: 0
            function measure() {
                let widest = 0;
                for (let i = 0; i < children.length; i++)
                    widest = Math.max(widest, children[i].implicitWidth ?? 0);
                hintMeasure.widest = widest;
            }
            Repeater {
                model: [null, ...OverlayContext.widgetItems]
                delegate: HintRow {
                    required property var modelData
                    hints: [...(modelData?.keyHints ?? []), ...root.globalHints]
                    onImplicitWidthChanged: Qt.callLater(hintMeasure.measure)
                    Component.onCompleted: Qt.callLater(hintMeasure.measure)
                    Component.onDestruction: Qt.callLater(hintMeasure.measure)
                }
            }
        }

        Rectangle { // Keyboard hints: the focused widget's, then the overlay's
            id: hintBar
            readonly property bool shown: GlobalStates.overlayOpen && Persistent.states.overlay.showHints
            anchors {
                horizontalCenter: parent.horizontalCenter
                bottom: parent.bottom
                bottomMargin: 40
            }
            visible: shown
            width: Math.min(hintFlow.implicitWidth + 24, parent.width - 80)
            height: hintFlow.implicitHeight + 16
            clip: true
            radius: Appearance.rounding.normal
            color: Appearance.colors.colMenuBackground
            border.color: Appearance.colors.colMenuBorder
            border.width: 1
            HintRow {
                id: hintFlow
                anchors.centerIn: parent
                visible: root.notice === ""
                hints: [...(root.focusedItem?.keyHints ?? []), ...root.globalHints]
            }
            StyledText {
                anchors.centerIn: parent
                visible: root.notice !== ""
                text: root.notice
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colOnLayer1
            }
        }
        Binding { // Widgets keep 8 px away from the bar at its widest
            target: OverlayContext
            property: "reservedArea"
            value: {
                if (!hintBar.shown)
                    return Qt.rect(0, 0, 0, 0);
                const width = Math.min(Math.max(hintFlow.implicitWidth, hintMeasure.widest) + 24, hintBar.parent.width - 80) + 16;
                return Qt.rect(Math.round((hintBar.parent.width - width) / 2), hintBar.y - 8, width, hintBar.height + 16);
            }
        }

        Repeater {
            // In the fixed order of availableWidgets, so rows are only added and removed. A row that the
            // model updated in place would keep its widget but get another one's identifier.
            model: ScriptModel {
                values: OverlayContext.availableWidgets.filter(widget => Persistent.states.overlay.open.includes(widget.identifier))
                objectProp: "identifier"
            }
            delegate: OverlayWidgetDelegateChooser {
                
            }
        }
    }

    component HintRow: Row {
        property var hints: []
        spacing: 14
        Repeater {
            model: parent.hints
            delegate: Row {
                required property var modelData
                spacing: 4
                Repeater {
                    model: modelData.keys
                    delegate: KeyboardKey {
                        required property string modelData
                        anchors.verticalCenter: parent.verticalCenter
                        key: modelData
                        pixelSize: Appearance.font.pixelSize.smallest
                    }
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    leftPadding: 2
                    text: modelData.label
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnLayer1
                }
            }
        }
    }
}
