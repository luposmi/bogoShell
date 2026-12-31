import qs.modules.common
import qs.modules.common.widgets
import QtQuick

/**
 * Where a task stands: an empty box, red if it is late, a checked one if it is done and comes back, or that it has
 * been started. A click on it finishes the task.
 */
Item {
    id: root
    property string standing: "open" // As in Taskwarrior.chores
    property bool clickable: true
    signal clicked()

    implicitWidth: 22
    implicitHeight: 22

    MaterialSymbol {
        anchors.centerIn: parent
        text: boxMouse.containsMouse && root.standing !== "done" ? "check_box"
            : root.standing === "started" ? "play_arrow" : root.standing === "done" ? "check_box" : "check_box_outline_blank"
        iconSize: root.standing === "started" ? 20 : 18
        color: root.standing === "started" || boxMouse.containsMouse ? Appearance.colors.colPrimary
            : root.standing === "late" ? Appearance.colors.colError : Appearance.colors.colSubtext
        opacity: root.standing === "done" && !boxMouse.containsMouse ? 0.75 : 1
    }
    MouseArea {
        id: boxMouse
        anchors.fill: parent
        enabled: root.clickable
        hoverEnabled: enabled
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
