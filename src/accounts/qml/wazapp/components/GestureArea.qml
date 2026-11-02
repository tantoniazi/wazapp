import QtQuick 1.1

Item {
    id: gestureArea
    property bool enabled: true
    property real threshold: 50
    signal swipeLeft()
    signal swipeRight()
    signal swipeUp()
    signal swipeDown()

    property real startX: 0
    property real startY: 0
    property bool dragging: false

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        drag.target: gestureArea.enabled ? undefined : gestureArea
        drag.axis: Drag.XandYAxis
        drag.minimumX: -parent.width
        drag.maximumX: parent.width
        drag.minimumY: -parent.height
        drag.maximumY: parent.height

        onPressed: {
            if (!gestureArea.enabled) return
            gestureArea.startX = mouseX
            gestureArea.startY = mouseY
            gestureArea.dragging = true
        }

        onReleased: {
            if (!gestureArea.enabled || !gestureArea.dragging) return
            gestureArea.dragging = false

            var deltaX = mouseX - gestureArea.startX
            var deltaY = mouseY - gestureArea.startY
            var absX = Math.abs(deltaX)
            var absY = Math.abs(deltaY)

            if (absX > absY) {
                if (absX > gestureArea.threshold) {
                    if (deltaX > 0) {
                        gestureArea.swipeRight()
                    } else {
                        gestureArea.swipeLeft()
                    }
                }
            } else {
                if (absY > gestureArea.threshold) {
                    if (deltaY > 0) {
                        gestureArea.swipeDown()
                    } else {
                        gestureArea.swipeUp()
                    }
                }
            }
        }
    }
}