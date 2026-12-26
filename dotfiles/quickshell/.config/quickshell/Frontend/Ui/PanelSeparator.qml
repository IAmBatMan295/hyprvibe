import QtQuick
import qs.Backend.Config
import qs.Frontend.Styles

// Edge-to-edge horizontal section divider matching PanelHeaderBar's splitter.
Item {
  id: root

  property color foreground: ThemeStore.foreground
  property real strength: 0.34
  property real bleedX: 0

  width: parent ? parent.width : implicitWidth
  implicitWidth: 100
  implicitHeight: 1
  height: implicitHeight

  Rectangle {
    x: -root.bleedX
    width: parent.width + (root.bleedX * 2)
    height: parent.height
    antialiasing: false
    color: Qt.rgba(PanelStyle.mutedText.r, PanelStyle.mutedText.g, PanelStyle.mutedText.b, root.strength)
  }
}
