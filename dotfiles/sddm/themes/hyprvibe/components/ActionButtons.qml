import QtQuick

// Split Ledger bottom-right power actions: clean hover wash, 1px hairline separator,
// and GPU scale feedback matching Launcher & Polkit.
Row {
    id: root
    spacing: 16

    property color surfaceColor
    property color textColor
    property color accentColor
    property color errorColor
    property color borderColor
    property string fontFamily

    Item {
        width: rebootText.implicitWidth + 16
        height: 32

        Rectangle {
            anchors.fill: parent
            color: rebootArea.containsMouse
                ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.16)
                : "transparent"
            Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
        }

        Text {
            id: rebootText
            anchors.centerIn: parent
            text: "REBOOT"
            font.family: root.fontFamily
            font.pixelSize: 15
            font.bold: true
            font.letterSpacing: 1.5
            color: rebootArea.containsMouse ? root.accentColor : root.textColor
            renderType: Text.QtRendering
            transformOrigin: Item.Center
            scale: rebootArea.containsMouse ? 1.05 : 1.0

            Behavior on scale { NumberAnimation { duration: 135; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
        }

        MouseArea {
            id: rebootArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: sddm.reboot()
        }
    }

    Rectangle {
        width: 1
        height: 18
        anchors.verticalCenter: parent.verticalCenter
        color: root.textColor
        opacity: 0.34
        antialiasing: false
    }

    Item {
        width: shutdownText.implicitWidth + 16
        height: 32

        Rectangle {
            anchors.fill: parent
            color: shutdownArea.containsMouse
                ? Qt.rgba(root.errorColor.r, root.errorColor.g, root.errorColor.b, 0.16)
                : "transparent"
            Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
        }

        Text {
            id: shutdownText
            anchors.centerIn: parent
            text: "SHUTDOWN"
            font.family: root.fontFamily
            font.pixelSize: 15
            font.bold: true
            font.letterSpacing: 1.5
            color: shutdownArea.containsMouse ? root.errorColor : root.textColor
            renderType: Text.QtRendering
            transformOrigin: Item.Center
            scale: shutdownArea.containsMouse ? 1.05 : 1.0

            Behavior on scale { NumberAnimation { duration: 135; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
        }

        MouseArea {
            id: shutdownArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: sddm.powerOff()
        }
    }
}
