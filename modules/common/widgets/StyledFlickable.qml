import QtQuick
import QtQuick.Controls
import qs.modules.common

Flickable {
    id: root
    maximumFlickVelocity: 3500
    boundsBehavior: Flickable.StopAtBounds

    property bool animateScroll: true
    property real touchpadScrollFactor: Config?.options.interactions.scrolling.touchpadScrollFactor ?? 100
    property real mouseScrollFactor: Config?.options.interactions.scrolling.mouseScrollFactor ?? 50
    property real mouseScrollDeltaThreshold: Config?.options.interactions.scrolling.mouseScrollDeltaThreshold ?? 120
    // Accumulated scroll destination so wheel deltas stack while animating
    property real scrollTargetY: 0

    ScrollBar.vertical: StyledScrollBar {}

    WheelHandler {
        enabled: root.interactive && root.contentHeight > root.height + 1
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => {
            const minY = root.originY;
            const maxY = root.originY + Math.max(0, root.contentHeight - root.height);
            if (event.pixelDelta.y !== 0) {
                const wasAnimated = root.animateScroll;
                root.animateScroll = false;
                const scale = Config?.options.interactions.scrolling.fasterTouchpadScroll ? root.touchpadScrollFactor / 100.0 : 1.0;
                const nextY = Math.max(minY, Math.min(maxY, root.contentY - event.pixelDelta.y * scale));
                root.contentY = nextY;
                root.scrollTargetY = nextY;
                root.animateScroll = wasAnimated;
            } else if (event.angleDelta.y !== 0) {
                const delta = event.angleDelta.y / root.mouseScrollDeltaThreshold;
                const fast = Config?.options.interactions.scrolling.fasterTouchpadScroll && Math.abs(event.angleDelta.y) < root.mouseScrollDeltaThreshold;
                const scrollFactor = fast ? root.touchpadScrollFactor : root.mouseScrollFactor;
                const base = scrollAnim.running ? root.scrollTargetY : root.contentY;
                const nextY = Math.max(minY, Math.min(maxY, base - delta * scrollFactor));
                root.scrollTargetY = nextY;
                root.contentY = nextY;
            }
            event.accepted = true;
        }
    }

    Behavior on contentY {
        enabled: root.animateScroll
        NumberAnimation {
            id: scrollAnim
            duration: Appearance.animation.scroll.duration
            easing.type: Appearance.animation.scroll.type
            easing.bezierCurve: Appearance.animation.scroll.bezierCurve
        }
    }

    // Keep target synced when not animating (e.g., drag/flick or programmatic changes)
    onContentYChanged: {
        if (!scrollAnim.running) {
            root.scrollTargetY = root.contentY;
        }
    }

}
