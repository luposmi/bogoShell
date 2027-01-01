import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.services

// Driven by test_menu_stack_ui.py: four menus of one color each, two rows of two that all overlap in the middle
ShellRoot {
    id: root
    property string hit: ""
    property var menus: ({})

    component Box: PanelWindow {
        id: box
        required property string name
        required property color tint
        property int column: 0
        property int row: 0
        visible: false
        exclusionMode: ExclusionMode.Ignore
        color: box.tint
        implicitWidth: 300
        implicitHeight: 300
        anchors { top: true; left: true }
        margins { left: 600 + box.column * 120; top: 300 + box.row * 120 }
        WlrLayershell.namespace: `quickshell:test-${box.name}`
        WlrLayershell.layer: MenuFocus.layer(box)
        WlrLayershell.keyboardFocus: MenuFocus.keyboardFocus(box)
        MouseArea {
            anchors.fill: parent
            onPressed: {
                root.hit = box.name;
                MenuFocus.raise(box);
            }
        }
        Component.onCompleted: root.menus[box.name] = box
    }
    Box { name: "red"; tint: "#ff0000" }
    Box { name: "green"; tint: "#00ff00"; column: 1 }
    Box { name: "blue"; tint: "#0000ff"; row: 1 }
    Box { name: "yellow"; tint: "#ffff00"; column: 1; row: 1 }

    // What is above all menus. The layer rules put the session screen below everything else on its layer.
    component Above: PanelWindow {
        id: above
        required property string name
        exclusionMode: ExclusionMode.Ignore
        implicitWidth: 40
        implicitHeight: 40
        anchors { top: true; left: true }
        WlrLayershell.layer: WlrLayer.Overlay
        MouseArea {
            anchors.fill: parent
            onPressed: root.hit = above.name
        }
    }
    Above { name: "notification"; color: "#ffffff"; margins { left: 740; top: 440 } WlrLayershell.namespace: "quickshell:notificationPopup" }
    Above { name: "session"; color: "#ff00ff"; margins { left: 840; top: 540 } WlrLayershell.namespace: "quickshell:session" }

    IpcHandler {
        target: "menuStackTest"
        function open(name: string): void {
            MenuFocus.push(root.menus[name]);
            root.menus[name].visible = true;
        }
        function raise(name: string): void { MenuFocus.raise(root.menus[name]); }
        function leave(name: string): void { MenuFocus.remove(root.menus[name]); } // Still on the screen, as while it slides out
        function close(name: string): void {
            MenuFocus.remove(root.menus[name]);
            root.menus[name].visible = false;
        }
        function state(): string {
            return JSON.stringify({ stack: MenuFocus.stack.map(w => w.name), hit: root.hit, ordered: MenuFocus.ordered });
        }
        function clear(): void { root.hit = ""; }
    }
}
