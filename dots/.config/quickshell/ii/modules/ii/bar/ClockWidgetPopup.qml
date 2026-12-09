import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts

StyledPopup {
    id: root
    readonly property date currentTime: DateTime.clock.date
    property string formattedDate: Qt.locale().toString(root.currentTime, "dddd, MMMM dd, yyyy")
    property string formattedTime: DateTime.time
    property string formattedUptime: DateTime.uptime
    readonly property var nextEvent: Calendar.nextAppointment(root.currentTime)
    readonly property var activeTasks: Taskwarrior.activeTasks || []
    readonly property var visibleActiveTasks: root.activeTasks.slice(0, 5)

    onActiveChanged: {
        if (active)
            Taskwarrior.refresh();
    }

    function dayOffsetFromToday(targetDate) {
        const now = root.currentTime;
        const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate());
        const targetStart = new Date(targetDate.getFullYear(), targetDate.getMonth(), targetDate.getDate());
        return Math.round((targetStart.getTime() - todayStart.getTime()) / 86400000);
    }

    function formatCountdown(ev) {
        if (!ev)
            return "";
        const diffMs = ev.startMs - root.currentTime.getTime();
        if (diffMs <= 0)
            return Translation.tr("Now");
        const startDate = new Date(ev.startMs);
        const days = dayOffsetFromToday(startDate);
        if (ev.allDay) {
            if (days <= 0)
                return Translation.tr("Today");
            if (days === 1)
                return Translation.tr("Tomorrow");
            return Translation.tr("in %1d").arg(days);
        }
        const totalMins = Math.max(1, Math.round(diffMs / 60000));
        if (totalMins < 60)
            return Translation.tr("in %1m").arg(totalMins);
        const hours = Math.floor(totalMins / 60);
        const mins = totalMins % 60;
        if (hours < 24)
            return mins > 0 ? Translation.tr("in %1h %2m").arg(hours).arg(mins) : Translation.tr("in %1h").arg(hours);
        if (days === 1)
            return Translation.tr("Tomorrow");
        return Translation.tr("in %1d").arg(days);
    }

    function formatEventSubtitle(ev) {
        if (!ev)
            return "";
        const startDate = new Date(ev.startMs);
        const endDate = new Date(ev.endMs);
        const days = dayOffsetFromToday(startDate);
        let dayPrefix = "";
        if (days === 0)
            dayPrefix = "";
        else if (days === 1)
            dayPrefix = Translation.tr("Tomorrow");
        else if (days > 1 && days < 7)
            dayPrefix = Qt.formatDate(startDate, "ddd");
        else
            dayPrefix = Qt.formatDate(startDate, "ddd, d MMM");

        let timePart = "";
        if (ev.allDay) {
            timePart = dayPrefix ? (dayPrefix + " · " + Translation.tr("All day")) : Translation.tr("All day");
        } else {
            const range = Qt.formatTime(startDate, "HH:mm") + " – " + Qt.formatTime(endDate, "HH:mm");
            timePart = dayPrefix ? (dayPrefix + ", " + range) : range;
        }
        if (ev.location && String(ev.location).length > 0)
            return timePart + " · " + ev.location;
        return timePart;
    }

    ColumnLayout {
        id: columnLayout
        anchors.centerIn: parent
        spacing: 6

        StyledPopupHeaderRow {
            Layout.alignment: Qt.AlignLeft
            icon: "calendar_month"
            label: root.formattedDate
        }

        StyledPopupValueRow {
            Layout.fillWidth: true
            Layout.minimumWidth: 240
            icon: "timelapse"
            label: Translation.tr("System uptime:")
            value: root.formattedUptime
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 1
            color: Appearance.colors.colOutlineVariant
            opacity: 0.6
        }

        // Next appointment
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4

            StyledPopupValueRow {
                Layout.fillWidth: true
                icon: "event"
                label: Translation.tr("Next appointment")
                value: root.formatCountdown(root.nextEvent)
            }

            RowLayout {
                visible: Boolean(root.nextEvent)
                Layout.fillWidth: true
                Layout.leftMargin: 4
                spacing: 8

                Rectangle {
                    implicitWidth: 3
                    Layout.fillHeight: true
                    Layout.minimumHeight: 28
                    radius: 2
                    color: root.nextEvent ? Appearance.resolveColor(root.nextEvent.color) : Appearance.colors.colPrimary
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1

                    StyledText {
                        Layout.fillWidth: true
                        Layout.maximumWidth: 280
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.Medium
                        color: Appearance.colors.colOnLayer0
                        text: root.nextEvent ? (root.nextEvent.title || Translation.tr("(No title)")) : ""
                    }

                    StyledText {
                        Layout.fillWidth: true
                        Layout.maximumWidth: 280
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                        text: root.formatEventSubtitle(root.nextEvent)
                    }
                }
            }

            StyledText {
                visible: !root.nextEvent
                Layout.leftMargin: 22
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
                text: Translation.tr("No upcoming appointments")
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 1
            color: Appearance.colors.colOutlineVariant
            opacity: 0.6
        }

        // Active tasks
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4

            StyledPopupValueRow {
                Layout.fillWidth: true
                icon: "play_circle"
                label: Translation.tr("Active tasks")
                value: root.activeTasks.length > 0 ? String(root.activeTasks.length) : ""
            }

            Repeater {
                model: root.visibleActiveTasks
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.leftMargin: 6
                    spacing: 6

                    Rectangle {
                        implicitWidth: 5
                        implicitHeight: 5
                        radius: 3
                        color: Appearance.colors.colPrimary
                    }

                    StyledText {
                        Layout.fillWidth: true
                        Layout.maximumWidth: modelData.project ? 210 : 275
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colOnLayer0
                        text: modelData.description || ""
                    }

                    StyledText {
                        visible: Boolean(modelData.project)
                        Layout.maximumWidth: 90
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colPrimary
                        text: modelData.project || ""
                    }
                }
            }

            StyledText {
                visible: root.activeTasks.length > 5
                Layout.leftMargin: 17
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
                text: Translation.tr("… and %1 more").arg(root.activeTasks.length - 5)
            }

            StyledText {
                visible: root.activeTasks.length === 0
                Layout.leftMargin: 22
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
                text: Translation.tr("No active tasks")
            }
        }
    }
}
