import QtQuick

// Split Ledger bottom-right power actions: clean hover wash, 1px hairline separator,
// and GPU scale feedback matching Launcher & Polkit.
Row {
    id: root
    spacing: 16

    property color textColor
    property color accentColor
    property color errorColor
    property string fontFamily
    property int bodyFontSize: 14
    property int cornerRadius: 0

    component PowerAction: Item {
        id: btn
        required property string label
        required property color hoverColor
        signal triggered()

        width: btnText.implicitWidth + 16
        height: Math.max(32, root.bodyFontSize + 18)

        Rectangle {
            anchors.fill: parent
            radius: Math.min(8, root.cornerRadius)
            antialiasing: radius > 0
            color: btnArea.containsMouse
                ? Qt.rgba(btn.hoverColor.r, btn.hoverColor.g, btn.hoverColor.b, 0.16)
                : "transparent"
            Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
        }

        Text {
            id: btnText
            anchors.centerIn: parent
            text: btn.label
            font.family: root.fontFamily
            font.pixelSize: root.bodyFontSize + 1
            font.bold: true
            font.letterSpacing: 1.5
            color: btnArea.containsMouse ? btn.hoverColor : root.textColor
            renderType: Text.QtRendering
            transformOrigin: Item.Center
            scale: btnArea.containsMouse ? 1.05 : 1.0

            Behavior on scale { NumberAnimation { duration: 135; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
        }

        MouseArea {
            id: btnArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: btn.triggered()
        }
    }

    PowerAction {
        label: "REBOOT"
        hoverColor: root.accentColor
        onTriggered: sddm.reboot()
    }

    Rectangle {
        width: 1
        height: 18
        anchors.verticalCenter: parent.verticalCenter
        color: root.textColor
        opacity: 0.34
        antialiasing: false
    }

    PowerAction {
        label: "SHUTDOWN"
        hoverColor: root.errorColor
        onTriggered: sddm.powerOff()
    }
}
