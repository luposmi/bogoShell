import qs
import qs.services
import QtQuick
import Quickshell

// Left click turns night light on or off, right click opens its menu
BarLevel {
    id: root
    property var brightnessMonitor: Brightness.getMonitorForScreen(root.QsWindow?.window?.screen)

    value: Math.max(0, Math.min(1, brightnessMonitor?.brightness ?? 0))
    icon: root.percent < 35 ? "brightness_low" : root.percent < 70 ? "brightness_medium" : "brightness_high"
    badge: Hyprsunset.temperatureActive ? "bedtime" : ""

    onPressed: event => {
        if (event.button === Qt.LeftButton)
            Hyprsunset.toggleTemperature();
        else
            GlobalStates.sidebarDialogRequested("showNightLightDialog");
    }

    onWheel: event => {
        root.showNumber();
        Brightness.adjustBrightnessFromWheel(event, root.brightnessMonitor?.screen ?? root.QsWindow?.window?.screen ?? null);
        event.accepted = true;
    }
}
