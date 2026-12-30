pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.UPower
import Qt5Compat.GraphicalEffects
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.overlay

StyledOverlayWidget {
    id: root
    readonly property bool expanded: Persistent.states.overlay.resources.expanded
    minimumWidth: expanded ? 620 : 340
    minimumHeight: contentItem.implicitHeight
    property list<var> resources: [
        {
            "icon": "planner_review",
            "name": Translation.tr("CPU"),
            "history": ResourceUsage.cpuUsageHistory,
            "maxAvailableString": ResourceUsage.maxAvailableCpuString
        },
        {
            "icon": "memory",
            "name": Translation.tr("RAM"),
            "history": ResourceUsage.memoryUsageHistory,
            "maxAvailableString": ResourceUsage.maxAvailableMemoryString
        },
        {
            "icon": "swap_horiz",
            "name": Translation.tr("Swap"),
            "history": ResourceUsage.swapUsageHistory,
            "maxAvailableString": ResourceUsage.maxAvailableSwapString
        },
        {
            "icon": "developer_board",
            "name": Translation.tr("GPU"),
            "history": ResourceUsage.gpuUsageHistory,
            "caption": Translation.tr("load at %1").arg(root.temperature(SystemSensors.gpuTemp))
        },
    ]
    readonly property var profiles: [
        { profile: PowerProfile.PowerSaver, icon: "energy_savings_leaf", name: Translation.tr("Saver") },
        { profile: PowerProfile.Balanced, icon: "airwave", name: Translation.tr("Balanced") },
        { profile: PowerProfile.Performance, icon: "local_fire_department", name: Translation.tr("Performance") },
    ].filter(p => p.profile !== PowerProfile.Performance || PowerProfiles.hasPerformanceProfile)

    keyHints: [
        ...(root.expanded ? [] : [{ keys: ["h", "l"], label: Translation.tr("Graph") }]),
        { keys: ["f"], label: root.expanded ? Translation.tr("One graph") : Translation.tr("All graphs") },
        { keys: ["e"], label: Translation.tr("Power profile") },
    ]
    onKeyPressed: event => {
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier))
            return;
        if (event.key === Qt.Key_F) {
            root.toggleExpanded();
            event.accepted = true;
        } else if (!root.expanded && (event.key === Qt.Key_H || event.key === Qt.Key_L)) {
            const count = root.resources.length;
            tabBar.currentIndex = (tabBar.currentIndex + (event.key === Qt.Key_L ? 1 : count - 1)) % count;
            event.accepted = true;
        } else if (event.key === Qt.Key_E) {
            const index = root.profiles.findIndex(p => p.profile === PowerProfiles.profile);
            PowerProfiles.profile = root.profiles[(index + 1) % root.profiles.length].profile;
            event.accepted = true;
        }
    }

    function toggleExpanded() {
        Persistent.states.overlay.resources.expanded = !root.expanded;
    }

    // Poll the sensors only while the values can be seen
    readonly property bool showingSensors: visible
    onShowingSensorsChanged: showingSensors ? SystemSensors.addUser() : SystemSensors.removeUser()
    Component.onCompleted: if (showingSensors) SystemSensors.addUser()
    Component.onDestruction: if (showingSensors) SystemSensors.removeUser()

    function temperature(celsius) {
        return Number.isFinite(celsius) ? `${Math.round(celsius)} °C` : "--";
    }
    function rate(bytesPerSecond) {
        if (bytesPerSecond >= 1e6)
            return `${(bytesPerSecond / 1e6).toFixed(1)} MB/s`;
        return `${Math.round(bytesPerSecond / 1e3)} kB/s`;
    }
    function duration(seconds) {
        if (!(seconds > 0))
            return "";
        const minutes = Math.round(seconds / 60);
        return minutes >= 60 ? `${Math.floor(minutes / 60)} h ${minutes % 60} min` : `${minutes} min`;
    }
    readonly property string batteryText: {
        if (!Battery.available)
            return "--";
        const percent = `${Math.round(Battery.percentage * 100)}%`;
        const watts = Battery.energyRate > 0 ? ` · ${Battery.energyRate.toFixed(1)} W` : "";
        const left = Battery.isCharging ? root.duration(Battery.timeToFull) : root.duration(Battery.timeToEmpty);
        const leftText = left ? (Battery.isCharging ? Translation.tr(" · full in %1") : Translation.tr(" · %1 left")).arg(left) : "";
        return percent + watts + leftText;
    }

    contentItem: OverlayBackground {
        id: contentItem
        radius: root.contentRadius
        property real padding: 4
        implicitWidth: contentColumn.implicitWidth + padding * 2
        implicitHeight: contentColumn.implicitHeight + padding * 2
        ColumnLayout {
            id: contentColumn
            anchors {
                fill: parent
                margins: parent.padding
            }
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 4

            SecondaryTabBar {
                id: tabBar
                Layout.fillWidth: true
                visible: !root.expanded

                currentIndex: Math.min(Persistent.states.overlay.resources.tabIndex, root.resources.length - 1)
                onCurrentIndexChanged: {
                    Persistent.states.overlay.resources.tabIndex = tabBar.currentIndex;
                }

                Repeater {
                    model: root.resources.length
                    delegate: SecondaryTabButton {
                        required property int index
                        property var modelData: root.resources[index]
                        buttonIcon: modelData.icon
                        buttonText: modelData.name
                    }
                }
            }
                StyledText {
                    visible: root.expanded
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    text: Translation.tr("All graphs")
                    color: Appearance.colors.colSubtext
                }
                RippleButton {
                    implicitWidth: 32
                    implicitHeight: 32
                    buttonRadius: Appearance.rounding.verysmall
                    onClicked: root.toggleExpanded()
                    contentItem: MaterialSymbol {
                        anchors.centerIn: parent
                        horizontalAlignment: Text.AlignHCenter
                        text: root.expanded ? "close_fullscreen" : "open_in_full"
                        iconSize: 18
                        color: Appearance.colors.colOnLayer1
                    }
                    StyledToolTip {
                        text: root.expanded ? Translation.tr("One graph (f)") : Translation.tr("All graphs (f)")
                    }
                }
            }

            GridLayout { // All graphs
                visible: root.expanded
                Layout.fillWidth: true
                Layout.margins: 8
                Layout.topMargin: 0
                Layout.bottomMargin: 0
                columns: 2
                columnSpacing: 16
                rowSpacing: 12
                Repeater {
                    model: root.expanded ? root.resources.length : 0
                    delegate: ResourceSummary {
                        required property int index
                        readonly property var resource: root.resources[index]
                        Layout.preferredHeight: 96
                        Layout.preferredWidth: 1 // Equal columns
                        title: resource.name
                        titleIcon: resource.icon
                        history: resource.history
                        caption: resource.caption ?? Translation.tr("of %1").arg(resource.maxAvailableString ?? "--")
                    }
                }
            }

            ResourceSummary {
                visible: !root.expanded
                Layout.margins: 8
                Layout.bottomMargin: 0
                Layout.preferredHeight: 96
                history: root.resources[tabBar.currentIndex]?.history ?? []
                caption: {
                    const resource = root.resources[tabBar.currentIndex];
                    return resource?.caption ?? Translation.tr("of %1").arg(resource?.maxAvailableString ?? "--");
                }
            }

            GridLayout { // Sensors
                Layout.fillWidth: true
                Layout.margins: 8
                Layout.topMargin: 4
                columns: 2
                columnSpacing: 16
                rowSpacing: 6
                StatRow { icon: "thermometer"; label: Translation.tr("CPU"); value: root.temperature(SystemSensors.cpuTemp) }
                StatRow { icon: "developer_board"; label: Translation.tr("GPU"); value: root.temperature(SystemSensors.gpuTemp) }
                StatRow { icon: "hard_drive"; label: Translation.tr("SSD"); value: root.temperature(SystemSensors.nvmeTemp) }
                StatRow {
                    icon: "storage"
                    label: Translation.tr("Disk")
                    value: SystemSensors.diskTotal > 0 ? `${Math.round(SystemSensors.diskUsed / 1e9)} / ${Math.round(SystemSensors.diskTotal / 1e9)} GB` : "--"
                }
                StatRow { icon: "download"; label: Translation.tr("Down"); value: root.rate(SystemSensors.netDown) }
                StatRow { icon: "upload"; label: Translation.tr("Up"); value: root.rate(SystemSensors.netUp) }
                StatRow {
                    Layout.columnSpan: 2
                    icon: Battery.isCharging ? "bolt" : "battery_android_full"
                    label: Translation.tr("Battery")
                    value: root.batteryText
                }
            }

            RowLayout { // Power profile
                Layout.fillWidth: true
                Layout.margins: 8
                Layout.topMargin: 0
                spacing: 4
                Repeater {
                    model: root.profiles
                    delegate: RippleButton {
                        id: profileButton
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 32
                        buttonRadius: Appearance.rounding.verysmall
                        toggled: PowerProfiles.profile === modelData.profile
                        colBackground: Appearance.colors.colMenuChromeOverlay
                        onClicked: PowerProfiles.profile = modelData.profile
                        contentItem: Row {
                            anchors.centerIn: parent
                            spacing: 4
                            MaterialSymbol {
                                anchors.verticalCenter: parent.verticalCenter
                                text: profileButton.modelData.icon
                                iconSize: 18
                                fill: profileButton.toggled ? 1 : 0
                                color: profileButton.toggled ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer1
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: profileButton.modelData.name
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: profileButton.toggled ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer1
                            }
                        }
                    }
                }
            }
        }
    }

    component StatRow: RowLayout {
        id: statRow
        required property string icon
        required property string label
        required property string value
        Layout.fillWidth: true
        spacing: 6
        MaterialSymbol {
            text: statRow.icon
            iconSize: 18
            color: Appearance.colors.colSubtext
        }
        StyledText {
            text: statRow.label
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
        }
        StyledText {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignRight
            text: statRow.value
            font {
                family: Appearance.font.family.numbers
                variableAxes: Appearance.font.variableAxes.numbers
                pixelSize: Appearance.font.pixelSize.smaller
            }
        }
    }

    component ResourceSummary: RowLayout {
        id: resourceSummary
        required property list<real> history
        required property string caption
        property string title: ""
        property string titleIcon: ""
        Layout.fillWidth: true
        spacing: 12

        ColumnLayout {
            spacing: 2
            RowLayout {
                visible: resourceSummary.title !== ""
                spacing: 4
                MaterialSymbol {
                    text: resourceSummary.titleIcon
                    iconSize: 16
                    color: Appearance.colors.colSubtext
                }
                StyledText {
                    text: resourceSummary.title
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }
            StyledText {
                text: resourceSummary.history.length > 0 ? (resourceSummary.history[resourceSummary.history.length - 1] * 100).toFixed(1) + "%" : "--"
                font {
                    family: Appearance.font.family.numbers
                    variableAxes: Appearance.font.variableAxes.numbers
                    pixelSize: Appearance.font.pixelSize.huge
                }
            }
            StyledText {
                text: resourceSummary.caption
                font.pixelSize: Appearance.font.pixelSize.smallie
                color: Appearance.colors.colSubtext
            }
            Item {
                Layout.fillHeight: true
            }
        }
        Rectangle {
            id: graphBg
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: Appearance.rounding.verysmall
            color: Appearance.colors.colMenuChromeOverlay
            layer.enabled: true
            layer.effect: OpacityMask {
                maskSource: Rectangle {
                    width: graphBg.width
                    height: graphBg.height
                    radius: graphBg.radius
                }
            }
            Graph {
                anchors.fill: parent
                values: resourceSummary.history
                points: ResourceUsage.historyLength
                alignment: Graph.Alignment.Right
            }
        }
    }
}
