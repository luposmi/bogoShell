pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Pipewire

WindowDialog {
    id: root
    property bool isSink: true
    property int tabIndex: isSink ? 0 : 1
    readonly property bool showingOutput: tabIndex === 0
    readonly property var activeContent: showingOutput ? outputContent : inputContent
    readonly property var activeNode: showingOutput ? Pipewire.defaultAudioSink : Pipewire.defaultAudioSource
    readonly property string activeSubtitle: {
        const name = root.activeNode ? Audio.friendlyDeviceName(root.activeNode) : Translation.tr("No device");
        if (root.showingOutput) {
            const level = Audio.muted ? Translation.tr("Muted") : (Math.round((Audio.value || 0) * 100) + "%");
            return name + " · " + level;
        }
        const micMuted = Audio.source?.audio?.muted ?? false;
        const micVol = Audio.source?.audio?.volume ?? 0;
        const level = micMuted ? Translation.tr("Muted") : (Math.round(micVol * 100) + "%");
        return name + " · " + level;
    }

    backgroundHeight: 600
    contentMargins: 0
    contentSpacing: 0
    focus: true

    onShowChanged: {
        if (show) {
            root.tabIndex = root.isSink ? 0 : 1;
            outputContent.resetOnShow();
            inputContent.resetOnShow();
            Qt.callLater(() => root.forceActiveFocus());
        }
    }

    Keys.onPressed: event => {
        const hasMod = Boolean(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier));
        if (!hasMod && (event.key === Qt.Key_Left || event.key === Qt.Key_H || event.key === Qt.Key_Right || event.key === Qt.Key_L)) {
            root.tabIndex = (event.key === Qt.Key_Left || event.key === Qt.Key_H) ? 0 : 1;
            root.activeContent.syncSelectionToNodeId();
            event.accepted = true;
            return;
        }
        root.activeContent.handleKeyPressed(event);
    }

    // Dark chrome header matching ClockPopup
    Rectangle {
        Layout.fillWidth: true
        Layout.topMargin: 1
        Layout.leftMargin: 1
        Layout.rightMargin: 1
        implicitHeight: headerRow.implicitHeight + 16
        topLeftRadius: Math.max(0, root.dialogRadius - 1)
        topRightRadius: Math.max(0, root.dialogRadius - 1)
        bottomLeftRadius: 0
        bottomRightRadius: 0
        color: Appearance.colors.colMenuChromeOverlay

        RowLayout {
            id: headerRow
            anchors {
                fill: parent
                leftMargin: 12
                rightMargin: 8
                topMargin: 8
                bottomMargin: 8
            }
            spacing: 8

            MaterialSymbol {
                text: root.showingOutput ? "volume_up" : "mic"
                iconSize: 20
                color: Appearance.colors.colPrimary
                Layout.alignment: Qt.AlignVCenter
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 1
                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Audio")
                    font.pixelSize: Appearance.font.pixelSize.large
                    font.weight: Font.Bold
                    color: Appearance.colors.colOnLayer0
                    elide: Text.ElideRight
                }
                StyledText {
                    Layout.fillWidth: true
                    text: root.activeSubtitle
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                    elide: Text.ElideRight
                }
            }
        }

        Rectangle {
            anchors {
                left: parent.left
                right: parent.right
                bottom: parent.bottom
            }
            height: 1
            color: Appearance.colors.colOutlineVariant
        }
    }

    SecondaryTabBar {
        id: tabBar
        Layout.fillWidth: true
        Layout.leftMargin: 6
        Layout.rightMargin: 6
        currentIndex: root.tabIndex
        onCurrentIndexChanged: {
            if (root.tabIndex !== tabBar.currentIndex)
                root.tabIndex = tabBar.currentIndex;
            root.forceActiveFocus();
        }

        SecondaryTabButton {
            buttonIcon: "media_output"
            buttonText: Translation.tr("Output")
        }
        SecondaryTabButton {
            buttonIcon: "mic"
            buttonText: Translation.tr("Input")
        }
    }

    SwipeView {
        id: swipeView
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        currentIndex: root.tabIndex
        onCurrentIndexChanged: {
            if (root.tabIndex !== swipeView.currentIndex)
                root.tabIndex = swipeView.currentIndex;
        }

        Item {
            VolumeDialogContent {
                id: outputContent
                anchors {
                    fill: parent
                    margins: 10
                }
                isSink: true
                onRequestDismiss: root.dismiss()
            }
        }

        Item {
            VolumeDialogContent {
                id: inputContent
                anchors {
                    fill: parent
                    margins: 10
                }
                isSink: false
                onRequestDismiss: root.dismiss()
            }
        }
    }

    // Dark chrome footer matching ClockPopup
    Rectangle {
        Layout.fillWidth: true
        Layout.bottomMargin: 1
        Layout.leftMargin: 1
        Layout.rightMargin: 1
        implicitHeight: footerFlow.implicitHeight + 14
        topLeftRadius: 0
        topRightRadius: 0
        bottomLeftRadius: Math.max(0, root.dialogRadius - 1)
        bottomRightRadius: Math.max(0, root.dialogRadius - 1)
        color: Appearance.colors.colMenuChromeOverlay

        Rectangle {
            anchors {
                top: parent.top
                left: parent.left
                right: parent.right
            }
            height: 1
            color: Appearance.colors.colOutlineVariant
        }

        Flow {
            id: footerFlow
            anchors {
                left: parent.left
                right: parent.right
                verticalCenter: parent.verticalCenter
                leftMargin: 12
                rightMargin: 12
            }
            spacing: 5
            KeyHint {
                rightPadding: 7
                key: "← →"
                label: Translation.tr("Output/Input")
                pixelSize: Appearance.font.pixelSize.smaller
            }
            KeyHint {
                rightPadding: 7
                key: "Enter"
                label: Translation.tr("Activate")
                pixelSize: Appearance.font.pixelSize.smaller
            }
            KeyHint {
                key: Translation.tr("Type")
                label: Translation.tr("to filter")
                pixelSize: Appearance.font.pixelSize.smaller
            }
        }
    }
}
