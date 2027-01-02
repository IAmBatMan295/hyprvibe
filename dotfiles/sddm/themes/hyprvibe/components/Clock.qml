import QtQuick
import QtQuick.Layouts

// Horizontal Split Ledger clock & date band (time left, uppercase weekday + date right).
Item {
    id: root
    implicitHeight: Math.max(98, root.clockFontSize + 50)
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
    property int bodyFontSize: 14
    property int headingFontSize: 15
    property int clockFontSize: 48

    property date currentDate: new Date()

    function nextMinuteDelay(now) {
        var ms = (60 - now.getSeconds()) * 1000 - now.getMilliseconds()
        return Math.max(250, ms + 50)
    }

    Timer {
        id: clockTimer
        interval: root.nextMinuteDelay(root.currentDate)
        running: true
        repeat: false
        onTriggered: {
            var now = new Date()
            root.currentDate = now
            clockTimer.interval = root.nextMinuteDelay(now)
            clockTimer.start()
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 20
        anchors.rightMargin: 20

        Text {
            text: Qt.formatDateTime(root.currentDate, root.timeFormat)
            font.family: root.clockFontFamily
            font.pixelSize: root.clockFontSize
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
                font.family: root.headingFontFamily
                font.pixelSize: Math.max(10, Math.round(root.headingFontSize * 0.8))
                font.bold: true
                font.letterSpacing: 1.6
                color: root.accentColor
                renderType: Text.NativeRendering
            }

            Text {
                anchors.right: parent.right
                text: Qt.formatDateTime(root.currentDate, root.dateFormat)
                font.family: root.fontFamily
                font.pixelSize: Math.max(10, root.bodyFontSize - 1)
                color: root.mutedColor
                renderType: Text.NativeRendering
            }
        }
    }
}
