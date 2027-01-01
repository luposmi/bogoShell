import qs.services
import QtQuick
import Quickshell

ShellRoot {
    Component.onCompleted: {
        MaterialThemeLoader.reapplyTheme();
        TerminalGlass.load();
    }
}
