import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Services.Pipewire
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import "../Ui/PanelCursorModel.js" as CursorModel

// Launcher-aligned Audio mixer widget & popup (Output / Input / Streams).
BarPopoutPanel {
  id: root
  moduleName: "hyprvibe.audio"
  titleText: "Audio"
  service: AudioService
  iconText: AudioService.outputIcon()
  iconTooltip: !AudioService.anyAudible
    ? "Audio: Muted"
    : ("Playing at " + Math.round(AudioService.outputVolume * 100) + "%")

  focusSection: "output"
  selectedIndex: -1

  property real wheelAccumulator: 0
  readonly property bool headerHasCursor: cursorActive && focusSection === "header"

  readonly property var cursorSections: {
    var list = [
      { id: "output", count: AudioService.displayAudioSinks.length, floor: -1, horizontal: "none" }
    ]
    if (AudioService.displayAudioSources.length > 0 || !!AudioService.source) {
      list.push({
        id: "input",
        count: AudioService.displayAudioSources.length,
        floor: AudioService.source ? -1 : 0,
        horizontal: "none"
      })
    }
    if (AudioService.displayAudioStreams.length > 0) {
      list.push({ id: "streams", count: AudioService.displayAudioStreams.length, floor: 0, horizontal: "none" })
    }
    return list
  }

  function moveCursor(delta) {
    applyCursorState(CursorModel.moveVertical(cursorState(), delta, cursorSections, 1, {}))
  }

  function adjustVolume(delta) {
    if (focusSection === "output" && selectedIndex === -1) {
      AudioService.setOutputVolume(AudioService.outputVolume + delta)
      return
    }
    if (focusSection === "input" && selectedIndex === -1) {
      AudioService.setInputVolume(AudioService.inputVolume + delta)
      return
    }
    if (focusSection === "streams" && selectedIndex >= 0 && selectedIndex < AudioService.displayAudioStreams.length) {
      var s = AudioService.displayAudioStreams[selectedIndex]
      if (s) AudioService.setNodeVolumeById(s.id, s.volume + delta)
    }
  }

  function activateCursor() {
    if (focusSection === "header") { AudioService.toggleAllMuted(); return }
    if (focusSection === "output") {
      if (selectedIndex === -1) { AudioService.toggleOutputMute(); return }
      var sink = AudioService.displayAudioSinks[selectedIndex]
      if (sink) AudioService.setDefaultSinkById(sink.id)
      return
    }
    if (focusSection === "input") {
      if (selectedIndex === -1) { AudioService.toggleInputMute(); return }
      var src = AudioService.displayAudioSources[selectedIndex]
      if (src) AudioService.setDefaultSourceById(src.id)
      return
    }
    if (focusSection === "streams" && selectedIndex >= 0) {
      var st = AudioService.displayAudioStreams[selectedIndex]
      if (st) AudioService.toggleNodeMuteById(st.id)
    }
  }

  function resetScroll() {
    var sa = root.bodyItem ? root.bodyItem.scrollArea : null
    if (!sa) return
    var flick = sa.contentItem
    if (flick && flick.contentY !== undefined) flick.contentY = 0
  }

  function ensureCursorVisible(item) {
    var sa = root.bodyItem ? root.bodyItem.scrollArea : null
    if (!item || !sa) return
    var flick = sa.contentItem
    if (!flick || flick.contentY === undefined) return
    var margin = 6
    var maxY = Math.max(0, (flick.contentHeight || 0) - flick.height)
    var targetY = flick.contentY
    if (maxY <= Style.space(24) || (root.focusSection === "output" && root.selectedIndex === -1)) {
      targetY = 0
    } else {
      var pt = item.mapToItem(flick.contentItem || flick, 0, 0)
      var top = pt.y
      var bottom = top + (item.height || 0)
      var viewTop = flick.contentY
      var viewBottom = viewTop + flick.height
      if (top < viewTop + margin) targetY = Math.max(0, Math.min(maxY, top - margin))
      else if (bottom > viewBottom - margin) targetY = Math.max(0, Math.min(maxY, bottom + margin - flick.height))
    }
    if (Math.abs(flick.contentY - targetY) < 0.5) return
    if (PanelStyle.drawerAnimMs > 0) {
      scrollCursorAnim.stop()
      scrollCursorAnim.target = flick
      scrollCursorAnim.from = flick.contentY
      scrollCursorAnim.to = targetY
      scrollCursorAnim.start()
    } else {
      flick.contentY = targetY
    }
  }

  function clampCursor() {
    applyCursorState(CursorModel.clampState(cursorState(), cursorSections, 1, {}))
  }

  NumberAnimation {
    id: scrollCursorAnim
    property: "contentY"
    duration: PanelStyle.drawerAnimMs
    easing.type: Easing.OutCubic
  }

  onOpenedChanged: {
    if (opened) {
      focusSection = "output"
      selectedIndex = -1
      cursorActive = false
      Qt.callLater(resetScroll)
    }
  }

  onButtonPressed: function(b) {
    if (b === Qt.RightButton) AudioService.toggleAllMuted()
  }

  onButtonWheelMoved: function(delta) {
    if (!AudioService.hasOutput) return
    var wheel = Util.wheelSteps(root.wheelAccumulator, delta)
    root.wheelAccumulator = wheel.remainder
    if (wheel.steps === 0) return
    AudioService.setOutputVolume(AudioService.outputVolume + wheel.steps * 0.05)
  }

  onMoveRequested: function(dx, dy) {
    if (!root.cursorActive) { root.cursorActive = true; return }
    if (dy !== 0) root.moveCursor(dy)
    else if (dx !== 0) root.adjustVolume(dx * 0.05)
  }
  onActivateRequested: if (root.cursorActive) root.activateCursor()
  onKeyCloseRequested: root.close()
  onKeyText: function(t) {
    if (t === "m" || t === "M") {
      if (!root.cursorActive) return
      if (root.focusSection === "streams" && root.selectedIndex >= 0 && root.selectedIndex < AudioService.displayAudioStreams.length) {
        var s = AudioService.displayAudioStreams[root.selectedIndex]
        if (s) AudioService.toggleNodeMuteById(s.id)
      } else if (root.focusSection === "input") {
        AudioService.toggleInputMute()
      } else {
        AudioService.toggleOutputMute()
      }
    }
  }

  Connections {
    target: AudioService
    function onModelsRefreshed() { root.clampCursor() }
  }

  headerActions: Component {
    ToggleSwitch {
      id: powerSwitch
      checked: AudioService.anyAudible
      hasCursor: root.headerHasCursor
      foreground: PanelStyle.foreground
      onHovered: function(on) { if (on) root.setHeaderCursor(0) }
      onToggled: AudioService.toggleAllMuted()

      PanelToolTip {
        visible: powerSwitch.containsMouse
        text: AudioService.toggleHint
        fontFamily: PanelStyle.fontFamily
      }
    }
  }

  body: Component {
    Item {
      id: bodyRoot
      property alias scrollArea: scrollArea
      width: parent ? parent.width : 0
      implicitHeight: scrollArea.viewportHeight

      ScrollView {
        id: scrollArea
        readonly property real viewportHeight: Math.min(
          panelColumn.implicitHeight,
          root.maxListViewportHeight(bodyRoot, scrollArea)
        )
        x: -root.panelPadding
        width: parent.width + (root.panelPadding * 2)
        implicitHeight: viewportHeight
        height: viewportHeight
        padding: 0
        clip: true
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ScrollBar.vertical: PanelScrollBar {
          id: audioScroll
          parent: scrollArea
          anchors.rightMargin: Style.space(2)
          policy: panelColumn.implicitHeight > scrollArea.height ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
        }
        Binding {
          target: scrollArea.contentItem
          property: "interactive"
          value: panelColumn.implicitHeight > scrollArea.height
        }
        Binding {
          target: scrollArea.contentItem
          property: "boundsBehavior"
          value: Flickable.StopAtBounds
        }

        SmoothWheelScroller {
          parent: scrollArea
          z: 5
          target: scrollArea.contentItem
          scrollBar: audioScroll
          wheelStepPx: Style.space(52)
        }

        Column {
          id: panelColumn
          x: root.panelPadding
          width: scrollArea.width - (root.panelPadding * 2) - (audioScroll.visible ? audioScroll.width + Style.space(6) : 0)
          spacing: Style.space(8)

          AudioDeviceSection {
            width: parent.width
            sectionKey: "output"
            headerText: "OUTPUT"
            devices: AudioService.displayAudioSinks
            showSlider: true
            sliderEnabled: !!AudioService.sink
            volume: AudioService.outputVolume
            muted: AudioService.outputMuted
            onVolumeMoved: function(v) { AudioService.setOutputVolume(v) }
            onMuteToggled: AudioService.toggleOutputMute()
          }

          PanelSeparator {
            visible: !!AudioService.source || AudioService.displayAudioSources.length > 0
            bleedX: root.panelPadding
          }

          AudioDeviceSection {
            width: parent.width
            visible: !!AudioService.source || AudioService.displayAudioSources.length > 0
            sectionKey: "input"
            headerText: "INPUT"
            devices: AudioService.displayAudioSources
            showSlider: !!AudioService.source
            sliderEnabled: !!AudioService.source
            volume: AudioService.inputVolume
            muted: AudioService.inputMuted
            onVolumeMoved: function(v) { AudioService.setInputVolume(v) }
            onMuteToggled: AudioService.toggleInputMute()
          }

          PanelSeparator {
            visible: AudioService.displayAudioStreams.length > 0
            bleedX: root.panelPadding
          }

          Column {
            width: parent.width
            spacing: 0
            visible: AudioService.displayAudioStreams.length > 0

            PanelSectionHeader {
              text: "APP STREAMS"
              foreground: PanelStyle.foreground
              bottomPad: Style.space(4)
            }

            Repeater {
              model: AudioService.displayAudioStreams

              StreamRow {
                required property var modelData
                required property int index
                width: panelColumn.width
                node: modelData
                rowIndex: index
              }
            }
          }
        }
      }
    }
  }

  component AudioDeviceSection: Column {
    id: sec
    required property string sectionKey
    required property string headerText
    required property var devices
    required property bool showSlider
    required property bool sliderEnabled
    required property real volume
    required property bool muted

    signal volumeMoved(real value)
    signal muteToggled()

    spacing: 0

    Item {
      width: parent.width
      implicitHeight: Math.max(secHeader.implicitHeight, secPercent.implicitHeight) + Style.space(2)

      PanelSectionHeader {
        id: secHeader
        text: sec.headerText
        foreground: PanelStyle.foreground
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        id: secPercent
        textFormat: Text.PlainText
        text: Math.round((secSlider.dragging ? secSlider.liveValue : sec.volume) * 100) + "%"
        color: PanelStyle.accent
        font.family: PanelStyle.monoFontFamily
        font.pixelSize: PanelStyle.captionSize
        font.bold: true
        anchors.right: parent.right
        anchors.rightMargin: Style.space(4)
        anchors.verticalCenter: parent.verticalCenter
        opacity: sec.muted ? 0.5 : 1.0
      }
    }

    CursorSurface {
      id: sliderRow
      visible: sec.showSlider
      width: parent.width
      height: PanelStyle.rowHeightSlider
      hasCursor: root.cursorActive && root.focusSection === sec.sectionKey && root.selectedIndex === -1
      onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(sliderRow)
      bleedX: root.panelPadding
      showHairline: sec.devices.length > 0

      PanelSlider {
        id: secSlider
        bar: root.bar
        anchors.fill: parent
        anchors.leftMargin: Style.space(8)
        anchors.rightMargin: Style.space(8)
        minimum: 0
        maximum: 1
        step: 0.05
        value: sec.volume
        fillColor: PanelStyle.accent
        knobColor: PanelStyle.lightForeground
        opacity: sec.muted ? 0.5 : 1.0
        enabled: sec.sliderEnabled

        onMoved: function(v) { sec.volumeMoved(v) }
        onRightClicked: sec.muteToggled()
      }

      HoverHandler {
        onHoveredChanged: if (hovered) root.setCursor(sec.sectionKey, -1, false)
      }
    }

    Repeater {
      model: sec.devices

      AudioDeviceRow {
        required property var modelData
        required property int index
        width: sec.width
        node: modelData
        rowIndex: index
        sectionKey: sec.sectionKey
        isLast: index === sec.devices.length - 1
      }
    }
  }

  component AudioDeviceRow: LedgerRow {
    id: devRow
    required property var node
    required property int rowIndex
    required property string sectionKey
    property bool isLast: false

    readonly property bool isInput: sectionKey === "input"
    readonly property bool isActive: isInput
      ? ((Pipewire.preferredDefaultAudioSource && node && Pipewire.preferredDefaultAudioSource.id === node.id)
         || (AudioService.source && node && AudioService.source.id === node.id))
      : ((Pipewire.preferredDefaultAudioSink && node && Pipewire.preferredDefaultAudioSink.id === node.id)
         || (AudioService.sink && node && AudioService.sink.id === node.id))

    hasCursor: root.cursorActive && root.focusSection === sectionKey && root.selectedIndex === rowIndex
    onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(devRow)
    current: isActive
    bleedX: root.panelPadding
    showHairline: !isLast
    iconText: devRow.node ? (devRow.node.glyph || (devRow.isInput ? "󰍬" : "󰓃")) : ""
    iconColor: devRow.isActive ? PanelStyle.accent : (devRow.hasCursor ? PanelStyle.lightForeground : PanelStyle.mutedText)
    titleText: devRow.node ? (devRow.node.label || "Unknown") : "Unknown"
    titleColor: (devRow.isActive || devRow.hasCursor) ? PanelStyle.lightForeground : PanelStyle.mutedText
    titleBold: devRow.isActive || devRow.hasCursor

    onRowHover: function(hovered) {
      if (hovered) root.setCursor(devRow.sectionKey, devRow.rowIndex, false)
    }
    onRowClicked: {
      if (!devRow.node) return
      if (devRow.isInput) AudioService.setDefaultSourceById(devRow.node.id)
      else AudioService.setDefaultSinkById(devRow.node.id)
    }

    rightActions: [
      Text {
        textFormat: Text.PlainText
        text: devRow.isActive ? "" : ""
        color: PanelStyle.accent
        font.family: PanelStyle.iconFontFamily
        font.pixelSize: PanelStyle.smallSize
        width: Style.space(18)
        horizontalAlignment: Text.AlignRight
        anchors.verticalCenter: parent.verticalCenter
      }
    ]
  }

  component StreamRow: CursorSurface {
    id: streamRow
    required property var node
    required property int rowIndex

    readonly property real streamVolume: node ? Number(node.volume || 0) : 0
    readonly property bool streamMuted: node ? !!node.muted : false
    property bool _dragOwned: false
    property real _dragTargetVolume: -1

    onNodeChanged: _dragTargetVolume = -1
    Component.onDestruction: {
      if (_dragOwned) {
        _dragOwned = false
        AudioService.endStreamDrag()
      }
    }

    hasCursor: root.cursorActive && root.focusSection === "streams" && root.selectedIndex === rowIndex
    onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(streamRow)
    current: false
    bleedX: root.panelPadding
    showHairline: rowIndex < AudioService.displayAudioStreams.length - 1
    pressed: false
    implicitHeight: Math.max(PanelStyle.rowHeightStream, streamColumn.implicitHeight + Style.space(12))

    Column {
      id: streamColumn
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(2)

      Row {
        width: parent.width
        spacing: Style.space(8)

        Text {
          id: streamMuteIcon
          textFormat: Text.PlainText
          text: streamRow.streamMuted ? "󰝟" : "󰕾"
          color: PanelStyle.foreground
          font.family: PanelStyle.iconFontFamily
          font.pixelSize: PanelStyle.titleSize
          width: Style.space(20)
          horizontalAlignment: Text.AlignLeft
          anchors.verticalCenter: parent.verticalCenter
          opacity: streamRow.streamMuted ? 0.5 : 1.0

          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              if (streamRow.node) AudioService.toggleNodeMuteById(streamRow.node.id)
            }
          }
        }

        Text {
          textFormat: Text.PlainText
          text: streamRow.node ? (streamRow.node.label || "Stream") : "Stream"
          color: PanelStyle.foreground
          font.family: PanelStyle.fontFamily
          font.pixelSize: PanelStyle.bodySize
          elide: Text.ElideRight
          width: parent.width - streamMuteIcon.width - streamPct.width - Style.space(16)
          anchors.verticalCenter: parent.verticalCenter
        }

        Text {
          id: streamPct
          textFormat: Text.PlainText
          text: Math.round((streamSlider.dragging ? streamSlider.liveValue : (streamRow._dragTargetVolume >= 0 ? streamRow._dragTargetVolume : streamRow.streamVolume)) * 100) + "%"
          color: PanelStyle.accent
          font.family: PanelStyle.monoFontFamily
          font.pixelSize: PanelStyle.captionSize
          font.bold: true
          width: Style.space(36)
          horizontalAlignment: Text.AlignRight
          anchors.verticalCenter: parent.verticalCenter
          opacity: streamRow.streamMuted ? 0.5 : 1.0
        }
      }

      PanelSlider {
        id: streamSlider
        bar: root.bar
        width: parent.width
        minimum: 0
        maximum: 1.5
        step: 0.05
        value: streamRow._dragTargetVolume >= 0 ? streamRow._dragTargetVolume : streamRow.streamVolume
        fillColor: PanelStyle.accent
        knobColor: PanelStyle.lightForeground
        opacity: streamRow.streamMuted ? 0.5 : 1.0

        onDraggingChanged: {
          if (dragging) {
            streamRow._dragOwned = true
            streamRow._dragTargetVolume = liveValue
            AudioService.beginStreamDrag()
          } else if (streamRow._dragOwned) {
            streamRow._dragOwned = false
            AudioService.endStreamDrag()
          }
        }
        onMoved: function(v) {
          streamRow._dragTargetVolume = v
          if (streamRow.node) AudioService.setNodeVolumeById(streamRow.node.id, v)
        }
        onRightClicked: {
          if (streamRow.node) AudioService.toggleNodeMuteById(streamRow.node.id)
        }
      }
    }

    MouseArea {
      id: streamMouse
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.NoButton
      propagateComposedEvents: true
      onContainsMouseChanged: if (containsMouse) root.setCursor("streams", streamRow.rowIndex, false)
    }
  }
}
