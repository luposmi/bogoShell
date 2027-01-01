import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services

/**
 * One song in a list: cover, title, artist, where it comes from and its length.
 */
Item {
    id: root
    required property var track
    property string query: "" // Words to mark
    property bool selected: false
    property bool focused: true
    property bool playing: root.track.id === Music.current?.id
    property bool played: false // Before the current song in the queue
    property bool tall: false // With the artist below the title
    property bool showSource: true // False where the whole list is from one place
    property string actionIcon: "" // For the button that shows on the selected row and under the pointer
    signal clicked()
    signal actionClicked()

    implicitHeight: root.tall ? 40 : 34
    readonly property bool acting: root.actionIcon !== "" && ((root.selected && root.focused) || mouse.containsMouse || actionMouse.containsMouse)

    Rectangle {
        anchors.fill: parent
        radius: Appearance.rounding.verysmall
        color: mouse.pressed ? Appearance.colors.colLayer1Active : Appearance.colors.colLayer1Hover
        visible: mouse.containsMouse && !root.selected
    }
    SelectionHighlight {
        visible: root.selected
        focused: root.focused
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }

    RowLayout {
        anchors {
            fill: parent
            leftMargin: 9
            rightMargin: 10
        }
        spacing: 10

        MusicCover {
            id: cover
            track: root.track
            size: root.tall ? 30 : 24
            opacity: root.played ? 0.5 : 1
            Rectangle { // The song that plays, without moving the words
                anchors.fill: parent
                visible: root.playing
                radius: cover.radius
                color: ColorUtils.transparentize("#000000", 0.38)
                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "graphic_eq"
                    iconSize: 18
                    color: Music.playing ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0
                }
            }
        }
        StyledText {
            id: title
            visible: !root.tall
            opacity: root.played ? 0.8 : 1
            Layout.fillWidth: true
            Layout.minimumWidth: 60
            Layout.maximumWidth: Math.ceil(implicitWidth) + 1
            text: Music.highlight(root.track.title, root.query, Appearance.colors.colPrimary)
            textFormat: Text.StyledText
            elide: Text.ElideRight
            color: root.playing ? Appearance.colors.colPrimary : root.played ? Appearance.colors.colSubtext : Appearance.colors.colOnLayer0
        }
        StyledText {
            visible: !root.tall && text !== ""
            opacity: root.played ? 0.65 : 1
            Layout.maximumWidth: 190
            text: Music.highlight(root.track.artist, root.query, Appearance.colors.colPrimary)
            textFormat: Text.StyledText
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.smallie
            color: Appearance.colors.colSubtext
        }
        ColumnLayout {
            visible: root.tall
            Layout.fillWidth: true
            spacing: -1
            StyledText {
                Layout.fillWidth: true
                text: root.track.title
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Appearance.colors.colOnLayer0
            }
            StyledText {
                Layout.fillWidth: true
                text: root.track.artist
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }
        }
        Item {
            visible: !root.tall
            Layout.fillWidth: true
            Layout.preferredWidth: 1
        }
        MaterialSymbol {
            visible: !root.tall && Music.isLiked(root.track)
            text: "favorite"
            fill: 1
            iconSize: 13
            color: Appearance.colors.colPrimary
        }
        MaterialSymbol { // One place for the source and, on the selected row, the button
            visible: root.acting || root.showSource || root.actionIcon !== ""
            Layout.preferredWidth: 20
            horizontalAlignment: Text.AlignHCenter
            text: root.acting ? root.actionIcon : root.showSource ? Music.sourceIcon(root.track) : ""
            iconSize: root.acting ? 19 : 16
            color: actionMouse.containsMouse ? Appearance.colors.colOnLayer0
                : root.acting || root.track.copy || root.track.cached ? Appearance.colors.colPrimary : ColorUtils.transparentize(Appearance.colors.colSubtext, 0.45)
            MouseArea {
                id: actionMouse
                anchors.fill: parent
                anchors.margins: -5
                enabled: root.actionIcon !== ""
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.actionClicked()
            }
        }
        StyledText {
            Layout.preferredWidth: Math.max(30, implicitWidth)
            horizontalAlignment: Text.AlignRight
            font.features: ({ "tnum": 1 })
            text: Music.length(root.track.duration)
            font.pixelSize: Appearance.font.pixelSize.smallie
            color: Appearance.colors.colSubtext
        }
    }
}
