import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.models.quickToggles
import qs.modules.common.functions
import qs.modules.common.widgets

GroupButton {
    id: root
    
    // Info to be passed to by repeater
    required property int buttonIndex
    required property var buttonData
    required property bool expandedSize
    required property real baseCellWidth
    property real smallCellWidth: baseCellWidth
    required property real baseCellHeight
    required property real cellSpacing
    required property int cellSize

    // Signals
    signal openMenu()

    // Declared in specific toggles
    property QuickToggleModel toggleModel
    property string name: toggleModel?.name ?? ""
    property string shortcutKey: toggleModel?.shortcutKey ?? ""
    property string statusText: (toggleModel?.hasStatusText) ? (toggleModel?.statusText || (toggled ? Translation.tr("On") : Translation.tr("Off"))) : ""
    property string tooltipText: toggleModel?.tooltipText ?? ""
    property string buttonIcon: toggleModel?.icon ?? "close"
    property bool available: toggleModel?.available ?? true
    property bool useIconFillProgress: false
    property real iconFillValue: 0
    // Expanded tiles always use the "split" look (neutral tile + coloured icon box)
    readonly property bool splitStyle: expandedSize
    toggled: toggleModel?.toggled ?? false
    property var mainAction: toggleModel?.mainAction ?? null
    altAction: toggleModel?.hasMenu ? (() => root.openMenu()) : (toggleModel?.altAction ?? null)

    function formattedNameWithShortcut(label, key) {
        const text = String(label || "");
        if (!key || key.length === 0)
            return StringUtils.escapeHtml(text);
        const idx = text.toLowerCase().indexOf(key.toLowerCase());
        if (idx === -1)
            return StringUtils.escapeHtml(text);
        return StringUtils.escapeHtml(text.slice(0, idx))
            + "<u>" + StringUtils.escapeHtml(text.slice(idx, idx + 1)) + "</u>"
            + StringUtils.escapeHtml(text.slice(idx + 1));
    }

    // Edit mode state
    property bool editMode: false
    property bool showShortcutHints: false

    // Sizing shenanigans
    bounce: false
    baseWidth: root.expandedSize ? (root.baseCellWidth * cellSize + cellSpacing * (cellSize - 1)) : root.smallCellWidth
    baseHeight: root.baseCellHeight
    enableImplicitWidthAnimation: false
    enableImplicitHeightAnimation: false
    Behavior on baseWidth {
        enabled: root.editMode
        animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
    }
    Behavior on baseHeight {
        enabled: root.editMode
        animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
    }
    opacity: 0
    Component.onCompleted: {
        opacity = 1
    }
    Behavior on opacity {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }

    enabled: available || editMode
    padding: 3
    horizontalPadding: 3
    verticalPadding: 3

    colBackground: Appearance.colors.colMenuChromeOverlay
    colBackgroundHover: ColorUtils.transparentize(Appearance.m3colors.m3surfaceContainerHigh, 0.25)
    colBackgroundActive: ColorUtils.transparentize(Appearance.m3colors.m3surfaceContainerHighest, 0.20)
    colBackgroundToggled: splitStyle ? Appearance.colors.colMenuChromeOverlay : Appearance.colors.colPrimary
    colBackgroundToggledHover: splitStyle ? ColorUtils.transparentize(Appearance.m3colors.m3surfaceContainerHigh, 0.25) : Appearance.colors.colPrimaryHover
    colBackgroundToggledActive: splitStyle ? ColorUtils.transparentize(Appearance.m3colors.m3surfaceContainerHighest, 0.20) : Appearance.colors.colPrimaryActive
    buttonRadius: Appearance.rounding.verysmall
    buttonRadiusPressed: Appearance.rounding.unsharpenmore
    property color colText: (toggled && !splitStyle && enabled) ? Appearance.colors.colOnPrimary : ColorUtils.transparentize(Appearance.colors.colOnLayer2, enabled ? 0 : 0.7)
    property color colIcon: expandedSize ? ((root.toggled) ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer3) : colText

    onClicked: {
        if (root.expandedSize && root.altAction) root.altAction();
        else root.mainAction();
    }

    contentItem: RowLayout {
        id: contentItem
        spacing: 4
        anchors {
            centerIn: root.expandedSize ? undefined : parent
            fill: root.expandedSize ? parent : undefined
            leftMargin: root.horizontalPadding
            rightMargin: root.horizontalPadding
        }

        // Icon
        MouseArea {
            id: iconMouseArea
            hoverEnabled: true
            acceptedButtons: (root.expandedSize && root.altAction) ? Qt.LeftButton : Qt.NoButton
            Layout.alignment: Qt.AlignHCenter
            Layout.fillHeight: true
            Layout.topMargin: root.verticalPadding
            Layout.bottomMargin: root.verticalPadding
            implicitHeight: iconBackground.implicitHeight
            implicitWidth: iconBackground.implicitWidth
            cursorShape: Qt.PointingHandCursor

            onClicked: root.mainAction()

            Rectangle {
                id: iconBackground
                anchors.fill: parent
                implicitWidth: height
                radius: Appearance.rounding.unsharpenmore
                readonly property bool showFillProgress: root.useIconFillProgress && root.altAction && root.expandedSize && root.toggled
                color: {
                    if (showFillProgress)
                        return "transparent";
                    const baseColor = root.toggled ? Appearance.colors.colPrimary : Appearance.colors.colLayer3
                    const transparentizeAmount = root.splitStyle ? 0 : 1
                    return ColorUtils.transparentize(baseColor, transparentizeAmount)
                }

                Behavior on radius {
                    animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
                }
                Behavior on color {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }

                Loader {
                    id: iconFillProgressLoader
                    anchors.fill: parent
                    active: iconBackground.showFillProgress
                    sourceComponent: ClippedProgressBar {
                        id: iconFillProgress
                        vertical: true
                        valueBarWidth: iconBackground.width
                        valueBarHeight: iconBackground.height
                        radius: iconBackground.radius
                        value: Math.max(0, Math.min(1, root.iconFillValue))
                        highlightColor: Appearance.colors.colPrimary
                        trackColor: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.65)

                        Behavior on value {
                            NumberAnimation {
                                duration: 120
                                easing.type: Easing.OutCubic
                            }
                        }

                        textMask: Item {
                            width: iconFillProgress.width
                            height: iconFillProgress.height

                            MaterialSymbol {
                                anchors.centerIn: parent
                                fill: 1
                                iconSize: root.expandedSize ? 22 : 24
                                text: root.buttonIcon
                            }
                        }
                    }
                }

                MaterialSymbol {
                    anchors.centerIn: parent
                    visible: !iconBackground.showFillProgress
                    fill: root.toggled ? 1 : 0
                    iconSize: root.expandedSize ? 22 : 24
                    color: root.colIcon
                    text: root.buttonIcon
                }

                // State layer
                Loader {
                    anchors.fill: parent
                    active: (root.expandedSize && root.altAction)
                    sourceComponent: Rectangle {
                        radius: iconBackground.radius
                        color: ColorUtils.transparentize(root.colIcon, iconMouseArea.containsPress ? 0.88 : iconMouseArea.containsMouse ? 0.95 : 1)
                        Behavior on color {
                            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                        }
                    }
                }
            }
        }

        // Text column for expanded size
        Loader {
            Layout.alignment: Qt.AlignVCenter
            Layout.fillWidth: true
            visible: root.expandedSize
            active: visible
            sourceComponent: Column {
                spacing: -2

                StyledText {
                    anchors {
                        left: parent.left
                        right: parent.right
                    }
                    font.pixelSize: Appearance.font.pixelSize.small - 1
                    font.weight: 600
                    color: root.colText
                    elide: Text.ElideRight
                    text: root.showShortcutHints ? root.formattedNameWithShortcut(root.name, root.shortcutKey) : root.name
                    textFormat: root.showShortcutHints ? Text.StyledText : Text.PlainText
                }

                StyledText {
                    visible: root.statusText
                    anchors {
                        left: parent.left
                        right: parent.right
                    }
                    font {
                        pixelSize: Appearance.font.pixelSize.smallie
                        weight: 100
                    }
                    color: root.colText
                    elide: Text.ElideRight
                    text: root.statusText
                }
            }
        }
    }

    StyledText {
        visible: root.showShortcutHints && !root.expandedSize && !root.editMode && root.shortcutKey.length > 0
        anchors {
            right: parent.right
            bottom: parent.bottom
            rightMargin: 7
            bottomMargin: 3
        }
        font.pixelSize: 10
        font.weight: Font.DemiBold
        color: root.colText
        opacity: 0.72
        text: "<u>" + StringUtils.escapeHtml(root.shortcutKey.toUpperCase()) + "</u>"
        textFormat: Text.StyledText
        z: 5
    }

    MouseArea { // Blocking MouseArea for edit interactions
        id: editModeInteraction
        visible: root.editMode
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons

        function toggleEnabled() {
            const index = root.buttonIndex;
            const toggleList = Config.options.sidebar.quickToggles.android.toggles;
            const buttonType = root.buttonData.type;
            if (!toggleList.find(toggle => toggle.type === buttonType)) {
                toggleList.push({ type: buttonType, size: 1 });
            } else {
                toggleList.splice(index, 1);
            }
        }

        function toggleSize() {
            const index = root.buttonIndex;
            const toggleList = Config.options.sidebar.quickToggles.android.toggles;
            const buttonType = root.buttonData.type;
            if (!toggleList.find(toggle => toggle.type === buttonType)) return;
            toggleList[index].size = 3 - toggleList[index].size; // Alternate between 1 and 2
        }

        function movePositionBy(offset) {
            const index = root.buttonIndex;
            const toggleList = Config.options.sidebar.quickToggles.android.toggles;
            const buttonType = root.buttonData.type;
            const targetIndex = index + offset;
            if (!toggleList.find(toggle => toggle.type === buttonType)) return;
            if (targetIndex < 0 || targetIndex >= toggleList.length) return;
            const temp = toggleList[index];
            toggleList[index] = toggleList[targetIndex];
            toggleList[targetIndex] = temp;
        }

        onReleased: (event) => {
            if (event.button === Qt.LeftButton)
                toggleEnabled();
        }
        onPressed: (event) => {
            if (event.button === Qt.RightButton) toggleSize();
        }
        onPressAndHold: (event) => { // Also toggle size
            toggleSize();
        }
        onWheel: (event) => {
            const index = root.buttonIndex;
            const toggleList = Config.options.sidebar.quickToggles.android.toggles;
            const buttonType = root.buttonData.type;
            if (event.angleDelta.y < 0) { // Move to right
                movePositionBy(1);
            } else if (event.angleDelta.y > 0) { // Move to left
                movePositionBy(-1);
            }
            event.accepted = true;
        }
    }

    StyledToolTip {
        extraVisibleCondition: root.tooltipText !== ""
        text: root.tooltipText
    }
}
