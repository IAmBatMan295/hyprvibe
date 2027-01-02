import QtQuick
import HyprVibeLauncher
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Settings
import qs.Frontend.Styles
import qs.Frontend.Ui

// Staged draft selector for system-wide HyprVibe themes (colors, wallpapers, Hyprland, Quickshell & apps).
Column {
  id: root

  width: parent ? parent.width : Style.space(640)
  spacing: Style.space(12)

  Text {
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: "Applies system-wide across Hyprland borders, wallpapers, Quickshell, terminals, GTK, notifications, and lockscreen."
    color: PanelStyle.mutedText
    font.family: PanelStyle.fontFamily
    font.pixelSize: PanelStyle.captionSize
  }

  PanelSectionHeader {
    text: "ACTIVE THEME"
    foreground: PanelStyle.foreground
  }

  Flow {
    width: parent.width
    spacing: Style.space(8)

    Repeater {
      model: SettingsService.themes

      delegate: Button {
        required property string modelData
        readonly property bool isCurrent: modelData === SettingsService.draftTheme

        text: modelData
        bordered: true
        active: isCurrent
        selected: isCurrent
        foreground: isCurrent ? PanelStyle.accent : PanelStyle.foreground
        fontFamily: PanelStyle.fontFamily
        fontSize: PanelStyle.smallSize
        horizontalPadding: Style.space(12)
        verticalPadding: Style.space(6)
        onClicked: SettingsService.setDraftTheme(modelData)
      }
    }
  }

  PanelSectionHeader {
    text: "ICON PACK"
    foreground: PanelStyle.foreground
  }

  SettingLauncherPicker {
    readonly property string defaultPack: SystemCore.defaultIconPack()
    readonly property string selectedPack: SettingsService.draftGlobalStr(["icons.base"], "")
    readonly property string effectivePack: selectedPack || defaultPack

    label: "Icon pack"
    hint: "Select from installed XDG icon packs (cursor packs filtered). Missing icons fall back through Inherits to Adwaita and hicolor."
    iconText: "󰀻"
    defaultText: defaultPack
    currentValue: effectivePack
    allowReset: true
    canReset: selectedPack.length > 0 && selectedPack !== defaultPack
    onClearedOverride: SettingsService.setDraftGlobalOverride("icons.base", "")
    onPickRequested: {
      SettingsService.requestPicker("icons", {
        title: label,
        current: effectivePack
      }, function(chosen) {
        var pack = String(chosen || "").trim()
        if (pack.length > 0) {
          SettingsService.setDraftGlobalOverride("icons.base", pack === defaultPack ? "" : pack)
        }
      })
    }
  }

  PanelSectionHeader {
    text: "CURSOR THEME"
    foreground: PanelStyle.foreground
  }

  SettingLauncherPicker {
    readonly property string selectedCursor: SettingsService.draftGlobalStr(["cursor.theme"], "")
    readonly property string effectiveCursor: selectedCursor || "Simp1e"

    label: "Cursor theme"
    hint: "Select from installed XCursor and Hyprcursor themes with live sprite preview. Applies across Hyprland, GTK, and XWayland."
    iconText: ""
    defaultText: "Simp1e"
    currentValue: effectiveCursor
    allowReset: true
    canReset: selectedCursor.length > 0 && selectedCursor !== "Simp1e"
    onClearedOverride: SettingsService.setDraftGlobalOverride("cursor.theme", "")
    onPickRequested: {
      SettingsService.requestPicker("cursors", {
        title: label,
        current: effectiveCursor
      }, function(chosen) {
        var cursor = String(chosen || "").trim()
        if (cursor.length > 0) {
          SettingsService.setDraftGlobalOverride("cursor.theme", cursor === "Simp1e" ? "" : cursor)
        }
      })
    }
  }

  SettingSlider {
    label: "Cursor size"
    hint: "Pointer size in pixels across Hyprland, GTK, and XWayland (default 26px)"
    value: SettingsService.draftGlobalInt(["cursor.size"], 26)
    minimum: 16
    maximum: 48
    step: 2
    integer: true
    suffix: "px"
    onMovedValue: function(v) {
      var sz = Math.round(v)
      SettingsService.setDraftGlobalOverride("cursor.size", sz === 26 ? "" : sz)
    }
  }
}
