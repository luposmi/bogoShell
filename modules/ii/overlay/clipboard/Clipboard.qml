pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.overlay

/**
 * Clipboard history (cliphist). Enter copies the selected entry and closes the overlay; / searches.
 */
StyledOverlayWidget {
    id: root
    minimumWidth: 340
    minimumHeight: 240

    property string search: ""
    property bool searching: false
    closeBlocker: root.deleteArmed ? Translation.tr("Confirm or cancel deleting the entry first") : ""
    property bool deleteArmed: false
    property int selectedIndex: 0
    readonly property list<string> shown: (root.search ? Cliphist.fuzzyQuery(root.search) : Cliphist.entries).slice(0, 100)
    readonly property string selected: root.shown[Math.min(root.selectedIndex, root.shown.length - 1)] ?? ""

    keyHints: root.searching ? [
        { keys: ["↑", "↓"], label: Translation.tr("Select") },
        { keys: ["↵"], label: Translation.tr("Copy") },
        { keys: ["Esc"], label: Translation.tr("End search") },
    ] : root.deleteArmed ? [
        { keys: ["d"], label: Translation.tr("Confirm delete") },
        { keys: ["Esc"], label: Translation.tr("Cancel") },
    ] : [
        { keys: ["j", "k"], label: Translation.tr("Select") },
        { keys: ["↵"], label: Translation.tr("Copy") },
        { keys: ["/"], label: Translation.tr("Search") },
        { keys: ["d", "d"], label: Translation.tr("Delete") },
    ]

    onVisibleChanged: if (visible) Cliphist.refresh()
    Connections {
        target: GlobalStates
        function onOverlayOpenChanged() {
            if (!GlobalStates.overlayOpen && root.searching) {
                root.searching = false;
                root.search = "";
                searchInput.text = "";
            }
            root.deleteArmed = false;
        }
    }
    Component.onCompleted: Cliphist.refresh()
    onSearchChanged: root.selectedIndex = 0

    function select(index) {
        root.selectedIndex = Math.max(0, Math.min(index, root.shown.length - 1));
        root.deleteArmed = false;
        list.positionViewAtIndex(root.selectedIndex, ListView.Contain);
    }
    function copySelected() {
        if (!root.selected)
            return;
        Cliphist.copy(root.selected);
        GlobalStates.overlayOpen = false;
    }
    function startSearch() {
        root.searching = true;
        searchInput.forceActiveFocus();
    }
    function endSearch() {
        root.searching = false;
        root.search = "";
        searchInput.text = "";
        OverlayContext.requestKeyFocus();
    }

    // Keys while the search field does not have the keyboard
    onKeyPressed: event => {
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier))
            return;
        if (root.deleteArmed && event.key === Qt.Key_Escape) {
            root.deleteArmed = false;
        } else if (event.key === Qt.Key_D && !(event.modifiers & Qt.ShiftModifier)) {
            if (root.deleteArmed) {
                Cliphist.deleteEntry(root.selected);
                root.deleteArmed = false;
            } else if (root.selected) {
                root.deleteArmed = true;
            }
        } else if (event.key === Qt.Key_J || event.key === Qt.Key_Down) {
            root.select(root.selectedIndex + 1);
        } else if (event.key === Qt.Key_K || event.key === Qt.Key_Up) {
            root.select(root.selectedIndex - 1);
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.copySelected();
        } else if (event.key === Qt.Key_Slash) {
            root.startSearch();
        } else {
            return;
        }
        event.accepted = true;
    }

    // "1234\t[[ binary data 33 KiB png 1920x1080 ]]" → { image, text }
    function describe(entry) {
        const content = entry.replace(/^\s*\d+\t/, "");
        const image = /\[\[.*binary data\s+(\S+\s+\S+)\s+(\w+)\s+(\d+x\d+).*\]\]/.exec(content);
        if (image)
            return { image: true, text: Translation.tr("Image · %1 · %2 · %3").arg(image[2].toUpperCase()).arg(image[3]).arg(image[1]) };
        const lines = content.split("\n");
        const first = lines.find(line => line.trim() !== "") ?? "";
        return { image: false, text: first.trim() + (lines.length > 1 ? `  (+${lines.length - 1})` : "") };
    }

    contentItem: OverlayBackground {
        radius: root.contentRadius
        property real padding: 6
        ColumnLayout {
            anchors {
                fill: parent
                margins: parent.padding
            }
            spacing: 6

            Rectangle { // Search
                Layout.fillWidth: true
                implicitHeight: 34
                radius: Appearance.rounding.verysmall
                color: Appearance.colors.colMenuChromeOverlay
                border.width: root.searching ? 1 : 0
                border.color: Appearance.colors.colPrimary
                RowLayout {
                    anchors {
                        fill: parent
                        leftMargin: 8
                        rightMargin: 8
                    }
                    spacing: 6
                    MaterialSymbol {
                        text: "search"
                        iconSize: 18
                        color: Appearance.colors.colSubtext
                    }
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: searchInput.text.length === 0
                            text: root.searching ? Translation.tr("Search the clipboard") : Translation.tr("/ to search")
                            color: Appearance.colors.colSubtext
                            font.pixelSize: Appearance.font.pixelSize.smaller
                        }
                        StyledTextInput {
                            id: searchInput
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            clip: true
                            onTextChanged: root.search = text
                            onActiveFocusChanged: if (activeFocus) root.searching = true
                            Keys.onPressed: event => {
                                if (event.key === Qt.Key_Escape) {
                                    root.endSearch();
                                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                    root.copySelected();
                                } else if (event.key === Qt.Key_Down || (event.key === Qt.Key_N && (event.modifiers & Qt.ControlModifier))) {
                                    root.select(root.selectedIndex + 1);
                                } else if (event.key === Qt.Key_Up || (event.key === Qt.Key_P && (event.modifiers & Qt.ControlModifier))) {
                                    root.select(root.selectedIndex - 1);
                                } else {
                                    return;
                                }
                                event.accepted = true;
                            }
                        }
                    }
                }
            }

            ListView {
                id: list
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 1
                model: root.shown
                delegate: Rectangle {
                    id: row
                    required property string modelData
                    required property int index
                    readonly property bool isSelected: index === root.selectedIndex
                    readonly property bool armed: isSelected && root.deleteArmed
                    readonly property var description: root.describe(modelData)
                    width: ListView.view.width
                    implicitHeight: 32
                    radius: Appearance.rounding.verysmall
                    color: "transparent"

                    SelectionHighlight {
                        visible: row.isSelected
                        focused: root.keyboardFocused
                        accent: row.armed ? Appearance.colors.colError : Appearance.colors.colPrimary
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.select(row.index)
                        onDoubleClicked: {
                            root.select(row.index);
                            root.copySelected();
                        }
                    }

                    RowLayout {
                        anchors {
                            fill: parent
                            leftMargin: 8
                            rightMargin: 8
                        }
                        spacing: 8
                        MaterialSymbol {
                            text: row.description.image ? "image" : "notes"
                            iconSize: 18
                            color: Appearance.colors.colSubtext
                        }
                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            textFormat: Text.PlainText
                            text: row.armed ? Translation.tr("d again: delete this entry") : row.description.text
                            color: row.armed ? Appearance.colors.colError : Appearance.colors.colOnLayer1
                        }
                    }
                }
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                visible: root.shown.length === 0
                text: root.search ? Translation.tr("Nothing matches") : Translation.tr("The clipboard history is empty")
                color: Appearance.colors.colSubtext
            }
        }
    }
}
