import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts

// Confirms a selection-free screenshot: what kind was taken, of what, and a thumbnail
Item {
    id: root
    readonly property bool failed: Screenshot.lastError !== ""
    readonly property string kindName: {
        switch (Screenshot.lastKind) {
            case "window": return Translation.tr("Window screenshot");
            case "screen": return Translation.tr("Screen screenshot");
            case "all": return Translation.tr("All screens screenshot");
            default: return Translation.tr("Screenshot");
        }
    }
    readonly property string kindIcon: {
        switch (Screenshot.lastKind) {
            case "window": return "select_window";
            case "screen": return "desktop_windows";
            case "all": return "browse";
            default: return "screenshot_monitor";
        }
    }

    implicitWidth: card.implicitWidth + 2 * Appearance.sizes.elevationMargin
    implicitHeight: card.implicitHeight + 2 * Appearance.sizes.elevationMargin

    StyledRectangularShadow {
        target: card
    }
    Rectangle {
        id: card
        anchors.centerIn: parent
        radius: Appearance.rounding.normal
        color: root.failed ? Appearance.m3colors.m3errorContainer : Appearance.colors.colLayer0
        implicitWidth: Math.max(Appearance.sizes.osdWidth, row.implicitWidth + 24)
        implicitHeight: row.implicitHeight + 20

        RowLayout {
            id: row
            anchors.centerIn: parent
            spacing: 14

            // Thumbnail, letterboxed into a fixed box so tall windows and wide screens both fit
            Rectangle {
                visible: !root.failed
                Layout.preferredWidth: 120
                Layout.preferredHeight: 76
                radius: Appearance.rounding.small
                color: Appearance.colors.colLayer1
                clip: true
                Image {
                    anchors.fill: parent
                    anchors.margins: 3
                    source: Screenshot.lastPath ? `file://${Screenshot.lastPath}` : ""
                    sourceSize.height: 152
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    cache: false
                }
            }

            MaterialSymbol {
                visible: root.failed
                text: "error"
                iconSize: 30
                color: Appearance.m3colors.m3onErrorContainer
            }

            ColumnLayout {
                spacing: 2
                RowLayout {
                    spacing: 6
                    MaterialSymbol {
                        visible: !root.failed
                        text: root.kindIcon
                        iconSize: Appearance.font.pixelSize.large
                        color: Appearance.colors.colPrimary
                    }
                    StyledText {
                        text: root.kindName
                        font.pixelSize: Appearance.font.pixelSize.normal
                        font.weight: Font.DemiBold
                        color: root.failed ? Appearance.m3colors.m3onErrorContainer : Appearance.colors.colOnLayer0
                    }
                }
                StyledText {
                    Layout.maximumWidth: 260
                    elide: Text.ElideRight
                    text: root.failed ? Screenshot.lastError : Screenshot.lastLabel
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: root.failed ? Appearance.m3colors.m3onErrorContainer : Appearance.colors.colOnLayer0
                }
                StyledText {
                    visible: !root.failed
                    text: Translation.tr("Copied · saved to Screenshots")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }
        }
    }
}
