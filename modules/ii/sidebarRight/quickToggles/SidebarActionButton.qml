import qs.modules.common
import qs.modules.common.widgets
import QtQuick

GroupButton {
    id: button
    property string buttonIcon
    baseWidth: 32
    baseHeight: 32
    clickedWidth: baseWidth
    toggled: false
    buttonRadius: Appearance.rounding.verysmall
    buttonRadiusPressed: Appearance.rounding.unsharpenmore

    contentItem: MaterialSymbol {
        anchors.centerIn: parent
        iconSize: 20
        fill: button.toggled ? 1 : 0
        color: button.toggled ? Appearance.m3colors.m3onPrimary : Appearance.colors.colOnLayer1
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        text: button.buttonIcon

        Behavior on color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }
    }

}
