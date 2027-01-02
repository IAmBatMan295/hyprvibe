import QtQuick
import QtQuick.Layouts
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui

// Floating Target Scope selector popup anchored above the Settings footer,
// including inline unsaved-edit confirmation before switching target themes.
BorderSurface {
  id: root

  property var options: []
  property string targetScope: ""
  property string pendingScopePick: ""
  property int dividerThickness: Math.max(1, Style.borderSize)
  property color dividerColor: PanelStyle.dividerColor

  signal scopePicked(string scope)
  signal confirmSwitch(bool saveFirst)

  implicitHeight: scopeCol.implicitHeight
  color: PanelStyle.darkBackground
  borderSpec: Border.panelsOrPopupSpec(PanelStyle.border, ThemeStore.popups.border, Math.max(1, Style.normalBorderWidth))
  radius: Style.innerRadius(PanelStyle.cornerRadius, 2)

  component ConfirmAction: Item {
    id: act
    property string text: ""
    property color textColor: PanelStyle.mutedText
    property color hoverColor: PanelStyle.lightForeground
    signal clicked()

    implicitWidth: actLabel.implicitWidth + Style.space(12)
    implicitHeight: Style.space(34)

    Text {
      id: actLabel
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: act.text
      color: actMouse.containsMouse ? act.hoverColor : act.textColor
      font.family: PanelStyle.fontFamily
      font.pixelSize: PanelStyle.captionSize
      font.bold: true
      font.letterSpacing: 1.1
    }

    MouseArea {
      id: actMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: act.clicked()
    }
  }

  Column {
    id: scopeCol
    width: root.width
    spacing: 0

    Item {
      width: parent.width
      height: Style.space(34)

      PanelSectionHeader {
        anchors.left: parent.left
        anchors.leftMargin: Style.space(14)
        anchors.verticalCenter: parent.verticalCenter
        topPad: 0
        bottomPad: 0
        text: "EDIT TARGET THEME"
        foreground: PanelStyle.foreground
      }

      Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: root.dividerThickness
        antialiasing: false
        color: root.dividerColor
      }
    }

    // Inline confirmation prompt when switching scope with unsaved edits
    Column {
      visible: root.pendingScopePick !== ""
      width: parent.width
      spacing: Style.space(10)
      topPadding: Style.space(10)
      bottomPadding: Style.space(10)
      leftPadding: Style.space(14)
      rightPadding: Style.space(14)

      Text {
        width: parent.width - Style.space(28)
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        text: "Save edits for \"" + SettingsService.targetScopeLabel(root.targetScope)
          + "\" before switching to \"" + SettingsService.targetScopeLabel(root.pendingScopePick) + "\"?"
        color: PanelStyle.accent
        font.family: PanelStyle.fontFamily
        font.pixelSize: PanelStyle.captionSize
      }

      Row {
        spacing: Style.space(14)

        ConfirmAction {
          text: "SAVE & SWITCH"
          textColor: PanelStyle.accent
          hoverColor: PanelStyle.accent
          onClicked: root.confirmSwitch(true)
        }

        ConfirmAction {
          text: "DISCARD"
          textColor: PanelStyle.mutedText
          hoverColor: PanelStyle.urgent
          onClicked: root.confirmSwitch(false)
        }
      }
    }

    Repeater {
      model: (root.visible && root.pendingScopePick === "") ? root.options : []

      delegate: CursorSurface {
        id: scopeRow
        required property var modelData
        readonly property bool isChosen: modelData.value === root.targetScope

        width: scopeCol.width
        height: Style.space(34)
        current: isChosen
        hasCursor: scopeRowMouse.containsMouse
        pressed: scopeRowMouse.pressed
        accent: PanelStyle.accent

        RowLayout {
          anchors.fill: parent
          anchors.leftMargin: Style.space(14)
          anchors.rightMargin: Style.space(14)
          spacing: Style.space(8)

          Text {
            textFormat: Text.PlainText
            text: ""
            color: scopeRow.isChosen ? PanelStyle.accent : PanelStyle.mutedText
            font.family: PanelStyle.iconFontFamily
            font.pixelSize: PanelStyle.smallSize
            Layout.alignment: Qt.AlignVCenter
          }

          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: scopeRow.modelData.label
            color: scopeRow.isChosen ? PanelStyle.lightForeground : PanelStyle.mutedText
            font.family: PanelStyle.fontFamily
            font.pixelSize: PanelStyle.captionSize
            font.bold: scopeRow.isChosen
            elide: Text.ElideRight
            Layout.alignment: Qt.AlignVCenter
          }
        }

        MouseArea {
          id: scopeRowMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.scopePicked(scopeRow.modelData.value)
        }
      }
    }
  }
}
