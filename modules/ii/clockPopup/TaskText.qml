pragma Singleton

import qs.modules.common
import qs.modules.common.functions
import qs.services
import QtQuick
import Quickshell

/**
 * How the task menu writes and colours what Taskwarrior knows.
 */
Singleton {
    id: root

    // Sub-projects use the colour of their project, and its icon unless they have their own
    readonly property var projectIcons: ({
        "home": "home",
        "server": "dns",
        "server.homeassistant": "home_iot_device",
        "setup": "build",
        "uni": "school",
        "work": "work"
    })
    readonly property var projectColors: ({
        "home": "#f0cf90",
        "server": "#cda2f8",
        "setup": "#f0b3da",
        "uni": "#8adbc8",
        "work": "#86b1ff"
    })
    // For projects without a colour above; the name decides which, so it stays the same
    readonly property list<string> otherColors: ["#8fd2e6", "#e8b48c", "#a9b4f5", "#d9c7a0", "#9fc9b0", "#d8a9b8"]

    function projectColor(project) {
        const name = String(project || "").split(".")[0];
        if (!name)
            return Appearance.colors.colSubtext;
        let hex = root.projectColors[name];
        if (!hex) {
            let sum = 0;
            for (let i = 0; i < name.length; i++)
                sum = (sum * 31 + name.charCodeAt(i)) % 9973;
            hex = root.otherColors[sum % root.otherColors.length];
        }
        return Appearance.m3colors.darkmode ? Qt.color(hex) : Qt.darker(hex, 2.1);
    }

    // "" for projects without an icon: they show their first letter
    function projectIcon(project) {
        for (let name = String(project || ""); name; name = name.slice(0, Math.max(0, name.lastIndexOf(".")))) {
            if (root.projectIcons[name])
                return root.projectIcons[name];
        }
        return "";
    }

    function day(date) {
        return new Date(date.getFullYear(), date.getMonth(), date.getDate());
    }

    // Round local midnights to account for daylight-saving transitions
    function daysFromToday(date) {
        return Math.round((root.day(date).getTime() - root.day(Taskwarrior.now).getTime()) / 86400000);
    }

    function isValid(date) {
        return Boolean(date) && !isNaN(date.getTime());
    }

    // Dates without a time of their own lie at the very start or end of the day
    function timeText(date) {
        const time = Qt.formatTime(date, "HH:mm");
        return time === "00:00" || time === "23:59" ? "" : time;
    }

    function dateText(date) {
        if (!root.isValid(date))
            return "";
        const far = Math.abs(root.daysFromToday(date)) > 180;
        return (Qt.formatDate(date, far ? "ddd, d MMM yyyy" : "ddd, d MMM") + " " + root.timeText(date)).trim();
    }

    function relativeText(date) {
        if (!root.isValid(date))
            return "";
        const days = root.daysFromToday(date);
        if (days === 0)
            return Translation.tr("today");
        if (days === 1)
            return Translation.tr("tomorrow");
        if (days === -1)
            return Translation.tr("yesterday");
        const distance = Math.abs(days);
        const amount = distance < 14 ? Translation.tr("%1 days").arg(distance)
            : distance < 60 ? Translation.tr("%1 weeks").arg(Math.floor(distance / 7))
            : Translation.tr("%1 months").arg(Math.floor(distance / 30));
        return (days > 0 ? Translation.tr("in %1") : Translation.tr("%1 ago")).arg(amount);
    }

    // "3 days late"
    function lateText(date) {
        const days = -root.daysFromToday(date);
        return (days === 1 ? Translation.tr("1 day late") : days < 14 ? Translation.tr("%1 days late").arg(days)
            : days < 60 ? Translation.tr("%1 weeks late").arg(Math.floor(days / 7)) : Translation.tr("%1 months late").arg(Math.floor(days / 30)));
    }

    // For the overview of repeating tasks, in days for longer: "3d late", "Today", "16d"
    function roundText(date) {
        if (!root.isValid(date))
            return "";
        const days = root.daysFromToday(date);
        if (days === 0)
            return Translation.tr("Today");
        const amount = Math.abs(days) < 60 ? Math.abs(days) + "d" : Math.floor(Math.abs(days) / 30) + "m";
        return amount + (days < 0 ? " " + Translation.tr("late") : "");
    }

    function belongsTo(task, project) {
        return task.project === project || String(task.project || "").startsWith(project + ".");
    }

    // For the list: "3d", "2w ago", "Today 22:00"
    function shortText(value, late) {
        const date = Taskwarrior.parseTaskDate(value);
        if (!root.isValid(date))
            return "";
        const days = root.daysFromToday(date);
        if (days === 0)
            return (Translation.tr("Today") + " " + root.timeText(date)).trim();
        const distance = Math.abs(days);
        const amount = distance >= 30 ? Math.floor(distance / 30) + "m"
            : distance >= 7 ? Math.floor(distance / 7) + "w" : distance + "d";
        return amount + (days < 0 ? " " + (late ? Translation.tr("late") : Translation.tr("ago")) : "");
    }

    function repeatText(recur) {
        const every = Taskwarrior.duration(recur);
        if (!every)
            return String(recur || "");
        if (every.unit === "weekday")
            return Translation.tr("every weekday");
        const [count, one, many] = every.unit === "month"
            ? (every.count % 12 === 0 ? [every.count / 12, Translation.tr("every year"), Translation.tr("every %1 years")]
                : [every.count, Translation.tr("every month"), Translation.tr("every %1 months")])
            : (every.count % 7 === 0 ? [every.count / 7, Translation.tr("every week"), Translation.tr("every %1 weeks")]
                : [every.count, Translation.tr("every day"), Translation.tr("every %1 days")]);
        return count === 1 ? one : many.arg(count);
    }

    function priorityText(priority) {
        return priority === "H" ? Translation.tr("High") : priority === "M" ? Translation.tr("Medium")
            : priority === "L" ? Translation.tr("Low") : "";
    }

    function tagsText(tags) {
        return (tags || []).map(tag => "#" + tag).join(" ");
    }

    function dependsOn(task) {
        return task && task.depends ? [].concat(task.depends).join(",").split(",") : [];
    }

    // Finished tasks no longer hold anything up
    function taskNames(uuids) {
        return uuids.map(uuid => Taskwarrior.findTask(uuid)).filter(task => task).map(task => task.description);
    }

    function blockedBy(task) {
        return task ? Taskwarrior.tasks.filter(other => root.dependsOn(other).includes(task.uuid)).map(other => other.description) : [];
    }

    // The details as lines of { label, value, note, color, main }; the main ones are also in mainText().
    // Below a heading with the day, only the time is left of its date.
    function fields(task, finished, dayKnown) {
        const result = [];
        const add = (label, value, note, color, main) => {
            if (value)
                result.push({ label: label, value: value, note: note || "", color: color || Appearance.colors.colOnLayer0, main: Boolean(main) });
        };
        const addDate = (label, stamp, color, main) => {
            const date = Taskwarrior.parseTaskDate(stamp);
            add(label, root.dateText(date), root.relativeText(date), color, main);
        };
        add(Translation.tr("Project"), task.project, "", root.projectColor(task.project), true);
        if (dayKnown)
            add(Translation.tr("Time"), root.timeText(Taskwarrior.parseTaskDate(finished ? task.end || task.modified : task.due)), "", null, true);
        else if (finished)
            addDate(Translation.tr("Finished"), task.end || task.modified, null, true);
        if (finished || !dayKnown)
            addDate(Translation.tr("Due"), task.due, !finished && task.isOverdue ? Appearance.colors.colError : null, !finished);
        if (task.recur) {
            const next = Taskwarrior.nextInstance(task);
            add(Translation.tr("Repeats"), root.repeatText(task.recur),
                root.isValid(next) ? Translation.tr("next %1").arg(Qt.formatDate(next, "d MMM")) : "", null, true);
        }
        addDate(Translation.tr("Started"), task.start);
        addDate(Translation.tr("Until"), task.until);
        addDate(Translation.tr("Scheduled"), task.scheduled);
        add(Translation.tr("Priority"), root.priorityText(task.priority), "", null, true);
        add(Translation.tr("Tags"), root.tagsText(task.tags));
        add(Translation.tr("Depends on"), root.taskNames(root.dependsOn(task)).join("\n"));
        add(Translation.tr("Blocks"), root.blockedBy(task).join("\n"));
        (task.annotations || []).forEach((note, index) => add(index === 0 ? Translation.tr("Note") : " ", note.description,
            Qt.formatDate(Taskwarrior.parseTaskDate(note.entry), "d MMM")));
        return result;
    }

    // In one line, for a day that is known: "work · 14:00 · High priority"
    function mainText(task, finished) {
        const time = root.timeText(Taskwarrior.parseTaskDate(finished ? task.end || task.modified : task.due));
        const priority = root.priorityText(task.priority);
        return [
            task.project ? `<font color="${root.projectColor(task.project)}">${StringUtils.escapeHtml(task.project)}</font>` : "",
            time,
            priority ? Translation.tr("%1 priority").arg(priority) : "",
            task.recur ? StringUtils.escapeHtml(root.repeatText(task.recur)) : ""
        ].filter(part => part).join(" · ");
    }
}
