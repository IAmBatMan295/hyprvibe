import QtQuick
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import ".."

// Global structural controls for Quickshell Bar edge, autohide, widgets, ordering, and clock (~/.config/quickshell/user-shell.json).
// Bar height, transparency, and typography live under PER-THEME / Bar & Panels.
Column {
  id: root

  width: parent ? parent.width : Style.space(640)
  spacing: Style.space(12)

  Text {
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: "Global Bar position, widgets, and layout (~/.config/quickshell/user-shell.json). Visual size & transparency live in PER-THEME / Bar & Panels."
    color: PanelStyle.mutedText
    font.family: PanelStyle.fontFamily
    font.pixelSize: PanelStyle.captionSize
  }

  PanelSectionHeader {
    text: "POSITION & BEHAVIOR"
    foreground: PanelStyle.foreground
  }

  SettingChoices {
    label: "Bar screen edge"
    currentValue: SettingsService.draftBarConfig.position || "top"
    options: [
      { label: "Top", value: "top" },
      { label: "Bottom", value: "bottom" },
      { label: "Left", value: "left" },
      { label: "Right", value: "right" }
    ]
    onSelectedValue: function(v) { SettingsService.setDraftBarField("position", v) }
  }

  SettingToggle {
    label: "Autohide bar"
    hint: "Reveal on edge hover or SUPER+W"
    checked: SettingsService.draftBarConfig.autohide === true
    onToggledValue: function(v) { SettingsService.setDraftBarField("autohide", v) }
  }

  PanelSeparator { foreground: PanelStyle.foreground }

  PanelSectionHeader {
    text: "BAR WIDGETS"
    foreground: PanelStyle.foreground
  }

  Repeater {
    model: SettingsService.builtInWidgets

    delegate: SettingToggle {
      required property var modelData
      label: modelData.label
      hint: modelData.region.toUpperCase() + " region"
      checked: SettingsService.draftHasBarWidget(modelData.region, modelData.id)
      onToggledValue: function(v) { SettingsService.toggleDraftBarWidget(modelData.region, modelData.id, v) }
    }
  }

  PanelSeparator { foreground: PanelStyle.foreground }

  PanelSectionHeader {
    text: "RIGHT SECTION ORDER"
    foreground: PanelStyle.foreground
  }

  Repeater {
    model: (SettingsService.draftBarConfig.layout && SettingsService.draftBarConfig.layout.right)
      ? SettingsService.draftBarConfig.layout.right : []

    delegate: Item {
      required property var modelData
      required property int index
      readonly property var arr: (SettingsService.draftBarConfig.layout && SettingsService.draftBarConfig.layout.right)
        ? SettingsService.draftBarConfig.layout.right : []
      readonly property string rawId: String((modelData && modelData.id) ? modelData.id : modelData)

      width: root.width
      implicitHeight: Math.max(Style.space(30), orderActions.implicitHeight + Style.space(4))

      Text {
        anchors.left: parent.left
        anchors.right: orderActions.left
        anchors.rightMargin: Style.space(12)
        anchors.verticalCenter: parent.verticalCenter
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: SettingsService.widgetLabel(rawId)
        color: PanelStyle.foreground
        font.family: PanelStyle.fontFamily
        font.pixelSize: PanelStyle.smallSize
      }

      Row {
        id: orderActions
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(6)

        Button {
          text: "↑"
          bordered: true
          enabled: index > 0
          foreground: enabled ? PanelStyle.foreground : PanelStyle.mutedText
          fontFamily: PanelStyle.fontFamily
          fontSize: PanelStyle.captionSize
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(2)
          onClicked: SettingsService.moveDraftBarWidget("right", index, index - 1)
        }

        Button {
          text: "↓"
          bordered: true
          enabled: index < arr.length - 1
          foreground: enabled ? PanelStyle.foreground : PanelStyle.mutedText
          fontFamily: PanelStyle.fontFamily
          fontSize: PanelStyle.captionSize
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(2)
          onClicked: SettingsService.moveDraftBarWidget("right", index, index + 1)
        }
      }
    }
  }

  PanelSeparator { foreground: PanelStyle.foreground }

  PanelSectionHeader {
    text: "CLOCK FORMAT"
    foreground: PanelStyle.foreground
  }

  SettingChoices {
    label: "Clock format preset"
    currentValue: SettingsService.draftClockFormat()
    options: [
      { label: "Compact", value: "ddd d MMM h:mm AP" },
      { label: "Full Date", value: "dddd h:mm AP d MMMM" },
      { label: "24h Time", value: "HH:mm" }
    ]
    onSelectedValue: function(v) { SettingsService.setDraftClockFormat(v) }
  }
}
