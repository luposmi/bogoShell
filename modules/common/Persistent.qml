pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    property alias states: persistentStatesJsonAdapter
    property string fileDir: Directories.state
    property string fileName: "states.json"
    property string filePath: `${root.fileDir}/${root.fileName}`

    property bool ready: false
    property string previousHyprlandInstanceSignature: ""
    property bool isNewHyprlandInstance: previousHyprlandInstanceSignature !== states.hyprlandInstanceSignature

    onReadyChanged: {
        root.previousHyprlandInstanceSignature = root.states.hyprlandInstanceSignature
        root.states.hyprlandInstanceSignature = Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || ""
    }

    Timer {
        id: fileReloadTimer
        interval: 100
        repeat: false
        onTriggered: {
            persistentStatesFileView.reload()
        }
    }

    Timer {
        id: fileWriteTimer
        interval: 100
        repeat: false
        onTriggered: {
            persistentStatesFileView.writeAdapter()
        }
    }

    FileView {
        id: persistentStatesFileView
        path: root.filePath

        watchChanges: true
        onFileChanged: fileReloadTimer.restart()
        onAdapterUpdated: fileWriteTimer.restart()
        onLoaded: root.ready = true
        onLoadFailed: error => {
            console.log("Failed to load persistent states file:", error);
            if (error == FileViewError.FileNotFound) {
                fileWriteTimer.restart();
            }
        }

        adapter: JsonAdapter {
            id: persistentStatesJsonAdapter

            property string hyprlandInstanceSignature: ""

            property JsonObject sidebar: JsonObject {
                property JsonObject bottomGroup: JsonObject {
                    property bool collapsed: false
                    property int tab: 0
                }
            }

            property JsonObject idle: JsonObject {
                property bool inhibit: false
            }

            property JsonObject overlay: JsonObject {
                property list<string> open: ["recorder", "volumeMixer", "resources"]
                property JsonObject recorder: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: false
                    property real x: 80
                    property real y: 80
                    property real width: 350
                    property real height: 130
                }
                property JsonObject resources: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: true
                    property real x: 1500
                    property real y: 770
                    property real width: 350
                    property real height: 200
                    property int tabIndex: 0
                    property bool expanded: false // All graphs instead of one with tabs
                }
                property JsonObject volumeMixer: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: false
                    property real x: 80
                    property real y: 280
                    property real width: 350
                    property real height: 600
                    property int tabIndex: 0
                }
                property JsonObject processes: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: false
                    property real x: 480
                    property real y: 160
                    property real width: 420
                    property real height: 440
                    property string sortBy: "cpu" // Or "memory"
                }
                property JsonObject clipboard: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: false
                    property real x: 940
                    property real y: 160
                    property real width: 420
                    property real height: 440
                }
                property JsonObject displays: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: false
                    property real x: 700
                    property real y: 300
                    property real width: 520
                    property real height: 420
                }
                property JsonObject departures: JsonObject {
                    property bool pinned: false
                    property bool clickthrough: false
                    property real x: 1300
                    property real y: 160
                    property real width: 480
                    property real height: 560
                    property int tab: 0 // 0 connections, 1 stations
                }
                property bool showHints: true // Keyboard hint bar at the bottom of the overlay
            }

            property JsonObject timer: JsonObject {
                property JsonObject countdown: JsonObject {
                    property bool running: false
                    property int duration: 300 // Seconds; the last duration set, restored by reset
                    property real remainingMs: 300000 // While paused or stopped
                    property real endTimeMs: 0 // Epoch milliseconds while running
                }
                property JsonObject stopwatch: JsonObject {
                    property bool running: false
                    property int start: 0
                    property list<var> laps: []
                }
            }
        }
    }
}
