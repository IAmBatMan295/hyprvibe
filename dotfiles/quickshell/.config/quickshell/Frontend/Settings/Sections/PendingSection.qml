import QtQuick
import QtQuick.Layouts
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui

// Right-pane review queue for staged setting changes across Global, Quickshell & Hyprland.
Column {
  id: root

  width: parent ? parent.width : Style.space(640)
  spacing: Style.space(12)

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
      : "No pending changes staged. Edit any section, click Save to queue changes here, or use Reset All in the sidebar to stage factory defaults."
    color: PanelStyle.mutedText
    font.family: PanelStyle.fontFamily
    font.pixelSize: PanelStyle.captionSize
  }

  BorderSurface {
    id: statusCard
    visible: SettingsService.applyError !== "" || SettingsService.applyStatus !== ""
    width: parent.width
    implicitHeight: statusLabel.implicitHeight + contentTopInset + contentBottomInset
    height: implicitHeight
    color: SettingsService.applyError !== ""
      ? Util.alpha(PanelStyle.urgent, 0.16)
      : Util.alpha(PanelStyle.accent, 0.14)
    borderSpec: Border.flat(SettingsService.applyError !== "" ? PanelStyle.urgent : PanelStyle.accent, 1)
    radius: PanelStyle.cornerRadius
    padding: Style.space(10)

    Text {
      id: statusLabel
      x: statusCard.contentLeftInset
      y: statusCard.contentTopInset
      width: Math.max(0, statusCard.width - statusCard.contentLeftInset - statusCard.contentRightInset)
      wrapMode: Text.WordWrap
      textFormat: Text.PlainText
      text: SettingsService.applyError !== "" ? SettingsService.applyError : SettingsService.applyStatus
      color: SettingsService.applyError !== "" ? PanelStyle.urgent : PanelStyle.accent
      font.family: PanelStyle.fontFamily
      font.pixelSize: PanelStyle.smallSize
      font.bold: true
    }
  }

  Repeater {
    model: SettingsService.pendingItems

    delegate: BorderSurface {
      id: itemCard
      required property var modelData
      width: root.width
      implicitHeight: diffRow.implicitHeight + contentTopInset + contentBottomInset
      height: implicitHeight
      color: PanelStyle.darkBackground
      borderSpec: Border.flat(PanelStyle.subtleBorder, 1)
      radius: PanelStyle.cornerRadius
      padding: Style.space(10)

      RowLayout {
        id: diffRow
        x: itemCard.contentLeftInset
        y: itemCard.contentTopInset
        width: Math.max(0, itemCard.width - itemCard.contentLeftInset - itemCard.contentRightInset)
        spacing: Style.space(12)

        Column {
          Layout.fillWidth: true
          spacing: Style.space(2)

          RowLayout {
            width: parent.width
            spacing: Style.space(8)

            Text {
              textFormat: Text.PlainText
              text: "[" + (modelData.scopeBadge || "GLOBAL") + "]"
              color: modelData.scope === "all"
                ? PanelStyle.urgent
                : (modelData.scope === "global" ? PanelStyle.mutedText : PanelStyle.accent)
              font.family: PanelStyle.headingFontFamily
              font.pixelSize: PanelStyle.captionSize
              font.bold: true
            }

            Text {
              textFormat: Text.PlainText
              text: modelData.sectionLabel
              color: PanelStyle.mutedText
              font.family: PanelStyle.fontFamily
              font.pixelSize: PanelStyle.captionSize
            }

            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: modelData.label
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
            text: modelData.fromText + "  ->  " + modelData.toText
            color: PanelStyle.mutedText
            font.family: PanelStyle.monoFontFamily
            font.pixelSize: PanelStyle.captionSize
            elide: Text.ElideRight
          }
        }

        Button {
          text: "Undo"
          bordered: true
          enabled: !SettingsService.applying
          foreground: PanelStyle.mutedText
          fontFamily: PanelStyle.fontFamily
          fontSize: PanelStyle.captionSize
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(4)
          onClicked: SettingsService.revertPendingItem(modelData)
        }
      }
    }
  }
}
