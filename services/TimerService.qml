pragma Singleton
pragma ComponentBehavior: Bound

import qs.services
import qs.modules.common

import Quickshell
import Quickshell.Io
import QtQuick

/**
 * Countdown timer and stopwatch.
 */
Singleton {
    id: root

    readonly property bool timerRunning: Persistent.states.timer.countdown.running
    readonly property int timerDuration: Math.max(1, Persistent.states.timer.countdown.duration)
    readonly property double timerEndTimeMs: Persistent.states.timer.countdown.endTimeMs
    property int timerSecondsLeft: timerDuration
    readonly property string formattedRemainingTime: formatDuration(timerSecondsLeft)
    readonly property bool timerAtStart: !timerRunning && Persistent.states.timer.countdown.remainingMs >= timerDuration * 1000
    readonly property bool timerFinished: !timerRunning && timerSecondsLeft === 0

    function formatDuration(totalSeconds) {
        const total = Math.max(0, Math.floor(totalSeconds));
        const hours = Math.floor(total / 3600);
        const minutes = Math.floor((total % 3600) / 60).toString().padStart(2, "0");
        const seconds = (total % 60).toString().padStart(2, "0");
        if (hours > 0)
            return `${hours.toString().padStart(2, "0")}:${minutes}:${seconds}`;
        return `${minutes}:${seconds}`;
    }
    readonly property bool alarmAudible: Config.options.sounds.timer
    // A custom alarm file plays once to its end; the short theme sound loops until acknowledged
    readonly property bool alarmLoops: !Config.options.sounds.timerAlarmFile
    readonly property string alarmSoundPath: Config.options.sounds.timerAlarmFile
        || `/usr/share/sounds/${Audio.audioTheme}/stereo/alarm-clock-elapsed.oga`
    readonly property int alarmMaxDurationMs: 5 * 60 * 1000
    property bool alarmRinging: false
    property bool alarmAwaitingNotification: false
    property int alarmNotificationId: -1

    property bool stopwatchRunning: Persistent.states.timer.stopwatch.running
    property int stopwatchTime: 0
    property int stopwatchStart: Persistent.states.timer.stopwatch.start
    property var stopwatchLaps: Persistent.states.timer.stopwatch.laps

    // General
    Component.onCompleted: {
        if (!stopwatchRunning)
            stopwatchReset();
        if (Persistent.ready)
            refreshTimer();
    }

    Connections {
        target: Persistent
        function onReadyChanged() {
            if (Persistent.ready)
                root.refreshTimer();
        }
    }

    function getCurrentTimeIn10ms() {  // Stopwatch uses 10ms
        return Math.floor(Date.now() / 10);
    }

    // Countdown timer
    function refreshTimer() {
        const state = Persistent.states.timer.countdown;
        if (!state.running) {
            root.timerSecondsLeft = Math.max(0, Math.ceil(state.remainingMs / 1000));
            return;
        }
        const remainingMs = state.endTimeMs - Date.now();
        if (remainingMs > 0) {
            root.timerSecondsLeft = Math.ceil(remainingMs / 1000);
            return;
        }
        state.running = false;
        state.remainingMs = 0;
        root.timerSecondsLeft = 0;
        // A timer that ran out while the shell was down only rings if it is still recent
        const sinceEndMs = Date.now() - state.endTimeMs;
        root.alarmAwaitingNotification = true;
        Quickshell.execDetached(["notify-send", Translation.tr("Timer"), Translation.tr("Timer finished"),
            "-a", "Shell", "-A", `stop=${Translation.tr("Stop")}`]);
        if (sinceEndMs < root.alarmMaxDurationMs)
            root.startAlarm(root.alarmMaxDurationMs - sinceEndMs);
    }

    // Alarm: rings until it ends, is acknowledged here, or its notification is closed
    function startAlarm(maxDurationMs) {
        if (!root.alarmAudible)
            return;
        root.alarmRinging = true;
        alarmLimit.interval = Math.max(1000, maxDurationMs);
        alarmLimit.restart();
        alarmSound.running = true;
    }

    function stopAlarm() {
        root.alarmRinging = false;
        alarmLimit.stop();
        alarmRepeat.stop();
        alarmSound.running = false;
    }

    // Stop the sound and remove the finished notification
    function acknowledgeAlarm() {
        root.stopAlarm();
        root.alarmAwaitingNotification = false;
        const id = root.alarmNotificationId;
        root.alarmNotificationId = -1;
        if (id !== -1)
            Notifications.discardNotification(id);
    }

    function toggleAlarmAudible() {
        Config.options.sounds.timer = !Config.options.sounds.timer;
    }

    onAlarmAudibleChanged: {
        if (!root.alarmAudible)
            root.stopAlarm();
    }

    Process {
        id: alarmSound
        command: ["pw-play", root.alarmSoundPath]
        onExited: (exitCode, exitStatus) => {
            if (!root.alarmRinging)
                return;
            if (exitCode !== 0) {
                console.warn("[TimerService] Could not play alarm sound (exit " + exitCode + ")");
                root.stopAlarm();
                return;
            }
            if (root.alarmLoops)
                alarmRepeat.restart();
            else
                root.stopAlarm();
        }
    }

    Timer {
        id: alarmRepeat
        interval: 400
        onTriggered: if (root.alarmRinging) alarmSound.running = true
    }

    Timer {
        id: alarmLimit
        onTriggered: root.stopAlarm()
    }

    Connections {
        target: Notifications
        function onNotify(notification) {
            if (root.alarmAwaitingNotification && notification.appName === "Shell"
                    && notification.summary === Translation.tr("Timer")) {
                root.alarmAwaitingNotification = false;
                root.alarmNotificationId = notification.notificationId;
            }
        }
        function onDiscard(id) {
            if (id === root.alarmNotificationId) {
                root.alarmNotificationId = -1;
                root.stopAlarm();
            }
        }
        function onDiscardAll() {
            root.alarmNotificationId = -1;
            root.alarmAwaitingNotification = false;
            root.stopAlarm();
        }
    }

    Timer {
        id: countdownTimer
        interval: 100
        running: root.timerRunning
        repeat: true
        onTriggered: root.refreshTimer()
    }

    function startTimer(totalSeconds) {
        root.acknowledgeAlarm();
        const state = Persistent.states.timer.countdown;
        const secs = Math.max(1, Math.floor(totalSeconds));
        state.duration = secs;
        state.remainingMs = secs * 1000;
        state.endTimeMs = Date.now() + state.remainingMs;
        state.running = true;
        refreshTimer();
    }

    function toggleTimer() {
        if (root.alarmRinging) {
            root.acknowledgeAlarm();
            return;
        }
        root.acknowledgeAlarm();
        const state = Persistent.states.timer.countdown;
        if (state.running) {
            state.remainingMs = Math.max(0, state.endTimeMs - Date.now());
            state.running = false;
        } else {
            if (state.remainingMs <= 0)
                state.remainingMs = root.timerDuration * 1000;
            state.endTimeMs = Date.now() + state.remainingMs;
            state.running = true;
        }
        refreshTimer();
    }

    function resetTimer() {
        root.acknowledgeAlarm();
        const state = Persistent.states.timer.countdown;
        state.running = false;
        state.remainingMs = root.timerDuration * 1000;
        refreshTimer();
    }

    // Stopwatch
    function refreshStopwatch() {  // Stopwatch stores time in 10ms
        stopwatchTime = getCurrentTimeIn10ms() - stopwatchStart;
    }

    Timer {
        id: stopwatchTimer
        interval: 10
        running: root.stopwatchRunning
        repeat: true
        onTriggered: refreshStopwatch()
    }

    function toggleStopwatch() {
        if (root.stopwatchRunning)
            stopwatchPause();
        else
            stopwatchResume();
    }

    function stopwatchPause() {
        Persistent.states.timer.stopwatch.running = false;
    }

    function stopwatchResume() {
        if (stopwatchTime === 0) Persistent.states.timer.stopwatch.laps = [];
        Persistent.states.timer.stopwatch.running = true;
        Persistent.states.timer.stopwatch.start = getCurrentTimeIn10ms() - stopwatchTime;
    }

    function stopwatchReset() {
        stopwatchTime = 0;
        Persistent.states.timer.stopwatch.laps = [];
        Persistent.states.timer.stopwatch.running = false;
    }

    function stopwatchRecordLap() {
        Persistent.states.timer.stopwatch.laps.push(stopwatchTime);
    }
}
