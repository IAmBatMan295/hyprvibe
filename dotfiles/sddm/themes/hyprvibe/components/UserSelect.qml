import QtQuick
import QtQuick.Layouts

// Split Ledger inline user selector: same card surface (no darker box), smooth 150ms
// height/opacity expand, rotating chevron, and edge-to-edge accent highlight with GPU scale.
Column {
    id: root
    width: parent ? parent.width : 400

    property var model: userModel
    property int currentIndex: {
        if (!model || model.rowCount() === 0) return 0
        if (model.lastIndex !== undefined && model.lastIndex >= 0 && model.lastIndex < model.rowCount())
            return model.lastIndex
        if (model.lastUser) {
            for (var i = 0; i < model.rowCount(); i++) {
                if (getUserName(i) === model.lastUser) return i
            }
        }
        return 0
    }
    property bool isOpen: false

    function getUserName(idx) {
        if (!model || idx < 0 || idx >= model.rowCount()) return ""
        var mi = model.index(idx, 0)
        return String(model.data(mi, 257) || model.data(mi, Qt.UserRole + 1) || "")
    }

    readonly property string currentUserName: getUserName(currentIndex)
    readonly property int rowCount: model ? model.rowCount() : 0

    function toggle() { isOpen = !isOpen }
    function open() { isOpen = true }
    function close() { isOpen = false }

    property color surfaceColor
    property color textColor
    property color brightTextColor: textColor
    property color accentColor
    property color mutedColor
    property string fontFamily
    property string clockFontFamily: fontFamily
    property string iconFontFamily: fontFamily

    readonly property color washColor: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.08)
    readonly property color highlightFill: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.16)
    readonly property color highlightBorder: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.68)
    readonly property color hairlineColor: Qt.rgba(root.mutedColor.r, root.mutedColor.g, root.mutedColor.b, 0.18)

    Item {
        width: root.width
        height: 46

        Rectangle {
            anchors.fill: parent
            color: (headerArea.containsMouse || root.isOpen) ? root.highlightFill : "transparent"
            Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
        }
        Rectangle {
            visible: headerArea.containsMouse || root.isOpen
            anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
            height: 1; antialiasing: false; color: root.highlightBorder
        }
        Rectangle {
            visible: headerArea.containsMouse || root.isOpen
            anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
            height: 1; antialiasing: false; color: root.highlightBorder
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 20
            anchors.rightMargin: 20
            spacing: 10

            Text {
                text: "USER"
                font.family: root.clockFontFamily
                font.pixelSize: 11
                font.letterSpacing: 1.2
                color: root.mutedColor
                renderType: Text.NativeRendering
            }

            Item { Layout.fillWidth: true }

            Text {
                Layout.maximumWidth: root.width - 130
                text: root.currentUserName
                font.family: root.fontFamily
                font.pixelSize: 14
                font.bold: true
                elide: Text.ElideRight
                color: root.brightTextColor
                renderType: Text.QtRendering
                transformOrigin: Item.Right
                scale: headerArea.containsMouse ? 1.04 : 1.0
                Behavior on scale { NumberAnimation { duration: 135; easing.type: Easing.OutCubic } }
            }

            Text {
                text: "▾"
                font.family: root.iconFontFamily
                font.pixelSize: 12
                color: (headerArea.containsMouse || root.isOpen) ? root.accentColor : root.mutedColor
                rotation: root.isOpen ? 180 : 0
                Behavior on rotation { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
            }
        }

        MouseArea {
            id: headerArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.toggle()
        }
    }

    Item {
        width: root.width
        clip: true
        visible: height > 0
        height: root.isOpen ? (root.rowCount * 40) : 0
        opacity: root.isOpen ? 1.0 : 0.0

        Behavior on height { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

        Column {
            width: root.width

            Repeater {
                model: root.rowCount

                delegate: Item {
                    required property int index
                    readonly property bool selected: index === root.currentIndex
                    readonly property bool hot: itemArea.containsMouse
                    readonly property string userLabel: root.getUserName(index) || ("user" + index)

                    width: root.width
                    height: 40

                    Rectangle {
                        anchors.fill: parent
                        color: hot ? root.highlightFill : (selected ? root.washColor : "transparent")
                        Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    }
                    Rectangle {
                        visible: hot
                        anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                        height: 1; antialiasing: false; color: root.highlightBorder
                    }
                    Rectangle {
                        visible: hot || index < root.rowCount - 1
                        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                        height: 1; antialiasing: false
                        color: hot ? root.highlightBorder : root.hairlineColor
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 20
                        anchors.rightMargin: 20
                        spacing: 10

                        Text {
                            text: selected ? "●" : "○"
                            font.family: root.fontFamily
                            font.pixelSize: 11
                            color: selected ? root.accentColor : root.mutedColor
                        }

                        Text {
                            Layout.fillWidth: true
                            text: userLabel
                            font.family: root.fontFamily
                            font.pixelSize: 14
                            font.bold: selected || hot
                            elide: Text.ElideRight
                            color: (selected || hot) ? root.brightTextColor : root.mutedColor
                            renderType: Text.QtRendering
                            transformOrigin: Item.Left
                            scale: hot ? 1.0 : (13.0 / 14.0)
                            Behavior on scale { NumberAnimation { duration: 135; easing.type: Easing.OutCubic } }
                            Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        }
                    }

                    MouseArea {
                        id: itemArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            root.currentIndex = index
                            root.close()
                        }
                    }
                }
            }
        }
    }
}
