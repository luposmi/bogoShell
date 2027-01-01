import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/** One end of the automatic night light: h/l, the buttons and the wheel step it, digits type it. */
Item {
    id: root
    required property string time // "HH:mm"
    required property string otherTime // The other end; the two are never equal (that would mean "always on")
    property string label
    property string note: ""
    property string typed: "" // Digits so far, hours first
    property bool selected: false
    onSelectedChanged: if (!root.selected) root.commit()
    signal edited(string time)
    signal picked()

    readonly property bool isTime: true
    implicitHeight: 36

    function minutes(text) {
        const match = /^(\d{1,2}):(\d{2})$/.exec(text);
        return match ? (Number(match[1]) % 24) * 60 + Number(match[2]) % 60 : 0;
    }
    function set(value) {
        const t = ((value % 1440) + 1440) % 1440;
        if (t !== root.minutes(root.otherTime))
            root.edited(String(Math.floor(t / 60)).padStart(2, "0") + ":" + String(t % 60).padStart(2, "0"));
    }
    // To the next quarter of an hour, or by a whole hour; over the other end rather than onto it
    function step(dir, big) {
        root.commit();
        const now = root.minutes(root.time);
        const next = t => big ? t + dir * 60 : (dir > 0 ? Math.floor(t / 15) + 1 : Math.ceil(t / 15) - 1) * 15;
        let t = next(now);
        if (((t % 1440) + 1440) % 1440 === root.minutes(root.otherTime))
            t = next(t);
        root.set(t);
    }
    // "2130" is 21:30, "730" is 7:30, "9" and Enter is 9:00
    function type(digit) {
        const text = root.typed === "" && digit > 2 ? "0" + digit : root.typed + digit;
        if (Number(text.slice(0, 2)) > 23 || Number(text[2] ?? 0) > 5)
            return;
        root.typed = text;
        if (text.length === 4)
            root.commit();
    }
    function erase() { root.typed = root.typed.slice(0, -1); }
    function cancel() { root.typed = ""; }
    function commit() {
        if (root.typed === "")
            return;
        const hours = root.typed.length === 1 ? Number(root.typed) : Number(root.typed.slice(0, 2));
        const mins = Number(root.typed.slice(2).padEnd(2, "0"));
        root.typed = "";
        root.set(hours * 60 + mins);
    }

    TapHandler { onTapped: root.picked() }

    RowLayout {
        anchors { fill: parent; leftMargin: 38; rightMargin: 8 }
        spacing: 6
        StyledText {
            text: root.label
            font.pixelSize: Appearance.font.pixelSize.small
            color: Appearance.colors.colOnSecondaryContainer
        }
        StyledText {
            Layout.fillWidth: true
            text: root.note
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
            elide: Text.ElideRight
        }
        component StepButton: RippleButton {
            property string symbol
            focusPolicy: Qt.NoFocus
            autoRepeat: true
            implicitWidth: 28
            implicitHeight: 28
            buttonRadius: Appearance.rounding.full
            contentItem: MaterialSymbol {
                text: parent.symbol
                iconSize: Appearance.font.pixelSize.larger
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                color: Appearance.colors.colSubtext
            }
        }
        StepButton { symbol: "remove"; onClicked: { root.picked(); root.step(-1, false); } }
        Rectangle {
            implicitWidth: 64
            implicitHeight: 28
            radius: Appearance.rounding.verysmall
            color: Appearance.colors.colLayer2
            border.width: root.typed === "" ? 0 : 1
            border.color: Appearance.colors.colPrimary
            StyledText {
                anchors.centerIn: parent
                text: {
                    if (root.typed === "")
                        return root.time;
                    const shown = root.typed.padEnd(4, "–");
                    return shown.slice(0, 2) + ":" + shown.slice(2);
                }
                font.family: Appearance.font.family.numbers
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.Medium
                color: root.typed === "" ? Appearance.colors.colOnLayer2 : Appearance.colors.colPrimary
            }
            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                property real turned: 0
                onWheel: event => {
                    turned += event.angleDelta.y || event.angleDelta.x;
                    if (Math.abs(turned) < 120)
                        return;
                    root.picked();
                    root.step(turned > 0 ? 1 : -1, Boolean(event.modifiers & Qt.ShiftModifier));
                    turned = 0;
                }
            }
        }
        StepButton { symbol: "add"; onClicked: { root.picked(); root.step(1, false); } }
    }
}
