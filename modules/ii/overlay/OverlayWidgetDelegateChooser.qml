pragma ComponentBehavior: Bound
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import qs.modules.ii.overlay.volumeMixer
import qs.modules.ii.overlay.recorder
import qs.modules.ii.overlay.resources
import qs.modules.ii.overlay.processes
import qs.modules.ii.overlay.clipboard
import qs.modules.ii.overlay.displays
import qs.modules.ii.overlay.transit

DelegateChooser {
    id: root
    role: "identifier"

    DelegateChoice { roleValue: "recorder"; Recorder {} }
    DelegateChoice { roleValue: "resources"; Resources {} }
    DelegateChoice { roleValue: "volumeMixer"; VolumeMixer {} }
    DelegateChoice { roleValue: "processes"; Processes {} }
    DelegateChoice { roleValue: "clipboard"; Clipboard {} }
    DelegateChoice { roleValue: "displays"; Displays {} }
    DelegateChoice { roleValue: "departures"; Departures {} }
}
