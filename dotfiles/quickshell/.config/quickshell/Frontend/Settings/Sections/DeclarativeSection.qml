import QtQuick
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import ".."

// Small schema-driven renderer for pure-declarative Settings sections
// (global_screensaver, theme_surfaces, theme_hyprland).
Column {
  id: root

  property string sectionId: ""

  readonly property var spec: SettingsService.declarativeSection(root.sectionId)

  function _labelOf(item) {
    if (item.label) return item.label
    var entry = SettingsService.schemaEntry(item.key)
    return entry ? entry.label : item.key
  }

  function _readVal(item) {
    if (item.store === "global-shell") {
      return item.kind === "slider"
        ? (item.integer ? SettingsService.draftGlobalInt([item.key], item.fallback) : SettingsService.draftGlobalReal([item.key], item.fallback))
        : SettingsService.draftGlobalStr([item.key], item.fallback)
    }
    if (item.store === "hypr-theme") {
      if (item.kind === "toggle") return SettingsService.draftThemeHyprBool(item.field)
      return item.integer ? SettingsService.draftThemeHyprInt(item.field) : SettingsService.draftThemeHyprReal(item.field)
    }
    if (item.kind === "toggle") return SettingsService.draftThemeBool([item.key], !!item.fallback)
    if (item.kind === "choices") return SettingsService.draftThemeStr([item.key], String(item.fallback || ""))
    return item.integer ? SettingsService.draftThemeInt([item.key], item.fallback) : SettingsService.draftThemeReal([item.key], item.fallback)
  }

  function _writeVal(item, val) {
    var nextVal = (item.kind === "slider")
      ? (item.integer ? Math.round(val) : Number(Number(val).toFixed(2)))
      : val
    if (item.store === "global-shell") SettingsService.setDraftGlobalOverride(item.key, nextVal)
    else if (item.store === "hypr-theme") SettingsService.setDraftThemeHyprField(item.field, nextVal)
    else SettingsService.setDraftThemeSetting(item.key, nextVal)
  }

  width: parent ? parent.width : Style.space(640)
  spacing: Style.space(12)

  Text {
    visible: !!(root.spec && root.spec.description)
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: (root.spec && root.spec.description) ? root.spec.description : ""
    color: PanelStyle.mutedText
    font.family: PanelStyle.fontFamily
    font.pixelSize: PanelStyle.captionSize
  }

  Repeater {
    model: (root.spec && root.spec.groups) ? root.spec.groups : []

    delegate: Column {
      id: groupCol
      required property var modelData
      required property int index

      width: root.width
      spacing: Style.space(12)

      PanelSeparator {
        visible: groupCol.index > 0
        bleedX: Style.space(18)
        foreground: PanelStyle.foreground
      }

      PanelSectionHeader {
        text: groupCol.modelData.title
        foreground: PanelStyle.foreground
      }

      Repeater {
        model: groupCol.modelData.items || []

        delegate: Loader {
          id: controlLoader
          required property var modelData
          width: groupCol.width
          sourceComponent: modelData.kind === "toggle"
            ? toggleComp
            : (modelData.kind === "choices" ? choicesComp : sliderComp)

          onLoaded: {
            if (item && "spec" in item) item.spec = controlLoader.modelData
          }
        }
      }
    }
  }

  Component {
    id: sliderComp
    SettingSlider {
      property var spec: ({})
      width: parent ? parent.width : 0
      label: spec.key ? root._labelOf(spec) : ""
      hint: spec.hint || ""
      value: spec.key ? Number(root._readVal(spec)) : 0
      minimum: spec.min !== undefined ? spec.min : 0
      maximum: spec.max !== undefined ? spec.max : 1
      step: spec.step !== undefined ? spec.step : 0.05
      integer: !!spec.integer
      displayScale: spec.displayScale !== undefined ? spec.displayScale : 1
      decimals: spec.decimals !== undefined ? spec.decimals : 0
      suffix: spec.suffix || ""
      onMovedValue: function(v) { if (spec.key) root._writeVal(spec, v) }
    }
  }

  Component {
    id: toggleComp
    SettingToggle {
      property var spec: ({})
      width: parent ? parent.width : 0
      label: spec.key ? root._labelOf(spec) : ""
      hint: spec.hint || ""
      checked: spec.key ? !!root._readVal(spec) : false
      onToggledValue: function(v) { if (spec.key) root._writeVal(spec, v) }
    }
  }

  Component {
    id: choicesComp
    SettingChoices {
      property var spec: ({})
      width: parent ? parent.width : 0
      label: spec.key ? root._labelOf(spec) : ""
      hint: spec.hint || ""
      currentValue: spec.key ? root._readVal(spec) : ""
      options: spec.options || []
      onSelectedValue: function(v) { if (spec.key) root._writeVal(spec, v) }
    }
  }
}
