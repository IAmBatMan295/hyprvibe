import QtQuick
import QtQuick.Layouts
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui

// Hairline-ledger review queue for staged setting changes across Global, Quickshell & Hyprland (no nested boxes).
Column {
  id: root

  readonly property real bleedX: Style.space(18)

  width: parent ? parent.width : Style.space(640)
  spacing: Style.space(10)

  PanelSectionHeader {
    text: "STAGED CONFIGURATION QUEUE"
    foreground: PanelStyle.foreground
  }

  Text {
    width: parent.width
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: SettingsService.hasPendingChanges
      ? (SettingsService.pendingCount + " saved change" + (SettingsService.pendingCount === 1 ? "" : "s")
        + " ready. Apply updates configs and reloads without closing windows or apps.")
      : "No pending changes staged. Edit any section, click SAVE to queue changes here, or use RESET ALL to stage factory defaults."
    color: PanelStyle.mutedText
    font.family: PanelStyle.fontFamily
    font.pixelSize: PanelStyle.captionSize
  }

  Item {
    id: statusStrip
    visible: SettingsService.applyError !== "" || SettingsService.applyStatus !== ""
    width: parent.width
    implicitHeight: statusLabel.implicitHeight + Style.space(16)
    height: implicitHeight

    Rectangle {
      x: -root.bleedX
      width: parent.width + (root.bleedX * 2)
      height: parent.height
      color: SettingsService.applyError !== ""
        ? Qt.rgba(PanelStyle.urgent.r, PanelStyle.urgent.g, PanelStyle.urgent.b, 0.14)
        : Qt.rgba(PanelStyle.accent.r, PanelStyle.accent.g, PanelStyle.accent.b, 0.12)
    }

    Text {
      id: statusLabel
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      wrapMode: Text.WordWrap
      textFormat: Text.PlainText
      text: SettingsService.applyError !== "" ? SettingsService.applyError : SettingsService.applyStatus
      color: SettingsService.applyError !== "" ? PanelStyle.urgent : PanelStyle.accent
      font.family: PanelStyle.fontFamily
      font.pixelSize: PanelStyle.smallSize
      font.bold: true
    }

    Rectangle {
      x: -root.bleedX
      width: parent.width + (root.bleedX * 2)
      anchors.bottom: parent.bottom
      height: Math.max(1, Style.borderSize)
      antialiasing: false
      color: SettingsService.applyError !== "" ? PanelStyle.urgent : PanelStyle.accent
    }
  }

  PanelSeparator {
    visible: SettingsService.pendingItems.length > 0
    bleedX: root.bleedX
    width: root.width
    foreground: PanelStyle.foreground
  }

  Column {
    width: root.width
    spacing: 0

    Repeater {
      model: SettingsService.pendingItems

      delegate: Item {
        id: itemRow
        required property var modelData
        required property int index

        width: root.width
        implicitHeight: diffRow.implicitHeight + Style.space(16)
        height: implicitHeight

        CursorSurface {
          anchors.fill: parent
          bleedX: root.bleedX
          hasCursor: rowMouse.containsMouse
          showHairline: itemRow.index < SettingsService.pendingItems.length - 1
          accent: PanelStyle.accent
          foreground: PanelStyle.foreground
        }

        MouseArea {
          id: rowMouse
          anchors.fill: parent
          hoverEnabled: true
          acceptedButtons: Qt.NoButton
        }

        RowLayout {
          id: diffRow
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.leftMargin: Style.space(6)
          anchors.rightMargin: Style.space(6)
          spacing: Style.space(12)

          Column {
            Layout.fillWidth: true
            spacing: Style.space(2)

            RowLayout {
              width: parent.width
              spacing: Style.space(8)

              Text {
                textFormat: Text.PlainText
                text: "[" + (itemRow.modelData.scopeBadge || "GLOBAL") + "]"
                color: itemRow.modelData.scope === "all"
                  ? PanelStyle.urgent
                  : (itemRow.modelData.scope === "global" ? PanelStyle.mutedText : PanelStyle.accent)
                font.family: PanelStyle.headingFontFamily
                font.pixelSize: PanelStyle.captionSize
                font.bold: true
              }

              Text {
                textFormat: Text.PlainText
                text: itemRow.modelData.sectionLabel
                color: PanelStyle.mutedText
                font.family: PanelStyle.fontFamily
                font.pixelSize: PanelStyle.captionSize
              }

              Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: itemRow.modelData.label
                color: PanelStyle.foreground
                font.family: PanelStyle.fontFamily
                font.pixelSize: PanelStyle.bodySize
                font.bold: true
                elide: Text.ElideRight
              }
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: itemRow.modelData.fromText + "  →  " + itemRow.modelData.toText
              color: PanelStyle.mutedText
              font.family: PanelStyle.monoFontFamily
              font.pixelSize: PanelStyle.captionSize
              elide: Text.ElideRight
            }
          }

          Item {
            id: undoBtn
            enabled: !SettingsService.applying
            implicitWidth: undoLabel.implicitWidth + Style.space(12)
            implicitHeight: Style.space(28)

            Text {
              id: undoLabel
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "UNDO"
              color: !undoBtn.enabled
                ? Qt.rgba(PanelStyle.mutedText.r, PanelStyle.mutedText.g, PanelStyle.mutedText.b, 0.48)
                : (undoMouse.containsMouse ? PanelStyle.urgent : PanelStyle.mutedText)
              font.family: PanelStyle.fontFamily
              font.pixelSize: PanelStyle.captionSize
              font.bold: true
              font.letterSpacing: 1.0
            }

            MouseArea {
              id: undoMouse
              anchors.fill: parent
              hoverEnabled: true
              enabled: undoBtn.enabled
              cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
              onClicked: SettingsService.revertPendingItem(itemRow.modelData)
            }
          }
        }
      }
    }
  }
}
