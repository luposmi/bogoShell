import qs.modules.common
import qs.services
import QtQuick
import qs.modules.ii.bar as Bar

MouseArea {
    id: root

    implicitHeight: battery.implicitHeight
    hoverEnabled: !Config.options.bar.tooltips.clickToShow

    BatteryCell {
        id: battery
        anchors.centerIn: parent
        percent: Math.round(Battery.percentage * 100)
        charging: Battery.isCharging
        low: Battery.isLow
    }

    Bar.BatteryPopup {
        id: batteryPopup
        hoverTarget: root
    }
}
