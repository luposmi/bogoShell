import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts

// An audio device was connected or disconnected: which one, and where sound goes now
Item {
    id: root
    readonly property var change: AudioDeviceWatcher.lastChange
    readonly property bool connected: change?.kind === "connected"
    readonly property var devices: change?.devices ?? []
    readonly property var first: devices[0] ?? null
    readonly property bool anyOutput: devices.some(d => d.isSink)

    implicitWidth: card.implicitWidth + 2 * Appearance.sizes.elevationMargin
    implicitHeight: card.implicitHeight + 2 * Appearance.sizes.elevationMargin

    StyledRectangularShadow {
        target: card
    }
    Rectangle {
        id: card
        anchors.centerIn: parent
        radius: Appearance.rounding.full
        color: Appearance.colors.colLayer0
        implicitWidth: Math.max(Appearance.sizes.osdWidth, row.implicitWidth + 40)
        implicitHeight: row.implicitHeight + 18

        RowLayout {
            id: row
            anchors.centerIn: parent
            spacing: 12

            MaterialSymbol {
                text: root.first?.icon ?? "speaker"
                iconSize: 28
                color: root.connected ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
            }

            ColumnLayout {
                spacing: 1
                StyledText {
                    text: {
                        const output = root.first?.isSink ?? true;
                        if (root.connected)
                            return output ? Translation.tr("Audio output connected") : Translation.tr("Microphone connected");
                        return output ? Translation.tr("Audio output disconnected") : Translation.tr("Microphone disconnected");
                    }
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer0
                }
                StyledText {
                    Layout.maximumWidth: 280
                    elide: Text.ElideRight
                    text: root.devices.map(d => d.name).join(", ")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnLayer0
                }
                StyledText {
                    visible: root.anyOutput && Audio.sink !== null
                    Layout.maximumWidth: 280
                    elide: Text.ElideRight
                    text: Translation.tr("Sound plays on %1").arg(Audio.friendlyDeviceName(Audio.sink))
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }
        }
    }
}
