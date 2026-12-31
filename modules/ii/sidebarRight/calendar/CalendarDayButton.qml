import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts

RippleButton {
    id: button
    property string day
    property int isToday
    property bool bold
    property color quietColor: Appearance.colors.colSubtextDim // For isToday -1: days of other months
    property var cellDate: null

    signal dayClicked(date clickedDate)

    Layout.fillWidth: true
    Layout.fillHeight: false
    implicitWidth: 44
    implicitHeight: 38

    toggled: (isToday == 1)
    buttonRadius: Appearance.rounding.verysmall

    onClicked: {
        if (button.cellDate)
            button.dayClicked(button.cellDate);
    }
    
    contentItem: StyledText {
        anchors.fill: parent
        text: day
        horizontalAlignment: Text.AlignHCenter
        font.weight: bold ? Font.Bold : Font.Normal
        color: (isToday == 1) ? Appearance.m3colors.m3onPrimary : 
            (isToday == 0) ? Appearance.colors.colOnLayer1 : 
            button.quietColor

        Behavior on color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }
    }
}

