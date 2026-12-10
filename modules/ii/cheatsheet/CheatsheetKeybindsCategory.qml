pragma ComponentBehavior: Bound

import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell

// Notes:
// We deal with keybinds being numbered 1, 2, etc by discarding 2+, keeping 1 and replacing it with a generic "<Number>"
Column {
    id: root
    required property string categoryName
    property string highlightedKeyId: ""
    readonly property bool hasHighlight: highlightedKeyId.length > 0
    readonly property bool isCategorized: categoryName?.length > 0
    property int maxBindWidth: 0
    property real columnSpacing: 40
    property real titleSpacing: 7

    // Excellent symbol explaination and source :
    // http://xahlee.info/comp/unicode_computing_symbols.html
    // https://www.nerdfonts.com/cheat-sheet
    property var macSymbolMap: ({
        "Ctrl": "󰘴",
        "Alt": "󰘵",
        "Shift": "󰘶",
        "Space": "󱁐",
        "Tab": "↹",
        "Equal": "󰇼",
        "Minus": "",
        "Print": "",
        "BackSpace": "󰭜",
        "Delete": "⌦",
        "Return": "󰌑",
        "Period": ".",
        "Escape": "⎋"
      })
    property var functionSymbolMap: ({
        "F1":  "󱊫",
        "F2":  "󱊬",
        "F3":  "󱊭",
        "F4":  "󱊮",
        "F5":  "󱊯",
        "F6":  "󱊰",
        "F7":  "󱊱",
        "F8":  "󱊲",
        "F9":  "󱊳",
        "F10": "󱊴",
        "F11": "󱊵",
        "F12": "󱊶",
    })

    property var mouseSymbolMap: ({
        "mouse_up": "󱕐",
        "mouse_down": "󱕑",
        "mouse:272": "L󰍽",
        "mouse:273": "R󰍽",
        "Scroll ↑/↓": "󱕒",
        "Page_↑/↓": "⇞/⇟",
    })

    property var keyBlacklist: ["SUPER_L", "SUPER_R"]
    property var keySubstitutions: Object.assign({
        "Super": "",
        "mouse_up": "Scroll ↓",    // ikr, weird
        "mouse_down": "Scroll ↑",  // trust me bro
        "mouse:272": "LMB",
        "mouse:273": "RMB",
        "mouse:275": "MouseBack",
        "Slash": "/",
        "Hash": "#",
        "Return": "Enter",
        "XF86AudioPlay": "Play",
        "XF86AudioPrev": "Prev",
        "XF86AudioNext": "Next",
        "XF86AudioMute": "Mute",
        "XF86AudioRaiseVolume": "Vol+",
        "XF86AudioLowerVolume": "Vol-",
        "XF86MonBrightnessUp": "Bright+",
        "XF86MonBrightnessDown": "Bright-",
        // "Shift": "",
      },
      !!Config.options.cheatsheet.superKey ? {
          "Super": Config.options.cheatsheet.superKey,
      }: {},
      Config.options.cheatsheet.useMacSymbol ? macSymbolMap : {},
      Config.options.cheatsheet.useFnSymbol ? functionSymbolMap : {},
      Config.options.cheatsheet.useMouseSymbol ? mouseSymbolMap : {},
    )

    function modMaskToStringList(modMask: int): list<string> {
        var list = [];
        // Funny mathematical order but we wanna have this natural user-facing order
        if (modMask & (1 << 2)) { list.push("Ctrl"); }
        if (modMask & (1 << 6)) { list.push("Super"); }
        if (modMask & (1 << 0)) { list.push("Shift"); }
        if (modMask & (1 << 3)) { list.push("Alt"); }
        if (modMask & (1 << 1)) { list.push("Caps"); }
        if (modMask & (1 << 4)) { list.push("Mod2"); }
        if (modMask & (1 << 5)) { list.push("Mod3"); }
        if (modMask & (1 << 7)) { list.push("Mod5"); }
        return list;
    }

    visible: repeater.model.length > 0
    spacing: titleSpacing

    StyledText {
        text: root.isCategorized ? root.categoryName : "Uncategorized"
        font.pixelSize: Appearance.font.pixelSize.title
    }

    function hasDescription(bind) {
        return bind.description?.length > 0;
    }

    function isCategory(bind, categoryName) {
        return bind.description.substring(0, bind.description.indexOf(":")) === categoryName;
    }

    function isUncategorized(bind) {
        return bind.description.indexOf(":") === -1;
    }

    function containsNonFirstRepetitive(bind) {
        const key = bind.key;
        if (key.includes("mouse") || key.includes("page") || key.startsWith("XF86")) return false;
        // Contains non-1 number
        if (/\d/.test(key) && !key.includes("1")) return true;
        // Contains non-left direction
        if (/^(right|up|down)\b/i.test(key)) return true;
        return false;
    }

    function containsFirstRepetitive(bind) {
        const key = bind.key;
        return key.includes("1") || /left/i.test(key);
    }

    function transformKey(key) {
        const replaced = root.keySubstitutions[key] || key;
        const denumbered = replaced.replace("1", "<Number>");
        const dedirectioned = denumbered.replace(/left/i, "<Direction>");
        return dedirectioned;
    }

    function transformDescription(bind, categoryName) {
        const description = bind.description
        const regex = new RegExp("\\s*" + categoryName + "\\s*:\\s*");
        const decategorized = description.replace(regex, "");
        if (!containsFirstRepetitive(bind)) return decategorized;
        const denumbered = decategorized.replace("1", "<Number>");
        const dedirectioned = denumbered.replace(/ \b(left|right|up|down)\b/i, " <Direction>");
        return dedirectioned;
    }

    function bindMatchesHighlight(bind, highlightId) {
        if (!highlightId || highlightId.length === 0)
            return false;
        if (highlightId.indexOf("mod:") === 0) {
            const modName = highlightId.slice(4);
            const mods = root.modMaskToStringList(bind.modmask).map(m => m.toLowerCase());
            return mods.indexOf(modName) !== -1;
        }
        const rawKey = String(bind.key || "").toLowerCase();
        if (highlightId === "number")
            return /^[0-9]$/.test(rawKey);
        if (highlightId === "direction")
            return /^(left|right|up|down)$/.test(rawKey);
        return rawKey === highlightId;
    }

    function modMatchesHighlight(modText, highlightId) {
        if (!highlightId || highlightId.indexOf("mod:") !== 0)
            return false;
        const targetMod = highlightId.slice(4);
        const modNameMap = {
            "ctrl": root.keySubstitutions["Ctrl"] || "Ctrl",
            "super": root.keySubstitutions["Super"] || "Super",
            "shift": root.keySubstitutions["Shift"] || "Shift",
            "alt": root.keySubstitutions["Alt"] || "Alt"
        };
        const expected = modNameMap[targetMod];
        return expected ? String(modText).indexOf(expected) !== -1 : false;
    }

    Column {
        spacing: 2
        Repeater {
            id: repeater
            model: {
                if (!root.isCategorized) {
                    return HyprlandKeybinds.keybinds.filter(bind => root.hasDescription(bind) && root.isUncategorized(bind) && !root.containsNonFirstRepetitive(bind));
                }
                return HyprlandKeybinds.keybinds.filter(bind => root.hasDescription(bind) && root.isCategory(bind, root.categoryName) && !root.containsNonFirstRepetitive(bind));
            }
            delegate: BindLine {
                required property var modelData
                keyData: modelData
                categoryName: root.categoryName
            }
        }
    }

    component BindLine: Item {
        id: bindLine
        required property var keyData
        property string categoryName: ""
        readonly property bool highlighted: root.bindMatchesHighlight(keyData, root.highlightedKeyId)
        readonly property bool isModHighlight: root.highlightedKeyId.indexOf("mod:") === 0

        implicitWidth: highlightPill.implicitWidth + Math.max(0, root.columnSpacing - 14)
        implicitHeight: highlightPill.implicitHeight
        opacity: (!root.hasHighlight || highlighted) ? 1.0 : 0.42

        Behavior on opacity {
            NumberAnimation {
                duration: 120
                easing.type: Easing.OutCubic
            }
        }

        Rectangle {
            id: highlightPill
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: lineRow.implicitWidth + 14
            implicitHeight: lineRow.implicitHeight + 4
            radius: Appearance.rounding.verysmall
            color: bindLine.highlighted ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.84) : "transparent"
            border.width: bindLine.highlighted ? 1 : 0
            border.color: bindLine.highlighted ? ColorUtils.transparentize(Appearance.colors.colPrimary, 0.45) : "transparent"

            Row {
                id: lineRow
                anchors {
                    verticalCenter: parent.verticalCenter
                    left: parent.left
                    leftMargin: 6
                }
                spacing: 16
                Row {
                    id: modRow
                    Component.onCompleted: root.maxBindWidth = Math.max(root.maxBindWidth, implicitWidth)
                    width: root.maxBindWidth
                    spacing: 4
                    Repeater {
                        model: {
                            const modList = root.modMaskToStringList(bindLine.keyData.modmask).map(mod => root.keySubstitutions[mod] || mod)
                            if (modList.length == 0) return []
                            if (Config.options.cheatsheet.splitButtons) return modList;
                            return [modList.join(" ")]
                        }
                        delegate: KeyboardKey {
                            required property var modelData
                            readonly property bool modDirectMatch: bindLine.highlighted && bindLine.isModHighlight && root.modMatchesHighlight(modelData, root.highlightedKeyId)
                            key: root.transformKey(modelData)
                            pixelSize: Config.options.cheatsheet.fontSize.key
                            borderColor: bindLine.highlighted ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0
                            keyColor: modDirectMatch
                                ? Appearance.colors.colPrimary
                                : (bindLine.highlighted ? Appearance.colors.colPrimaryContainer : Appearance.m3colors.m3surfaceContainerLow)
                            textColor: modDirectMatch
                                ? Appearance.colors.colOnPrimary
                                : (bindLine.highlighted ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer0)
                        }
                    }
                    StyledText {
                        id: keybindPlus
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !keyBlacklist.includes(bindLine.keyData.key) && bindLine.keyData.modmask > 0
                        color: bindLine.highlighted ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0
                        text: "+"
                    }
                    KeyboardKey {
                        id: keybindKey
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !keyBlacklist.includes(bindLine.keyData.key)
                        readonly property bool keyDirectMatch: bindLine.highlighted && !bindLine.isModHighlight
                        key: root.transformKey(bindLine.keyData.key)
                        pixelSize: Config.options.cheatsheet.fontSize.key
                        borderColor: bindLine.highlighted ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0
                        keyColor: keyDirectMatch
                            ? Appearance.colors.colPrimary
                            : (bindLine.highlighted ? Appearance.colors.colPrimaryContainer : Appearance.m3colors.m3surfaceContainerLow)
                        textColor: keyDirectMatch
                            ? Appearance.colors.colOnPrimary
                            : (bindLine.highlighted ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer0)
                    }
                }
                StyledText {
                    id: commentText
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: Config.options.cheatsheet.fontSize.comment || Appearance.font.pixelSize.smaller
                    color: bindLine.highlighted ? Appearance.colors.colPrimary : Appearance.colors.colOnLayer0
                    text: root.transformDescription(bindLine.keyData, bindLine.categoryName)
                }
            }
        }
    }
}