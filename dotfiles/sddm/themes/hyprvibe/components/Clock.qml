import QtQuick
import QtQuick.Layouts

// Horizontal Split Ledger clock & date band (time left, uppercase weekday + date right).
Item {
    id: root
    implicitHeight: 98
    height: implicitHeight

    property string timeFormat: "hh:mm"
    property string dayFormat: "dddd"
    property string dateFormat: "dd MMMM yyyy"
    property color textColor
    property color accentColor
    property color mutedColor
    property string fontFamily
    property string headingFontFamily: fontFamily
    property string clockFontFamily: headingFontFamily

    property date currentDate: new Date()

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: root.currentDate = new Date()
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 20
        anchors.rightMargin: 20

        Text {
            text: Qt.formatDateTime(root.currentDate, root.timeFormat)
            font.family: root.clockFontFamily
            font.pixelSize: 48
            font.bold: true
            color: root.textColor
            renderType: Text.NativeRendering
        }

        Item { Layout.fillWidth: true }

        Column {
            spacing: 3
            Layout.alignment: Qt.AlignVCenter

            Text {
                anchors.right: parent.right
                text: Qt.formatDateTime(root.currentDate, root.dayFormat).toUpperCase()
                font.family: root.fontFamily
                font.pixelSize: 12
                font.bold: true
                font.letterSpacing: 1.6
                color: root.accentColor
                renderType: Text.NativeRendering
            }

            Text {
                anchors.right: parent.right
                text: Qt.formatDateTime(root.currentDate, root.dateFormat)
                font.family: root.fontFamily
                font.pixelSize: 13
                color: root.mutedColor
                renderType: Text.NativeRendering
            }
        }
    }
}
