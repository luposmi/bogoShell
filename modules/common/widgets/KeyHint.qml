pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.widgets
import QtQuick

/**
 * A key and what it does. Set `shift: true` or include "⇧" inside `key`
 * (e.g. "⇧r" or "⇧j ⇧k") to render the shift arrow symbol inline.
 */
Row {
    id: root
    property bool shift: false
    property string key: ""
    property string label: ""
    property real pixelSize: Appearance.font.pixelSize.smallie
    property real iconSize: Math.round(root.pixelSize * 1.15)
    property color keyColor: Appearance.colors.colOnLayer0
    property color labelColor: Appearance.colors.colSubtext
    spacing: root.pixelSize <= Appearance.font.pixelSize.smaller ? 4 : 5

    readonly property var keyParts: {
        const raw = (root.shift && !root.key.includes("⇧") ? "⇧" : "") + root.key;
        if (!raw)
            return [];
        const parts = [];
        let buf = "";
        for (let i = 0; i < raw.length; i++) {
            const ch = raw.charAt(i);
            if (ch === "⇧") {
                if (buf) {
                    parts.push({ shift: false, text: buf });
                    buf = "";
                }
                parts.push({ shift: true, text: "" });
            } else {
                buf += ch;
            }
        }
        if (buf)
            parts.push({ shift: false, text: buf });
        return parts;
    }

    Row {
        id: keyRow
        visible: root.keyParts.length > 0
        anchors.verticalCenter: parent.verticalCenter
        Repeater {
            model: root.keyParts
            delegate: Row {
                required property var modelData
                anchors.verticalCenter: keyRow.verticalCenter
                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: modelData.shift
                    text: "shift"
                    iconSize: root.iconSize
                    color: root.keyColor
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !modelData.shift
                    text: modelData.text
                    textFormat: Text.PlainText
                    font.pixelSize: root.pixelSize
                    font.weight: Font.Bold
                    color: root.keyColor
                }
            }
        }
    }
    StyledText {
        anchors.verticalCenter: parent.verticalCenter
        visible: Boolean(root.label)
        text: root.label
        textFormat: Text.PlainText
        font.pixelSize: root.pixelSize
        color: root.labelColor
    }
}
