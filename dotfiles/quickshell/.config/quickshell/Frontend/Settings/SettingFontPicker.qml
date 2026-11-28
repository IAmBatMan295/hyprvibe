import QtQuick
import QtQuick.Controls
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui

// Expandable font family picker bound to staged SettingsService draft state.
Column {
  id: root

  property string label: "Font family"
  property string hint: ""
  property string currentFamily: ""
  property string overrideKey: ""
  property bool allowInherit: false
  property bool expanded: false

  signal pickedFamily(string family)
  signal clearedOverride()

  width: parent ? parent.width : Style.space(640)
  spacing: Style.space(8)

  SettingRow {
    label: root.label
    hint: root.hint

    Row {
      spacing: Style.space(6)

      Button {
        visible: root.allowInherit && root.overrideKey !== ""
          && SettingsService.draftShellHasKey(root.overrideKey)
        text: "Reset"
        bordered: true
        foreground: PanelStyle.mutedText
        fontFamily: PanelStyle.fontFamily
        fontSize: PanelStyle.captionSize
        horizontalPadding: Style.space(8)
        verticalPadding: Style.space(4)
        onClicked: root.clearedOverride()
      }

      Button {
        clip: true
        width: Math.min(implicitWidth, Math.max(Style.space(130), Math.round(root.width * 0.42)))
        text: (root.currentFamily || "System Default") + (root.expanded ? "  ▴" : "  ▾")
        bordered: true
        active: root.expanded
        foreground: PanelStyle.foreground
        fontFamily: PanelStyle.fontFamily
        fontSize: PanelStyle.captionSize
        horizontalPadding: Style.space(10)
        verticalPadding: Style.space(4)
        onClicked: {
          if (!root.expanded) SettingsService.ensureFontFamiliesLoaded()
          root.expanded = !root.expanded
        }
      }
    }
  }

  BorderSurface {
    id: fontDrop
    visible: root.expanded
    width: parent.width
    height: visible ? Style.space(170) : 0
    color: Style.normalFillFor(PanelStyle.foreground)
    borderSpec: Border.controlSpec("normal", PanelStyle.foreground, PanelStyle.accent)
    radius: PanelStyle.cornerRadius
    padding: Style.space(10)

    Column {
      anchors.fill: parent
      anchors.topMargin: fontDrop.contentTopInset
      anchors.rightMargin: fontDrop.contentRightInset
      anchors.bottomMargin: fontDrop.contentBottomInset
      anchors.leftMargin: fontDrop.contentLeftInset
      spacing: Style.space(8)

      TextField {
        id: filterField
        width: parent.width
        placeholderText: "Filter installed fonts..."
        font.family: PanelStyle.fontFamily
        font.pixelSize: PanelStyle.smallSize
        foreground: PanelStyle.foreground
        verticalPadding: Style.space(4)
      }

      ListView {
        id: fontList
        width: parent.width
        height: parent.height - filterField.height - Style.space(8)
        clip: true
        spacing: Style.space(4)
        boundsBehavior: Flickable.StopAtBounds

        ScrollBar.vertical: PanelScrollBar { id: fontScroll }

        model: {
          var q = filterField.text.trim().toLowerCase()
          var all = SettingsService.fontFamilies || []
          if (!q) return all
          var out = []
          for (var i = 0; i < all.length; i++) {
            if (all[i].toLowerCase().indexOf(q) >= 0) out.push(all[i])
          }
          return out
        }

        delegate: Button {
          required property string modelData
          width: fontList.width - (fontScroll.visible ? fontScroll.width + Style.space(8) : 0)
          leftAlign: true
          text: modelData
          selected: modelData === root.currentFamily
          foreground: selected ? PanelStyle.accent : PanelStyle.foreground
          fontFamily: modelData
          fontSize: PanelStyle.smallSize
          verticalPadding: Style.space(4)
          onClicked: {
            root.pickedFamily(modelData)
            root.expanded = false
          }
        }
      }
    }
  }
}
