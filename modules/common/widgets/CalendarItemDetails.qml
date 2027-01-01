pragma ComponentBehavior: Bound

import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "calendar_inspect.js" as Inspect

/**
 * Details card for the calendar's inspect mode: everything known about the selected
 * appointment or due task. `item` comes from calendar_inspect.js; null means an empty day.
 */
Rectangle {
    id: root

    property var item: null
    property date dayDate: new Date()
    property date nowDate: new Date()
    property real maxHeight: 400

    readonly property var info: root.item?.data ?? null
    readonly property bool isTask: root.item?.kind === "task"
    readonly property color accent: root.isTask
        ? Appearance.colors.colSecondary
        : Appearance.resolveColor(root.info?.color ?? "", Appearance.colors.colPrimary)

    implicitHeight: Math.min(root.maxHeight, detailsColumn.implicitHeight + 28)
    radius: Appearance.rounding.small
    color: Appearance.m3colors.m3surfaceContainer
    border.width: 1
    border.color: ColorUtils.transparentize(root.accent, 0.22)
    clip: true

    SectionTint {
        visible: Boolean(root.item)
        radius: root.radius
        accent: root.accent
        strength: 0.11
        reach: 160
    }

    function scrollBy(direction) {
        const maxY = Math.max(0, detailsFlick.contentHeight - detailsFlick.height);
        detailsFlick.contentY = Math.max(0, Math.min(maxY, detailsFlick.contentY + direction * 80));
    }

    onItemChanged: detailsFlick.contentY = 0

    function pad2(n) {
        return n < 10 ? ("0" + n) : String(n);
    }

    function timeText(date) {
        return root.pad2(date.getHours()) + ":" + root.pad2(date.getMinutes());
    }

    function dateText(date) {
        return date.toLocaleDateString(Qt.locale(), "ddd, MMM d");
    }

    function relativeText(startMs, endMs) {
        const state = Inspect.timeState(startMs, endMs, root.nowDate.getTime());
        const amount = Inspect.formatDuration(state.ms);
        if (state.state === "upcoming")
            return Translation.tr("in %1").arg(amount);
        if (state.state === "running")
            return Translation.tr("now · %1 left").arg(amount);
        return Translation.tr("ended %1 ago").arg(amount);
    }

    function eventWhen() {
        const ev = root.info;
        const start = new Date(ev.startMs);
        const end = new Date(ev.endMs);
        if (ev.allDay) {
            const first = Calendar.parseDateKey(ev.startDate);
            const last = Calendar.parseDateKey(ev.endDate || ev.startDate);
            if (ev.startDate === (ev.endDate || ev.startDate))
                return root.dateText(first) + " · " + Translation.tr("All day");
            const days = Math.round((last.getTime() - first.getTime()) / 86400000) + 1;
            return root.dateText(first) + " – " + root.dateText(last) + " · " + Translation.tr("%1 days").arg(days);
        }
        const sameDay = Calendar.dateKey(start) === Calendar.dateKey(end);
        const range = sameDay
            ? root.dateText(start) + " · " + root.timeText(start) + " – " + root.timeText(end)
            : root.dateText(start) + " " + root.timeText(start) + " – " + root.dateText(end) + " " + root.timeText(end);
        return range + " · " + Inspect.formatDuration(ev.endMs - ev.startMs);
    }

    function statusText(status) {
        switch (status) {
            case "TENTATIVE": return Translation.tr("Tentative");
            case "CANCELLED": return Translation.tr("Cancelled");
            default: return "";
        }
    }

    function personText(person) {
        if (!person)
            return "";
        if (person.name && person.email)
            return person.name + " <" + person.email + ">";
        return person.name || person.email;
    }

    function attendeeLines() {
        const states = {
            "ACCEPTED": Translation.tr("accepted"),
            "DECLINED": Translation.tr("declined"),
            "TENTATIVE": Translation.tr("tentative"),
            "NEEDS-ACTION": Translation.tr("no response"),
            "DELEGATED": Translation.tr("delegated"),
        };
        return (root.info?.attendees ?? []).map(person => {
            const parts = [root.personText(person)];
            if (states[person.status])
                parts.push(states[person.status]);
            if (person.role === "OPT-PARTICIPANT")
                parts.push(Translation.tr("optional"));
            return parts.join(" · ");
        }).join("\n");
    }

    function taskDateText(value) {
        const date = Taskwarrior.parseTaskDate(value);
        if (isNaN(date.getTime()))
            return "";
        return root.dateText(date) + " " + root.timeText(date);
    }

    function dueText() {
        const due = Taskwarrior.parseTaskDate(root.info?.due);
        if (isNaN(due.getTime()))
            return "";
        const diff = due.getTime() - root.nowDate.getTime();
        const amount = Inspect.formatDuration(Math.abs(diff));
        const relative = diff >= 0 ? Translation.tr("due in %1").arg(amount) : Translation.tr("overdue by %1").arg(amount);
        return root.dateText(due) + " " + root.timeText(due) + " · " + relative;
    }

    function priorityText(priority) {
        switch (priority) {
            case "H": return Translation.tr("High");
            case "M": return Translation.tr("Medium");
            case "L": return Translation.tr("Low");
            default: return "";
        }
    }

    function annotationsText() {
        return (root.info?.annotations ?? []).map(note => {
            const when = root.taskDateText(note.entry);
            return (when ? when + ": " : "") + (note.description ?? "");
        }).join("\n");
    }

    Flickable {
        id: detailsFlick
        anchors {
            fill: parent
            margins: 14
        }
        contentWidth: width
        contentHeight: detailsColumn.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        ScrollBar.vertical: ScrollBar {
            policy: ScrollBar.AsNeeded
            width: 4
        }

        ColumnLayout {
            id: detailsColumn
            width: detailsFlick.width
            spacing: 8

            // Empty day
            StyledText {
                visible: !root.item
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.font.pixelSize.normal
                color: Appearance.colors.colSubtext
                text: Translation.tr("No appointments on %1").arg(root.dateText(root.dayDate))
            }

            // Title with calendar/task accent dot and emphasized time beneath
            ColumnLayout {
                visible: !!root.item
                Layout.fillWidth: true
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    Rectangle {
                        width: 8
                        height: 8
                        radius: 4
                        color: root.accent
                    }
                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: root.accent
                        text: {
                            if (!root.item)
                                return "";
                            if (root.isTask)
                                return Translation.tr("Task") + (root.info?.id ? " " + root.info.id : "");
                            const status = root.statusText(root.info?.status ?? "");
                            return (root.info?.calendarName ?? "") + (status ? " · " + status : "");
                        }
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    font.pixelSize: Appearance.font.pixelSize.large
                    font.weight: Font.Bold
                    color: Appearance.colors.colOnLayer0
                    text: (root.isTask ? root.info?.description : root.info?.title) ?? ""
                }

                StyledText {
                    visible: !!root.info
                    Layout.fillWidth: true
                    Layout.topMargin: 2
                    wrapMode: Text.Wrap
                    textFormat: Text.StyledText
                    font.pixelSize: Appearance.font.pixelSize.smallie
                    color: Appearance.colors.colOnLayer0
                    text: {
                        if (!root.info)
                            return "";
                        if (root.isTask)
                            return `<b>${StringUtils.escapeHtml(root.dueText())}</b>`;
                        const rel = root.relativeText(root.info.startMs, root.info.endMs);
                        return `<b>${StringUtils.escapeHtml(root.eventWhen())}</b>&nbsp;&nbsp;<font color="${Appearance.colors.colSubtext}">${StringUtils.escapeHtml(rel)}</font>`;
                    }
                }
            }

            Rectangle {
                visible: !!root.item
                Layout.fillWidth: true
                Layout.topMargin: 2
                Layout.bottomMargin: 2
                implicitHeight: 1
                color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.45)
            }

            // Event details
            DetailRow { icon: "repeat"; shown: !root.isTask; text: root.info?.recurrence ?? "" }
            DetailRow { icon: "location_on"; shown: !root.isTask; text: root.info?.location ?? "" }
            DetailRow { icon: "videocam"; shown: !root.isTask; text: root.info?.conferenceUrl ?? ""; rich: true }
            DetailRow { icon: "link"; shown: !root.isTask; text: root.info?.url ?? ""; rich: true }
            DetailRow { icon: "person"; shown: !root.isTask; text: root.personText(root.info?.organizer) }
            DetailRow { icon: "group"; shown: !root.isTask; text: root.info && !root.isTask ? root.attendeeLines() : "" }
            DetailRow {
                icon: "notifications_off"
                shown: !root.isTask && root.info?.reminders === false
                text: Translation.tr("No reminders")
            }

            // Task details
            DetailRow { icon: "folder"; shown: root.isTask; text: root.info?.project ?? "" }
            DetailRow { icon: "label"; shown: root.isTask; text: (root.info?.tags ?? []).join(", ") }
            DetailRow { icon: "flag"; shown: root.isTask; text: root.priorityText(root.info?.priority ?? "") }
            DetailRow {
                icon: "trending_up"
                shown: root.isTask
                text: root.isTask && root.info?.urgency !== undefined
                    ? Translation.tr("Urgency %1").arg(Number(root.info.urgency).toFixed(1)) : ""
            }
            DetailRow {
                icon: "play_arrow"
                shown: root.isTask
                text: root.isTask && root.info?.start ? Translation.tr("Started %1").arg(root.taskDateText(root.info.start)) : ""
            }
            DetailRow {
                icon: "calendar_clock"
                shown: root.isTask
                text: root.isTask && root.info?.scheduled ? Translation.tr("Scheduled %1").arg(root.taskDateText(root.info.scheduled)) : ""
            }
            DetailRow { icon: "repeat"; shown: root.isTask; text: root.info?.recur ?? "" }
            DetailRow { icon: "sticky_note_2"; shown: root.isTask; text: root.isTask ? root.annotationsText() : "" }

            // Description last, as it can be long
            DetailRow { icon: "notes"; shown: !root.isTask; text: root.info?.description ?? ""; rich: true }
        }
    }

    component DetailRow: RowLayout {
        id: detailRow
        property string icon: ""
        property string text: ""
        property bool shown: true
        property bool rich: false

        visible: !!root.item && shown && text.length > 0
        Layout.fillWidth: true
        spacing: 8

        MaterialSymbol {
            Layout.alignment: Qt.AlignTop
            Layout.topMargin: 1
            text: detailRow.icon
            iconSize: Appearance.font.pixelSize.normal
            color: Appearance.colors.colSubtext
        }

        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font.pixelSize: Appearance.font.pixelSize.smallie
            color: Appearance.colors.colOnLayer0
            textFormat: detailRow.rich ? Text.RichText : Text.PlainText
            // Rich text ignores linkColor, so colour the links inline
            text: detailRow.rich
                ? Inspect.linkify(detailRow.text).replace(/<a /g, `<a style="color:${Appearance.colors.colPrimary}; text-decoration:none" `)
                : detailRow.text
            onLinkActivated: link => Qt.openUrlExternally(link)

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.NoButton
                cursorShape: parent.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor
            }
        }
    }
}
