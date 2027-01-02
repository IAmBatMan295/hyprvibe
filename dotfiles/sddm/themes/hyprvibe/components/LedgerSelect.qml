import QtQuick
import QtQuick.Layouts

// Split Ledger inline selector (user / session): same card surface (no darker box), smooth 150ms
// height/opacity expand, rotating chevron, and edge-to-edge accent highlight with GPU scale.
Column {
    id: root
    width: parent ? parent.width : 400

    property string label: ""
    property var model: null
    property int primaryRole: Qt.DisplayRole
    property int fallbackRole: Qt.DisplayRole
    property string emptyFallback: ""
    property string rowFallbackPrefix: ""
    property string preferredExact: ""
    property var preferredTokens: []
    property int valueMaxWidthOffset: 130
    property int selectedIndex: -1
    property bool isOpen: false

    property color brightTextColor: "#f2f2f2"
    property color accentColor: "#e0e0e0"
    property color mutedColor: "#8a8a8a"
    property string fontFamily: "JetBrainsMono Nerd Font"
    property string clockFontFamily: fontFamily
    property string iconFontFamily: fontFamily
    property int bodyFontSize: 14

    readonly property color washColor: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.08)
    readonly property color highlightFill: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.16)
    readonly property color highlightBorder: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.68)
    readonly property color hairlineColor: Qt.rgba(root.mutedColor.r, root.mutedColor.g, root.mutedColor.b, 0.18)
    readonly property int itemHeight: Math.max(40, root.bodyFontSize + 26)
    readonly property int rowCount: model ? model.rowCount() : 0
    readonly property int currentIndex: (selectedIndex >= 0 && selectedIndex < rowCount)
        ? selectedIndex
        : resolveDefaultIndex()
    readonly property string currentValue: itemText(currentIndex)

    function itemText(idx) {
        if (!model || idx < 0 || idx >= model.rowCount()) return emptyFallback
        const mi = model.index(idx, 0)
        let val = model.data(mi, primaryRole)
        if (!val && fallbackRole !== primaryRole)
            val = model.data(mi, fallbackRole)
        return String(val || emptyFallback)
    }

    function resolveDefaultIndex() {
        const count = model ? model.rowCount() : 0
        if (count === 0) return 0
        if (model.lastIndex !== undefined && model.lastIndex >= 0 && model.lastIndex < count)
            return model.lastIndex
        if (preferredExact) {
            for (let i = 0; i < count; i++) {
                if (itemText(i) === preferredExact) return i
            }
        }
        for (let p = 0; p < preferredTokens.length; p++) {
            const tokens = preferredTokens[p]
            for (let j = 0; j < count; j++) {
                const lower = itemText(j).toLowerCase()
                let matched = true
                for (let t = 0; t < tokens.length; t++) {
                    if (lower.indexOf(tokens[t]) === -1) {
                        matched = false
                        break
                    }
                }
                if (matched) return j
            }
        }
        return 0
    }

    function toggle() { isOpen = !isOpen }
    function open() { isOpen = true }
    function close() { isOpen = false }

    component Hairline: Rectangle {
        width: parent ? parent.width : 0
        height: 1
        antialiasing: false
        color: root.highlightBorder
    }

    Item {
        id: headerItem
        readonly property bool active: headerArea.containsMouse || root.isOpen

        width: root.width
        height: Math.max(46, root.bodyFontSize + 32)

        Rectangle {
            anchors.fill: parent
            color: headerItem.active ? root.highlightFill : "transparent"
            Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
        }
        Hairline { visible: headerItem.active }
        Hairline { visible: headerItem.active; anchors.bottom: parent.bottom }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 20
            anchors.rightMargin: 20
            spacing: 10

            Text {
                text: root.label
                font.family: root.clockFontFamily
                font.pixelSize: Math.max(9, root.bodyFontSize - 3)
                font.letterSpacing: 1.2
                color: root.mutedColor
                renderType: Text.NativeRendering
            }

            Item { Layout.fillWidth: true }

            Text {
                Layout.maximumWidth: root.width - root.valueMaxWidthOffset
                text: root.currentValue
                font.family: root.fontFamily
                font.pixelSize: root.bodyFontSize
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
                font.pixelSize: Math.max(10, root.bodyFontSize - 2)
                color: headerItem.active ? root.accentColor : root.mutedColor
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
        height: root.isOpen ? (root.rowCount * root.itemHeight) : 0
        opacity: root.isOpen ? 1.0 : 0.0

        Behavior on height { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
        Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

        Column {
            width: root.width

            Repeater {
                model: root.rowCount

                delegate: Item {
                    id: rowItem
                    required property int index
                    readonly property bool selected: rowItem.index === root.currentIndex
                    readonly property bool hot: itemArea.containsMouse
                    readonly property string itemLabel: root.itemText(rowItem.index)
                        || (root.rowFallbackPrefix ? (root.rowFallbackPrefix + rowItem.index) : "")

                    width: root.width
                    height: root.itemHeight

                    Rectangle {
                        anchors.fill: parent
                        color: rowItem.hot ? root.highlightFill : (rowItem.selected ? root.washColor : "transparent")
                        Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    }
                    Hairline { visible: rowItem.hot }
                    Hairline {
                        visible: rowItem.hot || rowItem.index < root.rowCount - 1
                        anchors.bottom: parent.bottom
                        color: rowItem.hot ? root.highlightBorder : root.hairlineColor
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 20
                        anchors.rightMargin: 20
                        spacing: 10

                        Text {
                            text: rowItem.selected ? "●" : "○"
                            font.family: root.fontFamily
                            font.pixelSize: Math.max(9, root.bodyFontSize - 3)
                            color: rowItem.selected ? root.accentColor : root.mutedColor
                        }

                        Text {
                            Layout.fillWidth: true
                            text: rowItem.itemLabel
                            font.family: root.fontFamily
                            font.pixelSize: root.bodyFontSize
                            font.bold: rowItem.selected || rowItem.hot
                            elide: Text.ElideRight
                            color: (rowItem.selected || rowItem.hot) ? root.brightTextColor : root.mutedColor
                            renderType: Text.QtRendering
                            transformOrigin: Item.Left
                            scale: rowItem.hot ? 1.0 : (Math.max(8, root.bodyFontSize - 1) / Math.max(1, root.bodyFontSize))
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
                            root.selectedIndex = rowItem.index
                            root.close()
                        }
                    }
                }
            }
        }
    }
}
