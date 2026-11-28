import QtQuick
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import ".."

// Staged draft controls for Quickshell Bar position, widgets, ordering, clock, and per-bar typography.
Column {
  id: root

  width: parent ? parent.width : Style.space(640)
  spacing: Style.space(12)

  Text {
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: "Applies to Quickshell status bar only (~/.config/quickshell/user-shell.json & shell.toml [bar])."
    color: PanelStyle.mutedText
    font.family: PanelStyle.fontFamily
    font.pixelSize: PanelStyle.captionSize
  }

  PanelSectionHeader {
    text: "POSITION & BEHAVIOR"
    foreground: PanelStyle.foreground
    fontFamily: PanelStyle.fontFamily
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

  SettingToggle {
    label: "Transparent bar surface"
    hint: "Blend bar into wallpaper instead of opaque fill"
    checked: SettingsService.draftBarConfig.transparent === true
    onToggledValue: function(v) { SettingsService.setDraftBarField("transparent", v) }
  }

  PanelSeparator { foreground: PanelStyle.foreground }

  PanelSectionHeader {
    text: "BAR WIDGETS"
    foreground: PanelStyle.foreground
    fontFamily: PanelStyle.fontFamily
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
    fontFamily: PanelStyle.fontFamily
  }

  Repeater {
    model: (SettingsService.draftBarConfig.layout && SettingsService.draftBarConfig.layout.right) ? SettingsService.draftBarConfig.layout.right : []

    delegate: Item {
      required property var modelData
      required property int index
      readonly property var arr: (SettingsService.draftBarConfig.layout && SettingsService.draftBarConfig.layout.right) ? SettingsService.draftBarConfig.layout.right : []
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
    text: "CLOCK & BAR OVERRIDES"
    foreground: PanelStyle.foreground
    fontFamily: PanelStyle.fontFamily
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

  SettingFontPicker {
    label: "Bar font family"
    hint: "Inherits Quickshell General font unless overridden here"
    currentFamily: SettingsService.draftShellStr(["bar.font-family", "font.bar-family", "font.family"], Style.resolvedFontFamily)
    overrideKey: "bar.font-family"
    allowInherit: true
    onPickedFamily: function(f) { SettingsService.setDraftShellOverride("bar.font-family", f) }
    onClearedOverride: SettingsService.setDraftShellOverride("bar.font-family", "")
  }

  SettingSlider {
    label: "Bar text size"
    value: SettingsService.draftShellInt(["bar.font-size", "font.body"], Style.font.body)
    minimum: 9
    maximum: 20
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftShellOverride("bar.font-size", Math.round(v)) }
  }

  SettingSlider {
    label: "Horizontal bar height"
    value: SettingsService.draftShellInt(["bar.size-horizontal"], 26)
    minimum: 20
    maximum: 44
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftShellOverride("bar.size-horizontal", Math.round(v)) }
  }

  SettingSlider {
    label: "Bar icon size"
    value: SettingsService.draftShellInt(["bar.icon-font"], 13)
    minimum: 10
    maximum: 22
    step: 1
    integer: true
    suffix: "px"
    onMovedValue: function(v) { SettingsService.setDraftShellOverride("bar.icon-font", Math.round(v)) }
  }
}
