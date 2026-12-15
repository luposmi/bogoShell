pragma Singleton
pragma ComponentBehavior: Bound
import Quickshell

Singleton {
    id: root
    
    signal requestCenter(string identifier)
    signal requestKeyFocus() // Give the keyboard back to the overlay (after a widget's text field)

    readonly property list<var> availableWidgets: [
        { identifier: "recorder", materialSymbol: "screen_record" },
        { identifier: "resources", materialSymbol: "browse_activity" },
        { identifier: "volumeMixer", materialSymbol: "volume_up" },
        { identifier: "processes", materialSymbol: "monitor_heart" },
        { identifier: "clipboard", materialSymbol: "content_paste" },
        { identifier: "displays", materialSymbol: "desktop_windows" },
        { identifier: "departures", materialSymbol: "train" },
    ]

    // The widget that gets the keyboard while the overlay is open, and the open widgets' items.
    // Found by their current identifier: the overlay's model reuses a delegate for another widget
    // when the order of the open widgets changes.
    property string focusedWidget: ""
    // The area widgets keep out of (the keyboard hint bar while it is shown), in the overlay's
    // coordinates; an empty rect when there is none
    property rect reservedArea: Qt.rect(0, 0, 0, 0)
    property list<var> widgetItems: []
    function registerWidget(item: var) {
        if (!root.widgetItems.includes(item))
            root.widgetItems = [...root.widgetItems, item];
    }
    function unregisterWidget(item: var) {
        root.widgetItems = root.widgetItems.filter(other => other !== item);
    }
    function widget(identifier: string): var {
        return root.widgetItems.find(item => item?.identifier === identifier) ?? null;
    }
    function keyNumber(identifier: string): int {
        return root.availableWidgets.findIndex(widget => widget.identifier === identifier) + 1;
    }
    
    readonly property bool hasPinnedWidgets: root.pinnedWidgetIdentifiers.length > 0

    property list<string> pinnedWidgetIdentifiers: []
    property list<var> clickableWidgets: []

    function pin(identifier: string, pin = true) {
        if (pin) {
            if (!root.pinnedWidgetIdentifiers.includes(identifier)) {
                root.pinnedWidgetIdentifiers.push(identifier)
            }
        } else {
            root.pinnedWidgetIdentifiers = root.pinnedWidgetIdentifiers.filter(id => id !== identifier)
        }
    }

    function registerClickableWidget(widget: var, clickable = true) {
        if (clickable) {
            if (!root.clickableWidgets.includes(widget)) {
                root.clickableWidgets.push(widget)
            }
        } else {
            root.clickableWidgets = root.clickableWidgets.filter(w => w !== widget)
        }
    }
}
