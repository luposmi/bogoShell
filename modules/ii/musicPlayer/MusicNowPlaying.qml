import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services

/**
 * The song that plays, with its progress and the transport buttons.
 */
Rectangle {
    id: root
    implicitHeight: content.implicitHeight + 28
    radius: Appearance.rounding.small
    color: Appearance.colors.colMenuSection

    component TransportButton: Item {
        id: button
        property string icon
        property real iconSize: 26
        property real fill: 1
        property color color: Appearance.colors.colOnLayer0
        property bool toggle: false
        property bool checked: false
        property string badgeText: ""
        signal clicked()
        implicitWidth: button.toggle ? 34 : button.iconSize + 8
        implicitHeight: 44
        Rectangle {
            id: chip
            anchors.centerIn: parent
            width: 34
            height: button.toggle ? 30 : 34
            radius: Appearance.rounding.verysmall
            visible: button.checked || buttonMouse.containsMouse
            color: button.checked
                ? ColorUtils.transparentize(Appearance.colors.colPrimary, buttonMouse.pressed ? 0.68 : buttonMouse.containsMouse ? 0.74 : 0.80)
                : (buttonMouse.pressed ? Appearance.colors.colLayer1Active : Appearance.colors.colLayer1Hover)
            border.width: button.checked ? 1 : 0
            border.color: ColorUtils.transparentize(Appearance.colors.colPrimary, buttonMouse.containsMouse ? 0.25 : 0.40)
            Behavior on color {
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }
        }
        MaterialSymbol {
            anchors.centerIn: parent
            text: button.icon
            iconSize: button.iconSize
            fill: button.fill
            opacity: button.toggle && !button.checked && !buttonMouse.containsMouse ? 0.76 : 1
            color: button.toggle
                ? (button.checked ? Appearance.colors.colPrimary : buttonMouse.containsMouse ? Appearance.colors.colOnLayer0 : Appearance.colors.colSubtext)
                : button.color
        }
        Rectangle {
            visible: button.badgeText !== ""
            width: 14
            height: 14
            radius: 7
            anchors {
                top: chip.top
                right: chip.right
                topMargin: -4
                rightMargin: -4
            }
            color: Appearance.colors.colPrimary
            StyledText {
                anchors.centerIn: parent
                text: button.badgeText
                font.pixelSize: 10
                font.weight: Font.Bold
                font.features: ({ "tnum": 1 })
                color: Appearance.colors.colOnPrimary
            }
        }
        MouseArea {
            id: buttonMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: button.clicked()
        }
    }

    ColorQuantizer {
        id: quantizer
        source: cover.path ? cover.source : ""
        depth: 3 // 8 colours with equally many pixels each
        rescaleSize: 64
    }
    // The most colourful of them, as light as the theme's accent; the theme's accent for a grey cover
    readonly property color coverAccent: {
        let best = null, most = 0.14;
        for (const color of quantizer.colors) {
            const chroma = Math.max(color.r, color.g, color.b) - Math.min(color.r, color.g, color.b);
            if (chroma > most) {
                most = chroma;
                best = color;
            }
        }
        return best ? Qt.hsla(best.hslHue, Math.min(0.75, Math.max(0.35, best.hslSaturation)), 0.62, 1) : Appearance.colors.colPrimary;
    }
    SectionTint {
        radius: root.radius
        accent: root.coverAccent
        strength: 0.22
        reach: root.height
        shown: Boolean(Music.current)
    }

    ColumnLayout {
        id: content
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            margins: 14
        }
        spacing: 10

        MusicCover {
            id: cover
            Layout.alignment: Qt.AlignHCenter
            track: Music.current
            size: content.width
            localFile: true
            Rectangle { // Keeps the edge of a dark cover
                anchors.fill: parent
                radius: cover.radius
                color: "transparent"
                border.width: 1
                border.color: ColorUtils.transparentize(Appearance.colors.colOnLayer0, 0.9)
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: 2
            spacing: 1
            StyledText {
                objectName: "musicTitle"
                Layout.fillWidth: true
                text: Music.current?.title ?? Translation.tr("Nothing playing")
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.larger
                font.weight: Font.Bold
                color: Appearance.colors.colOnLayer0
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.minimumHeight: 20
                spacing: 8
                StyledText {
                    Layout.fillWidth: true
                    text: Music.current ? Music.current.artist || Translation.tr("Unknown Artist") : Translation.tr("Choose a song and press Enter")
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.smallie
                    color: Appearance.colors.colSubtext
                }
                Item {
                    visible: Boolean(Music.current)
                    implicitWidth: 22
                    implicitHeight: 20
                    readonly property bool liked: Music.isLiked(Music.current)
                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "favorite"
                        iconSize: 16
                        fill: parent.liked ? 1 : 0
                        color: parent.liked ? Appearance.colors.colPrimary : likeMouse.containsMouse ? Appearance.colors.colOnLayer0 : Appearance.colors.colSubtext
                    }
                    MouseArea {
                        id: likeMouse
                        anchors.fill: parent
                        anchors.margins: -3
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (Music.current) Music.request("like", { key: Music.current.id })
                    }
                }
                Rectangle {
                    visible: Boolean(Music.current)
                    implicitWidth: badge.implicitWidth + 14
                    implicitHeight: 20
                    radius: Appearance.rounding.verysmall
                    color: Appearance.colors.colMenuButton
                    Row {
                        id: badge
                        anchors.centerIn: parent
                        spacing: 5
                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Music.current ? Music.sourceIcon(Music.current) : ""
                            iconSize: 14
                            color: Music.current?.copy || Music.current?.cached ? Appearance.colors.colPrimary : Appearance.colors.colSubtext
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Music.current ? Music.sourceName(Music.current) : ""
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                        }
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            StyledText {
                Layout.preferredWidth: Math.max(26, implicitWidth)
                text: Music.loading ? "…" : StringUtils.friendlyTimeForSeconds(slider.pressed ? slider.value * Music.duration : Music.position)
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.features: ({ "tnum": 1 })
                color: Appearance.colors.colSubtext
            }
            StyledSlider {
                id: slider
                objectName: "musicSlider"
                Layout.fillWidth: true
                implicitHeight: 16
                configuration: StyledSlider.Configuration.Wavy
                handleHeight: 14
                animateWave: Music.playing && !Music.loading && root.visible && (root.QsWindow.window?.visible ?? true)
                waveAmplitudeMultiplier: 0.5
                stopIndicatorValues: []
                enabled: Music.duration > 0
                tooltipContent: StringUtils.friendlyTimeForSeconds(slider.value * Music.duration)
                onPressedChanged: {
                    if (!pressed)
                        Music.request("seek", { to: slider.value * Music.duration });
                }
                Binding on value {
                    when: !slider.pressed
                    value: Music.duration > 0 ? Math.min(1, Music.position / Music.duration) : 0
                    restoreMode: Binding.RestoreNone
                }
            }
            StyledText {
                text: StringUtils.friendlyTimeForSeconds(Music.duration)
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.features: ({ "tnum": 1 })
                color: Appearance.colors.colSubtext
            }
        }
        Row {
            Layout.alignment: Qt.AlignHCenter
            spacing: 10
            TransportButton {
                icon: "shuffle"
                iconSize: 20
                fill: 0
                toggle: true
                checked: Music.shuffle
                onClicked: Music.request("shuffle")
            }
            TransportButton {
                icon: "skip_previous"
                onClicked: Music.request("previous")
            }
            Rectangle {
                width: 44
                height: 44
                radius: Music.playing ? Appearance.rounding.normal : 22
                color: playMouse.pressed ? Appearance.colors.colPrimaryActive : playMouse.containsMouse ? Appearance.colors.colPrimaryHover : Appearance.colors.colPrimary
                opacity: Music.current ? 1 : 0.5
                Behavior on radius {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
                MaterialSymbol {
                    anchors.centerIn: parent
                    text: Music.loading && Music.playing ? "hourglass_top" : Music.playing ? "pause" : "play_arrow"
                    iconSize: 25
                    fill: 1
                    color: Appearance.colors.colOnPrimary
                }
                MouseArea {
                    id: playMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Music.request("toggle")
                }
            }
            TransportButton {
                icon: "skip_next"
                onClicked: Music.request("next")
            }
            TransportButton {
                icon: "repeat"
                iconSize: 20
                fill: 0
                toggle: true
                checked: Music.repeat !== "off"
                badgeText: Music.repeat === "one" ? "1" : ""
                onClicked: Music.request("repeat")
            }
        }
    }
}
