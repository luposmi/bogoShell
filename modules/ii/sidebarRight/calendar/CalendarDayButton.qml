import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts

Item {
    id: button
    property string day
    property int isToday
    property bool isSelected: false
    property bool isCursor: false
    property bool bold
    property color quietColor: Appearance.colors.colSubtextDim // For isToday -1: days of other months
    property var cellDate: null
    property var dots: []

    signal dayClicked(date clickedDate)

    Layout.fillWidth: true
    Layout.fillHeight: false
    implicitWidth: 44
    implicitHeight: 38

    Rectangle {
        id: pill
        anchors.centerIn: parent
        width: Math.min(parent.width, 36)
        height: Math.min(parent.height, 34)
        radius: Appearance.rounding.verysmall
        color: button.isCursor ? Appearance.colors.colPrimary
            : (button.isToday === 1 || button.isSelected)
                ? ColorUtils.transparentize(Appearance.colors.colPrimary, dayMouse.containsMouse ? 0.68 : 0.75)
            : dayMouse.containsMouse ? Appearance.colors.colLayer1Hover : "transparent"
        border.width: !button.isCursor && (button.isToday === 1 || button.isSelected) ? 1 : 0
        border.color: Appearance.colors.colPrimary

        Behavior on color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }

        StyledText {
            anchors {
                horizontalCenter: parent.horizontalCenter
                top: parent.top
                topMargin: pill.height >= 34 ? 4 : 3
            }
            text: button.day
            font.pixelSize: Appearance.font.pixelSize.smallie
            font.weight: (button.bold || button.isToday === 1 || button.isSelected || button.isCursor) ? Font.Bold : Font.Normal
            color: button.isCursor ? Appearance.colors.colOnPrimary
                : button.isToday === 1 ? Appearance.colors.colPrimary
                : (button.isSelected || button.isToday === 0) ? Appearance.colors.colOnLayer0
                : button.quietColor

            Behavior on color {
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }
        }

        Row {
            anchors {
                horizontalCenter: parent.horizontalCenter
                bottom: parent.bottom
                bottomMargin: pill.height >= 34 ? 4 : 3
            }
            visible: button.dots && button.dots.length > 0
            spacing: 2.5
            Repeater {
                model: button.dots ? button.dots.slice(0, 4) : []
                delegate: Rectangle {
                    required property color modelData
                    width: 4
                    height: 4
                    radius: 2
                    color: button.isCursor ? Appearance.colors.colOnPrimary : modelData
                }
            }
        }
    }

    MouseArea {
        id: dayMouse
        anchors.fill: parent
        enabled: button.enabled
        hoverEnabled: true
        cursorShape: button.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: {
            if (button.cellDate)
                button.dayClicked(button.cellDate);
        }
    }
}

