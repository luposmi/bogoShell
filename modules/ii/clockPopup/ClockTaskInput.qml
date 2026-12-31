import qs.modules.common
import qs.modules.common.widgets
import QtQuick

/**
 * The text of the field being typed. It has the keyboard while its field is open; the menu sees
 * every key first and leaves the ones for writing to it.
 */
StyledTextInput {
    id: root
    required property var controller
    required property string field

    visible: root.controller.field === root.field
    color: Appearance.colors.colOnLayer0
    selectByMouse: true
    clip: true

    function load() {
        root.text = root.controller.input;
        root.cursorPosition = root.text.length;
    }

    onVisibleChanged: {
        if (!root.visible)
            return;
        root.load();
        root.forceActiveFocus();
    }
    onTextEdited: root.controller.inputEdited(root.text)
    Connections {
        target: root.controller
        enabled: root.visible
        function onInputChanged() {
            if (root.text !== root.controller.input)
                root.load();
        }
    }
    Keys.priority: Keys.BeforeItem
    Keys.onPressed: event => root.controller.handleFieldKey(event)

    cursorDelegate: Rectangle {
        width: 1.5
        color: Appearance.colors.colPrimary
        visible: root.activeFocus
        SequentialAnimation on opacity {
            running: root.activeFocus
            loops: Animation.Infinite
            PauseAnimation { duration: 600 }
            PropertyAction { value: 0 }
            PauseAnimation { duration: 500 }
            PropertyAction { value: 1 }
        }
    }
}
