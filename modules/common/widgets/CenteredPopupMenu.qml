pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: root

    property bool open: false
    property string layerNamespace: "quickshell:launcher"
    property string placeholderText: "Search..."
    property string headerIcon: "search"
    property string emptyText: "No results"
    property int popupWidth: 620
    property int popupHeight: 430
    property var items: []
    property string searchText: ""
    property bool showSelectionIndicator: false

    signal itemActivated(var item)
    signal dismissed()

    Loader {
        id: popupLoader
        active: root.open

        sourceComponent: PanelWindow {
            id: panelWindow

            screen: Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? null
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: root.layerNamespace
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: MenuFocus.keyboardFocus(panelWindow)
            color: "transparent"

            implicitWidth: root.popupWidth
            implicitHeight: root.popupHeight

            mask: Region {
                item: card
            }

            Component.onCompleted: {
                root.searchText = "";
                MenuFocus.push(panelWindow);
                GlobalFocusGrab.addDismissable(panelWindow);
                Qt.callLater(() => {
                    searchInput.forceActiveFocus();
                });
            }

            Component.onDestruction: {
                MenuFocus.remove(panelWindow);
                GlobalFocusGrab.removeDismissable(panelWindow);
                root.searchText = "";
            }

            Connections {
                target: GlobalFocusGrab
                function onDismissed() {
                    root.dismissed();
                }
            }

            // Hovering selects a row only after the pointer has moved: the menu opening, the results
            // changing or the list scrolling under a resting pointer also "enters" rows. The first
            // position only says where the pointer rests, and the same goes for those while the
            // compositor's opening animation still moves the menu under it.
            property var pointerRest: null
            property bool settled: false
            Timer {
                running: true
                interval: 300
                onTriggered: panelWindow.settled = true
            }
            function hoverRow(index, position) {
                const rest = panelWindow.pointerRest;
                panelWindow.pointerRest = position;
                if (panelWindow.settled && rest && (rest.x !== position.x || rest.y !== position.y))
                    listView.currentIndex = index;
            }

            function moveSelection(delta) {
                if (listView.count <= 0)
                    return;
                let next = (listView.currentIndex + delta) % listView.count;
                if (next < 0)
                    next += listView.count;
                listView.currentIndex = next;
                listView.positionViewAtIndex(next, ListView.Contain);
            }

            function activateCurrent() {
                if (listView.count <= 0)
                    return;
                const idx = Math.max(0, Math.min(listView.currentIndex, listView.count - 1));
                const entry = root.items[idx];
                if (entry)
                    root.itemActivated(entry);
            }

            function completeCurrent() {
                if (listView.count <= 0)
                    return false;
                const idx = Math.max(0, Math.min(listView.currentIndex, listView.count - 1));
                const entry = root.items[idx];
                if (entry && entry.completeText) {
                    searchInput.text = entry.completeText;
                    searchInput.cursorPosition = searchInput.text.length;
                    return true;
                }
                return false;
            }

            Rectangle {
                id: card
                anchors.fill: parent
                radius: Appearance.rounding.normal
                color: Appearance.colors.colMenuBackground
                border.width: 1
                border.color: Appearance.colors.colMenuBorder
                clip: true

                // Fixed-height Rofi-style input bar at the top (darker chrome like HyprFM top bar)
                Rectangle {
                    id: searchHeader
                    anchors {
                        top: parent.top
                        left: parent.left
                        right: parent.right
                        topMargin: 1
                        leftMargin: 1
                        rightMargin: 1
                    }
                    height: 46
                    topLeftRadius: Math.max(0, card.radius - 1)
                    topRightRadius: Math.max(0, card.radius - 1)
                    bottomLeftRadius: 0
                    bottomRightRadius: 0
                    color: Appearance.colors.colMenuChromeOverlay

                    RowLayout {
                        anchors {
                            fill: parent
                            leftMargin: 14
                            rightMargin: 12
                        }
                        spacing: 10

                        MaterialSymbol {
                            Layout.alignment: Qt.AlignVCenter
                            text: root.headerIcon
                            iconSize: 20
                            color: Appearance.colors.colPrimary
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                visible: searchInput.text.length === 0
                                text: root.placeholderText
                                color: Appearance.colors.colSubtext
                                font.pixelSize: Appearance.font.pixelSize.normal
                            }

                            TextInput {
                                id: searchInput
                                objectName: "popupSearchInput"
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.right: parent.right
                                color: Appearance.colors.colOnLayer0
                                selectionColor: Appearance.colors.colPrimaryContainer
                                selectedTextColor: Appearance.colors.colOnPrimaryContainer
                                font.family: Appearance.font.family.main
                                font.pixelSize: Appearance.font.pixelSize.normal
                                clip: true
                                focus: true

                                onTextChanged: {
                                    root.searchText = text;
                                    listView.currentIndex = 0;
                                    if (listView.count > 0)
                                        listView.positionViewAtBeginning();
                                }

                                Keys.onPressed: event => {
                                    if (event.key === Qt.Key_Escape) {
                                        root.dismissed();
                                        event.accepted = true;
                                    } else if (event.key === Qt.Key_U && (event.modifiers & Qt.ControlModifier)) {
                                        searchInput.text = "";
                                        event.accepted = true;
                                    } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab || (event.key === Qt.Key_N && (event.modifiers & Qt.ControlModifier))) {
                                        panelWindow.moveSelection(1);
                                        event.accepted = true;
                                    } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Backtab || (event.key === Qt.Key_P && (event.modifiers & Qt.ControlModifier))) {
                                        panelWindow.moveSelection(-1);
                                        event.accepted = true;
                                    } else if (event.key === Qt.Key_PageDown) {
                                        panelWindow.moveSelection(8);
                                        event.accepted = true;
                                    } else if (event.key === Qt.Key_PageUp) {
                                        panelWindow.moveSelection(-8);
                                        event.accepted = true;
                                    } else if (event.key === Qt.Key_Home && (event.modifiers & Qt.ControlModifier)) {
                                        listView.currentIndex = 0;
                                        listView.positionViewAtBeginning();
                                        event.accepted = true;
                                    } else if ((event.key === Qt.Key_L && (event.modifiers & Qt.ControlModifier)) || (event.key === Qt.Key_Right && searchInput.cursorPosition === searchInput.text.length)) {
                                        if (panelWindow.completeCurrent())
                                            event.accepted = true;
                                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                        panelWindow.activateCurrent();
                                        event.accepted = true;
                                    }
                                }
                            }
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignVCenter
                            text: `${listView.count}`
                            color: Appearance.colors.colSubtext
                            font.pixelSize: Appearance.font.pixelSize.smaller
                        }

                        RippleButton {
                            Layout.alignment: Qt.AlignVCenter
                            visible: searchInput.text.length > 0
                            implicitWidth: 26
                            implicitHeight: 26
                            buttonRadius: Appearance.rounding.full
                            colBackground: "transparent"
                            colBackgroundHover: Appearance.colors.colLayer1Hover
                            onClicked: {
                                searchInput.text = "";
                                searchInput.forceActiveFocus();
                            }
                            contentItem: MaterialSymbol {
                                anchors.centerIn: parent
                                text: "close"
                                iconSize: 16
                                color: Appearance.colors.colSubtext
                            }
                        }
                    }
                }

                // Divider
                Rectangle {
                    id: divider
                    anchors {
                        top: searchHeader.bottom
                        left: parent.left
                        right: parent.right
                        leftMargin: 10
                        rightMargin: 10
                    }
                    height: 1
                    color: Appearance.colors.colOutlineVariant
                }

                // Scrollable Rofi-style list
                Item {
                    id: listContainer
                    anchors {
                        top: divider.bottom
                        bottom: parent.bottom
                        left: parent.left
                        right: parent.right
                        topMargin: 6
                        bottomMargin: 6
                        leftMargin: 6
                        rightMargin: 6
                    }

                    ListView {
                        id: listView
                        objectName: "popupResultList"
                        anchors.fill: parent
                        clip: true
                        spacing: 2
                        boundsBehavior: Flickable.StopAtBounds
                        currentIndex: 0
                        model: root.items

                        ScrollBar.vertical: ScrollBar {
                            policy: ScrollBar.AsNeeded
                            width: 4
                        }

                        delegate: Item {
                            id: rowDelegate
                            required property var modelData
                            required property int index
                            readonly property bool isSelected: listView.currentIndex === index

                            width: listView.width - 6
                            height: 36

                            Rectangle {
                                anchors.fill: parent
                                radius: Appearance.rounding.small
                                color: rowDelegate.isSelected
                                    ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.84)
                                    : (rowMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent")

                                // Left accent strip on selected item
                                Rectangle {
                                    visible: rowDelegate.isSelected
                                    anchors {
                                        left: parent.left
                                        top: parent.top
                                        bottom: parent.bottom
                                        topMargin: 6
                                        bottomMargin: 6
                                    }
                                    width: 3
                                    radius: 2
                                    color: Appearance.colors.colPrimaryContainer
                                }

                                RowLayout {
                                    anchors {
                                        fill: parent
                                        leftMargin: 12
                                        rightMargin: 10
                                    }
                                    spacing: 10

                                    // Fixed 22x22 icon slot so native PNG sizes never blow up RowLayout
                                    Item {
                                        Layout.alignment: Qt.AlignVCenter
                                        Layout.preferredWidth: 22
                                        Layout.preferredHeight: 22
                                        visible: !!(rowDelegate.modelData?.icon || rowDelegate.modelData?.materialIcon)

                                        IconImage {
                                            anchors.fill: parent
                                            visible: !!(rowDelegate.modelData?.icon)
                                            source: rowDelegate.modelData?.icon ?? ""
                                        }

                                        MaterialSymbol {
                                            anchors.centerIn: parent
                                            visible: !(rowDelegate.modelData?.icon) && !!(rowDelegate.modelData?.materialIcon)
                                            text: rowDelegate.modelData?.materialIcon ?? ""
                                            iconSize: 19
                                            color: Appearance.colors.colPrimary
                                        }
                                    }

                                    StyledText {
                                        Layout.alignment: Qt.AlignVCenter
                                        Layout.maximumWidth: rowDelegate.width * 0.55
                                        text: rowDelegate.modelData?.title ?? ""
                                        font.pixelSize: Appearance.font.pixelSize.normal
                                        font.weight: rowDelegate.isSelected ? Font.Bold : Font.Normal
                                        color: Appearance.colors.colOnLayer0
                                        elide: Text.ElideRight
                                    }

                                    StyledText {
                                        Layout.alignment: Qt.AlignVCenter
                                        Layout.fillWidth: true
                                        visible: !!(rowDelegate.modelData?.subtitle)
                                        text: rowDelegate.modelData?.subtitle ?? ""
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: Appearance.colors.colSubtext
                                        elide: Text.ElideRight
                                    }

                                    Item {
                                        Layout.fillWidth: !(rowDelegate.modelData?.subtitle)
                                    }

                                    StyledText {
                                        Layout.alignment: Qt.AlignVCenter
                                        visible: !!(rowDelegate.modelData?.badge)
                                        text: rowDelegate.modelData?.badge ?? ""
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        font.weight: Font.Medium
                                        color: Appearance.colors.colPrimary
                                    }

                                    Item {
                                        Layout.alignment: Qt.AlignVCenter
                                        Layout.preferredWidth: 20
                                        Layout.preferredHeight: 20
                                        visible: root.showSelectionIndicator

                                        MaterialSymbol {
                                            anchors.centerIn: parent
                                            visible: rowDelegate.isSelected
                                            text: "keyboard_return"
                                            iconSize: 20
                                            color: Appearance.colors.colPrimary
                                        }
                                    }
                                }

                                MouseArea {
                                    id: rowMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onEntered: panelWindow.hoverRow(rowDelegate.index, rowMouse.mapToItem(listContainer, rowMouse.mouseX, rowMouse.mouseY))
                                    onPositionChanged: mouse => panelWindow.hoverRow(rowDelegate.index, rowMouse.mapToItem(listContainer, mouse.x, mouse.y))
                                    onClicked: root.itemActivated(rowDelegate.modelData)
                                }
                            }
                        }
                    }

                    StyledText {
                        anchors.centerIn: parent
                        visible: listView.count === 0
                        text: root.emptyText
                        color: Appearance.colors.colSubtext
                        font.pixelSize: Appearance.font.pixelSize.normal
                    }
                }
            }
        }
    }
}
