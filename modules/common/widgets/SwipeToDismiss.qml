import qs.modules.common
import QtQuick

/**
 * An entry of a list that goes away when dragged aside, middle-clicked or double-clicked.
 * Its neighbours follow the drag a little. Its content lies above the mouse area.
 */
Item {
    id: root
    required property var list // A StyledListView, or anything with its dragIndex, dragDistance and resetDrag()
    required property int position // In that list
    property bool swipeable: true // Else only the middle and right buttons do something
    property bool passive: false // Leaves all buttons to what is below
    default property alias content: body.data
    readonly property real dismissDistance: 70
    readonly property int stepsFromDrag: Math.abs((root.list?.dragIndex ?? -1) - root.position)
    readonly property real dragOffset: {
        const distance = root.list?.dragDistance ?? 0;
        if (root.list?.dragIndex === -1 || root.stepsFromDrag > 2)
            return 0;
        if (root.stepsFromDrag === 0)
            return distance;
        return Math.abs(distance) > root.dismissDistance ? 0 : distance * (root.stepsFromDrag === 1 ? 0.3 : 0.1);
    }
    signal touched()
    signal rightClicked()
    signal dismissed(bool atOnce)

    function slideOut(toLeft) {
        if (slide.running)
            return;
        body.x = body.x; // The drag no longer moves it
        root.list.resetDrag();
        slide.to = (root.width + 20) * (toLeft ? -1 : 1);
        slide.start();
    }

    NumberAnimation {
        id: slide
        target: body
        property: "x"
        duration: Appearance.animation.elementMove.duration
        easing.type: Appearance.animation.elementMove.type
        easing.bezierCurve: Appearance.animation.elementMove.bezierCurve
        onFinished: root.dismissed(false)
    }

    DragManager {
        id: drag
        anchors.fill: parent
        enabled: !root.passive
        interactive: root.swipeable
        automaticallyReset: false
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onPressed: mouse => {
            root.touched();
            if (mouse.button === Qt.RightButton)
                root.rightClicked();
        }
        onClicked: mouse => {
            if (mouse.button === Qt.MiddleButton)
                root.slideOut(false);
        }
        onDoubleClicked: mouse => {
            if (mouse.button === Qt.LeftButton)
                root.dismissed(true);
        }
        onDraggingChanged: if (drag.dragging) root.list.dragIndex = root.position
        onDragDiffXChanged: if (root.list.dragIndex === root.position) root.list.dragDistance = drag.dragDiffX
        onDragReleased: diffX => {
            if (Math.abs(diffX) > root.dismissDistance) {
                root.slideOut(diffX < 0);
            } else {
                drag.resetDrag();
                root.list.resetDrag();
            }
        }
    }

    Item {
        id: body
        x: root.dragOffset
        width: root.width
        height: root.height
        Behavior on x {
            enabled: !drag.dragging && !slide.running
            NumberAnimation {
                duration: Appearance.animation.elementMove.duration
                easing.type: Appearance.animation.elementMove.type
                easing.bezierCurve: Appearance.animationCurves.expressiveFastSpatial
            }
        }
    }
}
