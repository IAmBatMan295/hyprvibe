import QtQuick
import QtQuick.Controls
import Quickshell.Services.Pipewire
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui

// Launcher-aligned Audio mixer widget & popup (Output / Input / Streams).
PanelShell {
  id: root
  moduleName: "hyprvibe.audio"
  panelItem: panelLoader.item
  readonly property var _scrollArea: panelItem ? panelItem.scrollArea : null

  readonly property real barEdgeInset: button.barEdgeInset

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  property string focusSection: "output"
  property int selectedIndex: -1
  property bool cursorActive: false
  property real wheelAccumulator: 0

  readonly property bool headerHasCursor: cursorActive && focusSection === "header"

  readonly property var visibleSections: {
    var list = []
    if (sectionVisible("output")) list.push("output")
    if (sectionVisible("input")) list.push("input")
    if (sectionVisible("streams")) list.push("streams")
    return list
  }

  function sectionCount(section) {
    if (section === "output") return AudioService.displayAudioSinks.length
    if (section === "input") return AudioService.displayAudioSources.length
    if (section === "streams") return AudioService.displayAudioStreams.length
    return 0
  }

  function sectionVisible(section) {
    if (section === "output") return true
    if (section === "input") return AudioService.displayAudioSources.length > 0 || !!AudioService.source
    if (section === "streams") return AudioService.displayAudioStreams.length > 0
    return false
  }

  function sectionHasSlider(section) {
    if (section === "output") return true
    if (section === "input") return !!AudioService.source
    return false
  }

  function moveCursor(delta) {
    var sections = visibleSections
    if (sections.length === 0) return
    if (focusSection === "header") {
      if (delta > 0) { focusSection = sections[0]; selectedIndex = sectionHasSlider(sections[0]) ? -1 : 0 }
      return
    }
    var sIdx = sections.indexOf(focusSection)
    if (sIdx < 0) { focusSection = sections[0]; selectedIndex = sectionHasSlider(focusSection) ? -1 : 0; return }

    var idx = selectedIndex
    var max = sectionCount(focusSection) - 1
    var hasSlider = sectionHasSlider(focusSection)
    var floor = hasSlider ? -1 : 0

    if (delta > 0) {
      if (idx < max) { selectedIndex = idx + 1; return }
      if (sIdx < sections.length - 1) {
        focusSection = sections[sIdx + 1]
        selectedIndex = sectionHasSlider(focusSection) ? -1 : 0
      }
    } else {
      if (idx > floor) { selectedIndex = idx - 1; return }
      if (sIdx > 0) {
        focusSection = sections[sIdx - 1]
        var prevMax = sectionCount(focusSection) - 1
        selectedIndex = prevMax >= 0 ? prevMax : (sectionHasSlider(focusSection) ? -1 : 0)
      } else {
        focusSection = "header"
      }
    }
  }

  function setHeaderCursor() {
    cursorActive = true
    focusSection = "header"
    selectedIndex = -1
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
      if (s && s.audio) s.audio.volume = Math.max(0, Math.min(1.5, s.audio.volume + delta))
    }
  }

  function activateCursor() {
    if (focusSection === "header") { AudioService.toggleAllMuted(); return }
    if (focusSection === "output") {
      if (selectedIndex === -1) { AudioService.toggleOutputMute(); return }
      var sink = AudioService.displayAudioSinks[selectedIndex]
      if (sink) AudioService.setDefaultSink(sink)
      return
    }
    if (focusSection === "input") {
      if (selectedIndex === -1) { AudioService.toggleInputMute(); return }
      var src = AudioService.displayAudioSources[selectedIndex]
      if (src) AudioService.setDefaultSource(src)
      return
    }
    if (focusSection === "streams" && selectedIndex >= 0) {
      var st = AudioService.displayAudioStreams[selectedIndex]
      if (st && st.audio) st.audio.muted = !st.audio.muted
    }
  }

  function resetScroll() {
    if (!root._scrollArea) return
    var flick = root._scrollArea.contentItem
    if (flick && flick.contentY !== undefined) flick.contentY = 0
  }

  function ensureCursorVisible(item) {
    if (!item || !root._scrollArea) return
    var flick = root._scrollArea.contentItem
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

  NumberAnimation {
    id: scrollCursorAnim
    property: "contentY"
    duration: PanelStyle.drawerAnimMs
    easing.type: Easing.OutCubic
  }

  function clampCursor() {
    var sections = visibleSections
    if (!sections || !sections.length) return
    if (focusSection === "header") return
    if (sections.indexOf(focusSection) < 0) {
      focusSection = visibleSections[0]
      selectedIndex = sectionHasSlider(focusSection) ? -1 : 0
      return
    }
    var count = sectionCount(focusSection)
    var hasSlider = sectionHasSlider(focusSection)
    var floor = hasSlider ? -1 : 0
    if (selectedIndex > count - 1) selectedIndex = Math.max(floor, count - 1)
    if (selectedIndex < floor) selectedIndex = floor
  }

  onOpenedChanged: {
    if (opened) {
      AudioService.acquireConsumer()
      focusSection = "output"
      selectedIndex = -1
      cursorActive = false
      Qt.callLater(resetScroll)
    } else {
      AudioService.releaseConsumer()
    }
  }

  Component.onDestruction: {
    if (opened) AudioService.releaseConsumer()
  }

  Connections {
    target: AudioService
    function onModelsRefreshed() { root.clampCursor() }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: AudioService.outputIcon()
    tooltipText: !AudioService.anyAudible
      ? "Audio: Muted"
      : ("Playing at " + Math.round(AudioService.outputVolume * 100) + "%")
    onPressed: function(b) {
      if (b === Qt.RightButton) AudioService.toggleAllMuted()
      else if (b === Qt.LeftButton) root.toggle()
    }
    onWheelMoved: function(delta) {
      if (!AudioService.hasOutput) return
      var wheel = Util.wheelSteps(root.wheelAccumulator, delta)
      root.wheelAccumulator = wheel.remainder
      if (wheel.steps === 0) return
      AudioService.setOutputVolume(AudioService.outputVolume + wheel.steps * 0.05)
    }
  }

  Loader {
    id: panelLoader
    active: root.panelLoadedActive
    asynchronous: false
    onLoaded: root.attachPanelLoader(panelLoader)

    sourceComponent: Component {
      KeyboardPanel {
        id: panel
        property alias scrollArea: scrollArea
        anchorItem: button
        owner: root
        bar: root.bar
        open: root.opened
        focusTarget: keyCatcher
        contentWidth: panel.fittedContentWidth(Style.space(390))
        contentHeight: panel.fittedContentHeight(outerColumn.implicitHeight, panel.maxPanelContentHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onMoveRequested: function(dx, dy) {
        if (!root.cursorActive) { root.cursorActive = true; return }
        if (dy !== 0) root.moveCursor(dy)
        else if (dx !== 0) root.adjustVolume(dx * 0.05)
      }
      onActivateRequested: if (root.cursorActive) root.activateCursor()
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        if (t === "m" || t === "M") {
          if (!root.cursorActive) return
          if (root.focusSection === "streams" && root.selectedIndex >= 0 && root.selectedIndex < AudioService.displayAudioStreams.length) {
            var s = AudioService.displayAudioStreams[root.selectedIndex]
            if (s && s.audio) s.audio.muted = !s.audio.muted
          } else if (root.focusSection === "input") {
            AudioService.toggleInputMute()
          } else {
            AudioService.toggleOutputMute()
          }
        }
      }

      Column {
        id: outerColumn
        anchors.fill: parent
        spacing: Style.space(6)

        PanelHeaderBar {
          id: headerBar
          bleedX: panel.padding
          iconText: AudioService.outputIcon()
          iconDimmed: AudioService.outputMuted
          titleText: "Audio"

          ToggleSwitch {
            id: powerSwitch
            checked: AudioService.anyAudible
            hasCursor: root.headerHasCursor
            foreground: PanelStyle.foreground
            onHovered: function(on) { if (on) root.setHeaderCursor() }
            onToggled: AudioService.toggleAllMuted()

            PanelToolTip {
              visible: powerSwitch.containsMouse
              text: AudioService.toggleHint
              fontFamily: PanelStyle.fontFamily
            }
          }
        }

        ScrollView {
          id: scrollArea
          readonly property real viewportHeight: Math.min(
            panelColumn.implicitHeight,
            panel.maxListViewportHeight(panel.nonScrollChildrenHeight(outerColumn, scrollArea))
          )
          x: -panel.padding
          width: parent.width + (panel.padding * 2)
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
            x: panel.padding
            width: scrollArea.width - (panel.padding * 2) - (audioScroll.visible ? audioScroll.width + Style.space(6) : 0)
            spacing: Style.space(8)

            // ---- Output ----
            Column {
              width: parent.width
              spacing: 0

              Item {
                width: parent.width
                implicitHeight: Math.max(outputHeader.implicitHeight, outputPercent.implicitHeight) + Style.space(2)

                PanelSectionHeader {
                  id: outputHeader
                  text: "OUTPUT"
                  foreground: PanelStyle.foreground
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                  id: outputPercent
                  textFormat: Text.PlainText
                  text: Math.round((outputSlider.dragging ? outputSlider.liveValue : AudioService.outputVolume) * 100) + "%"
                  color: PanelStyle.accent
                  font.family: PanelStyle.monoFontFamily
                  font.pixelSize: PanelStyle.captionSize
                  font.bold: true
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(4)
                  anchors.verticalCenter: parent.verticalCenter
                  opacity: AudioService.outputMuted ? 0.5 : 1.0
                }
              }

              CursorSurface {
                id: outputSliderRow
                width: parent.width
                height: PanelStyle.rowHeightSlider
                hasCursor: root.cursorActive && root.focusSection === "output" && root.selectedIndex === -1
                onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(outputSliderRow)
                foreground: PanelStyle.foreground
                bleedX: panel.padding
                showHairline: AudioService.displayAudioSinks.length > 0

                PanelSlider {
                  id: outputSlider
                  bar: root.bar
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(8)
                  anchors.rightMargin: Style.space(8)
                  minimum: 0
                  maximum: 1
                  step: 0.05
                  value: AudioService.outputVolume
                  fillColor: PanelStyle.accent
                  knobColor: PanelStyle.lightForeground
                  opacity: AudioService.outputMuted ? 0.5 : 1.0
                  enabled: !!AudioService.sink

                  onMoved: function(v) { AudioService.setOutputVolume(v) }
                  onRightClicked: AudioService.toggleOutputMute()
                }

                HoverHandler {
                  onHoveredChanged: if (hovered) {
                    root.cursorActive = true
                    root.focusSection = "output"
                    root.selectedIndex = -1
                  }
                }
              }

              Repeater {
                model: AudioService.displayAudioSinks

                AudioDeviceRow {
                  required property var modelData
                  required property int index
                  width: panelColumn.width
                  node: modelData
                  rowIndex: index
                  sectionKey: "output"
                  isLast: index === AudioService.displayAudioSinks.length - 1
                }
              }
            }

            // ---- Input ----
            PanelSeparator {
              visible: !!AudioService.source || AudioService.displayAudioSources.length > 0
              bleedX: panel.padding
            }

            Column {
              width: parent.width
              spacing: 0
              visible: !!AudioService.source || AudioService.displayAudioSources.length > 0

              Item {
                width: parent.width
                implicitHeight: Math.max(microphoneHeader.implicitHeight, microphonePercent.implicitHeight) + Style.space(2)

                PanelSectionHeader {
                  id: microphoneHeader
                  text: "INPUT"
                  foreground: PanelStyle.foreground
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                  id: microphonePercent
                  textFormat: Text.PlainText
                  text: Math.round((inputSlider.dragging ? inputSlider.liveValue : AudioService.inputVolume) * 100) + "%"
                  color: PanelStyle.accent
                  font.family: PanelStyle.monoFontFamily
                  font.pixelSize: PanelStyle.captionSize
                  font.bold: true
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(4)
                  anchors.verticalCenter: parent.verticalCenter
                  opacity: AudioService.inputMuted ? 0.5 : 1.0
                }
              }

              CursorSurface {
                id: inputSliderRow
                visible: !!AudioService.source
                width: parent.width
                height: PanelStyle.rowHeightSlider
                hasCursor: root.cursorActive && root.focusSection === "input" && root.selectedIndex === -1
                onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(inputSliderRow)
                foreground: PanelStyle.foreground
                bleedX: panel.padding
                showHairline: AudioService.displayAudioSources.length > 0

                PanelSlider {
                  id: inputSlider
                  bar: root.bar
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(8)
                  anchors.rightMargin: Style.space(8)
                  minimum: 0
                  maximum: 1
                  step: 0.05
                  value: AudioService.inputVolume
                  fillColor: PanelStyle.accent
                  knobColor: PanelStyle.lightForeground
                  opacity: AudioService.inputMuted ? 0.5 : 1.0
                  enabled: !!AudioService.source

                  onMoved: function(v) { AudioService.setInputVolume(v) }
                  onRightClicked: AudioService.toggleInputMute()
                }

                HoverHandler {
                  onHoveredChanged: if (hovered) {
                    root.cursorActive = true
                    root.focusSection = "input"
                    root.selectedIndex = -1
                  }
                }
              }

              Repeater {
                model: AudioService.displayAudioSources

                AudioDeviceRow {
                  required property var modelData
                  required property int index
                  width: panelColumn.width
                  node: modelData
                  rowIndex: index
                  sectionKey: "input"
                  isLast: index === AudioService.displayAudioSources.length - 1
                }
              }
            }

            // ---- App Streams ----
            PanelSeparator {
              visible: AudioService.displayAudioStreams.length > 0
              bleedX: panel.padding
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
      }
    }
  }

  // Unified Split Ledger device row for both Output sinks and Input sources
  component AudioDeviceRow: CursorSurface {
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
    pressed: devMouse.pressed
    foreground: PanelStyle.foreground
    bleedX: panel.padding
    showHairline: !isLast
    implicitHeight: PanelStyle.rowHeightSingle

    Row {
      id: devInner
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(10)

      Item {
        width: Style.space(22)
        height: Style.space(22)
        anchors.verticalCenter: parent.verticalCenter

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: devRow.isInput ? AudioService.sourceGlyph(devRow.node) : AudioService.sinkGlyph(devRow.node)
          color: devRow.isActive ? PanelStyle.accent : (devRow.hasCursor ? PanelStyle.lightForeground : PanelStyle.mutedText)
          font.family: PanelStyle.iconFontFamily
          font.pixelSize: Math.max(15, PanelStyle.titleSize + 2)
          renderType: Text.QtRendering
          transformOrigin: Item.Center
          scale: devRow.hasCursor ? 1.0 : (PanelStyle.titleSize / Math.max(15, PanelStyle.titleSize + 2))

          Behavior on scale {
            enabled: PanelStyle.rowScaleAnimMs > 0
            NumberAnimation { duration: PanelStyle.rowScaleAnimMs; easing.type: Easing.OutCubic }
          }
          Behavior on color {
            enabled: PanelStyle.hoverColorAnimMs > 0
            ColorAnimation { duration: PanelStyle.hoverColorAnimMs; easing.type: Easing.OutCubic }
          }
        }
      }

      Text {
        textFormat: Text.PlainText
        text: AudioService.nodeLabel(devRow.node)
        color: (devRow.isActive || devRow.hasCursor) ? PanelStyle.lightForeground : PanelStyle.mutedText
        font.family: PanelStyle.fontFamily
        font.pixelSize: Math.max(13, PanelStyle.bodySize + 2)
        font.bold: devRow.isActive || devRow.hasCursor
        elide: Text.ElideRight
        width: parent.width - Style.space(22) - Style.space(18) - Style.space(20)
        anchors.verticalCenter: parent.verticalCenter
        renderType: Text.QtRendering
        transformOrigin: Item.Left
        scale: devRow.hasCursor ? 1.0 : (PanelStyle.bodySize / Math.max(13, PanelStyle.bodySize + 2))

        Behavior on scale {
          enabled: PanelStyle.rowScaleAnimMs > 0
          NumberAnimation { duration: PanelStyle.rowScaleAnimMs; easing.type: Easing.OutCubic }
        }
        Behavior on color {
          enabled: PanelStyle.hoverColorAnimMs > 0
          ColorAnimation { duration: PanelStyle.hoverColorAnimMs; easing.type: Easing.OutCubic }
        }
      }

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
    }

    MouseArea {
      id: devMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onContainsMouseChanged: if (containsMouse) {
        root.cursorActive = true
        root.focusSection = devRow.sectionKey
        root.selectedIndex = devRow.rowIndex
      }
      onClicked: {
        if (devRow.isInput) AudioService.setDefaultSource(devRow.node)
        else AudioService.setDefaultSink(devRow.node)
      }
    }
  }

  component StreamRow: CursorSurface {
    id: streamRow
    required property var node
    required property int rowIndex

    readonly property real streamVolume: node && node.audio ? node.audio.volume : 0
    readonly property bool streamMuted: node && node.audio ? node.audio.muted : false
    readonly property bool isActive: false

    hasCursor: root.cursorActive && root.focusSection === "streams" && root.selectedIndex === rowIndex
    onHasCursorChanged: if (hasCursor) root.ensureCursorVisible(streamRow)
    current: isActive
    bordered: false
    bleedX: panel.padding
    showHairline: rowIndex < AudioService.displayAudioStreams.length - 1
    pressed: false
    foreground: PanelStyle.foreground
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
              if (streamRow.node && streamRow.node.audio)
                streamRow.node.audio.muted = !streamRow.node.audio.muted
            }
          }
        }

        Text {
          textFormat: Text.PlainText
          text: AudioService.streamLabel(streamRow.node)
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
          text: Math.round(streamRow.streamVolume * 100) + "%"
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
        bar: root.bar
        width: parent.width
        minimum: 0
        maximum: 1.5
        step: 0.05
        value: streamRow.streamVolume
        fillColor: PanelStyle.accent
        knobColor: PanelStyle.lightForeground
        opacity: streamRow.streamMuted ? 0.5 : 1.0

        onMoved: function(v) {
          if (streamRow.node && streamRow.node.audio) streamRow.node.audio.volume = v
        }
        onRightClicked: {
          if (streamRow.node && streamRow.node.audio)
            streamRow.node.audio.muted = !streamRow.node.audio.muted
        }
      }
    }

    MouseArea {
      id: streamMouse
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.NoButton
      propagateComposedEvents: true
      onContainsMouseChanged: if (containsMouse) {
        root.cursorActive = true
        root.focusSection = "streams"
        root.selectedIndex = streamRow.rowIndex
      }
    }
  }
}
