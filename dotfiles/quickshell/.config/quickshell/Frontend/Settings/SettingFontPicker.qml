import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import HyprVibeLauncher
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui

// Launcher-backed font family picker composed over SettingLauncherPicker with
// a lazily-loaded per-font weight dropdown.
SettingLauncherPicker {
  id: root

  label: "Font family"
  iconText: "󰛖"
  defaultText: "System Default"

  property string roleKey: ""
  property string currentFamily: ""
  property int currentWeight: 0
  property bool allowInherit: false
  property bool _weightPopupOpen: false

  currentValue: root.currentFamily
  allowReset: root.allowInherit

  readonly property var availableWeights: {
    var fam = String(root.currentFamily || "").trim()
    if (!fam) return []
    return SystemCore.listFontWeights(fam) || []
  }
  readonly property bool showWeightPicker: root.availableWeights.length > 1
  readonly property bool _currentWeightMatched: {
    if (root.currentWeight <= 0) return false
    for (var i = 0; i < root.availableWeights.length; ++i) {
      if (Number(root.availableWeights[i].weight) === root.currentWeight) return true
    }
    return false
  }
  readonly property string currentWeightLabel: {
    if (root.currentWeight <= 0) return "Auto"
    for (var i = 0; i < root.availableWeights.length; ++i) {
      if (Number(root.availableWeights[i].weight) === root.currentWeight) {
        return String(root.availableWeights[i].label || root.currentWeight)
      }
    }
    return String(root.currentWeight) + "?"
  }

  signal pickedFamily(string family)
  signal pickedWeight(int weight)

  onPickRequested: {
    SettingsService.requestPicker("fonts", {
      title: root.label,
      current: root.currentFamily,
      roleKey: root.roleKey
    }, function(chosen) {
      if (chosen && String(chosen).trim().length > 0) {
        root.pickedFamily(String(chosen).trim())
      }
    })
  }

  extraControl: [
    Button {
      id: weightBtn
      visible: root.showWeightPicker
      text: root.currentWeightLabel + " ▾"
      bordered: true
      foreground: root._currentWeightMatched ? PanelStyle.accent : PanelStyle.foreground
      fontFamily: PanelStyle.fontFamily
      fontSize: PanelStyle.captionSize
      horizontalPadding: Style.space(8)
      verticalPadding: Style.space(4)
      onClicked: {
        if (weightPopupLoader.item && weightPopupLoader.item.opened) {
          weightPopupLoader.item.close()
        } else {
          root._weightPopupOpen = true
          if (weightPopupLoader.item) weightPopupLoader.item.open()
        }
      }

      Loader {
        id: weightPopupLoader
        active: root._weightPopupOpen
        asynchronous: false
        onLoaded: if (item && root._weightPopupOpen) item.open()

        sourceComponent: Component {
          Popup {
            id: weightPopup
            parent: weightBtn
            y: weightBtn.height + Style.space(4)
            x: Math.round(weightBtn.width - width)
            width: Math.min(Style.space(320), Math.max(Style.space(132), Math.ceil(weightCol.implicitWidth) + padding * 2))
            height: Math.min(Style.space(260), Math.ceil(weightCol.implicitHeight) + padding * 2)
            padding: Style.space(6)
            closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

            onClosed: Qt.callLater(function() {
              if (!weightPopup.opened) root._weightPopupOpen = false
            })

            background: BorderSurface {
              radius: PanelStyle.cornerRadius
              color: ThemeStore.popups.background
              borderSpec: Border.flat(PanelStyle.accent, 1)
            }

            contentItem: Flickable {
              clip: true
              contentWidth: width
              contentHeight: weightCol.implicitHeight
              boundsBehavior: Flickable.StopAtBounds

              ColumnLayout {
                id: weightCol
                width: parent.width
                spacing: Style.space(2)

                Button {
                  Layout.fillWidth: true
                  leftAlign: true
                  text: "Auto (Default)"
                  selected: root.currentWeight <= 0
                  active: root.currentWeight <= 0
                  foreground: root.currentWeight <= 0 ? PanelStyle.accent : PanelStyle.foreground
                  fontFamily: PanelStyle.fontFamily
                  fontSize: PanelStyle.captionSize
                  horizontalPadding: Style.space(8)
                  verticalPadding: Style.space(4)
                  onClicked: {
                    root.pickedWeight(0)
                    weightPopup.close()
                  }
                }

                Repeater {
                  model: root.availableWeights
                  delegate: Button {
                    required property var modelData
                    readonly property int wtVal: Number(modelData.weight)
                    readonly property bool isSel: wtVal === root.currentWeight
                    Layout.fillWidth: true
                    leftAlign: true
                    text: String(modelData.label || wtVal) + " (" + wtVal + ")"
                    selected: isSel
                    active: isSel
                    foreground: isSel ? PanelStyle.accent : PanelStyle.foreground
                    fontFamily: root.currentFamily || PanelStyle.fontFamily
                    fontWeight: wtVal
                    fontSize: PanelStyle.captionSize
                    horizontalPadding: Style.space(8)
                    verticalPadding: Style.space(4)
                    onClicked: {
                      root.pickedWeight(wtVal)
                      weightPopup.close()
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  ]
}
