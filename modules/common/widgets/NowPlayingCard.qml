pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.common
import qs.services

Item {
    id: root
    property bool compact: false
    property bool selected: false
    readonly property bool hovered: hover.hovered
    signal openRequested()
    signal interacted()
    implicitWidth: 300
    implicitHeight: compact ? 70 : 156

    HoverHandler { id: hover }
    SectionTint {
        fromLeft: true
        accent: NowPlaying.accent
        strength: NowPlaying.playing ? 0.15 : 0.06
        radius: Appearance.rounding.verysmall
    }
    SelectionHighlight { visible: root.selected }
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.openRequested()
    }
    NowPlayingCover {
        id: cover
        x: 10
        y: 9
        size: root.compact ? 52 : 64
    }
    Column {
        id: metadata
        x: cover.x + cover.width + 10
        y: root.compact ? 8 : 16
        width: Math.max(0, (root.compact ? controls.x : root.width) - x - 6)
        spacing: 1
        StyledText {
            width: parent.width
            text: NowPlaying.title
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.pixelSize: root.compact ? 15 : 18
            font.weight: Font.DemiBold
        }
        StyledText {
            width: parent.width
            text: NowPlaying.artist
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.pixelSize: 13
            color: Appearance.colors.colSubtext
        }
    }
    Item {
        id: seekTrack
        objectName: "nowPlayingSeek"
        visible: NowPlaying.duration > 0
        x: root.compact ? metadata.x : 10
        y: (root.compact ? 54 : 88) - 6
        width: root.compact ? metadata.width : root.width - 20
        height: 16
        property real dragRatio: 0
        readonly property real shownProgress: seekMouse.pressed ? dragRatio : NowPlaying.progress

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: seekMouse.containsMouse || seekMouse.pressed ? (root.compact ? 4 : 5) : (root.compact ? 3 : 4)
            radius: height / 2
            color: Appearance.colors.colLayer2
            Rectangle {
                width: parent.width * seekTrack.shownProgress
                height: parent.height
                radius: parent.radius
                color: NowPlaying.ink
            }
        }
        Rectangle {
            visible: seekMouse.containsMouse || seekMouse.pressed
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(0, Math.min(parent.width - width, parent.width * seekTrack.shownProgress - width / 2))
            width: root.compact ? 9 : 11
            height: width
            radius: width / 2
            color: NowPlaying.ink
        }
        MouseArea {
            id: seekMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            function ratioAt(mx) {
                return Math.max(0, Math.min(1, mx / Math.max(1, width)));
            }
            onPressed: mouse => {
                root.interacted();
                seekTrack.dragRatio = ratioAt(mouse.x);
            }
            onPositionChanged: mouse => {
                if (pressed)
                    seekTrack.dragRatio = ratioAt(mouse.x);
            }
            onReleased: mouse => {
                NowPlaying.seek(ratioAt(mouse.x) * NowPlaying.duration);
            }
        }
    }
    component Control: Rectangle {
        required property string icon
        property bool main: false
        signal clicked()
        width: 36
        height: 36
        radius: 18
        color: mouse.pressed ? Appearance.colors.colLayer1Active
            : main ? NowPlaying.ink : mouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"
        MaterialSymbol {
            anchors.centerIn: parent
            text: parent.icon
            iconSize: 22
            fill: 1
            color: parent.main && !mouse.pressed ? Appearance.colors.colLayer0Base : Appearance.colors.colOnLayer0
        }
        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
                root.interacted();
                parent.clicked();
            }
        }
    }
    Row {
        id: controls
        x: root.compact ? root.width - width - 6 : (root.width - width) / 2
        y: root.compact ? 17 : 108
        spacing: 2
        Control { icon: "skip_previous"; onClicked: NowPlaying.transport("previous") }
        Control { icon: NowPlaying.playing ? "pause" : "play_arrow"; main: true; onClicked: NowPlaying.transport("toggle") }
        Control { icon: "skip_next"; onClicked: NowPlaying.transport("next") }
    }
    StyledText {
        visible: !root.compact
        x: 10
        anchors.verticalCenter: controls.verticalCenter
        text: Music.length(seekMouse.pressed ? seekTrack.dragRatio * NowPlaying.duration : NowPlaying.position) || "0:00"
        color: Appearance.colors.colSubtext
    }
    Control {
        visible: !root.compact
        x: root.width - width - 6
        y: controls.y
        icon: "open_in_new"
        onClicked: root.openRequested()
    }
}
