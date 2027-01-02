import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import "../Ui/PanelCursorModel.js" as CursorModel

// Launcher-aligned Bluetooth panel & device pairing prompt bound to C++ DBus/rfkill BluetoothService.
BarPopoutPanel {
  id: root
  moduleName: "hyprvibe.bluetooth"
  titleText: "Bluetooth"
  service: BluetoothService
  visible: BluetoothService.adapter !== null
  iconText: BluetoothService.icon
  iconTooltip: BluetoothService.adapter && !BluetoothService.adapter.enabled
    ? "Bluetooth · Disabled"
    : (BluetoothService.connectedDevices.length > 0
      ? ("Bluetooth · " + BluetoothService.connectedDevices.length + " connected")
      : "Bluetooth · No devices connected")
  preventAutoClose: BluetoothService.pairPromptAddress !== ""
  keysBlocked: BluetoothService.pairPromptAddress !== ""

  focusSection: "connected"
  selectedIndex: 0

  property string focusedDeviceAddress: ""

  readonly property int refreshHeaderIndex: BluetoothService.canScanBluetooth ? 0 : -1
  readonly property int toggleHeaderIndex: BluetoothService.canToggleBluetooth ? (BluetoothService.canScanBluetooth ? 1 : 0) : -1
  readonly property int headerActionCount: (BluetoothService.canScanBluetooth ? 1 : 0) + (BluetoothService.canToggleBluetooth ? 1 : 0)
  readonly property bool refreshHeaderHasCursor: cursorActive && focusSection === "header" && headerIndex === refreshHeaderIndex
  readonly property bool toggleHeaderHasCursor: cursorActive && focusSection === "header" && headerIndex === toggleHeaderIndex

  function scrollSectionTitle(index) {
    var rows = BluetoothService.scrollRows
    if (index < 0 || index >= rows.length) return ""
    if (index > 0 && rows[index - 1].section === rows[index].section) return ""
    return rows[index].section === "known" ? "PAIRED" : "AVAILABLE"
  }

  function rowsForSection(section) {
    if (section === "connected") return BluetoothService.connectedRows
    var all = BluetoothService.scrollRows
    var out = []
    for (var i = 0; i < all.length; i++) {
      if (all[i].section === section) out.push(all[i])
    }
    return out
  }

  readonly property var cursorSections: {
    var s = []
    if (BluetoothService.connectedRows.length > 0) {
      s.push({ id: "connected", count: BluetoothService.connectedRows.length, floor: 0, horizontal: "action" })
    }
    var knownCount = rowsForSection("known").length
    if (knownCount > 0) {
      s.push({ id: "known", count: knownCount, floor: 0, horizontal: "action" })
    }
    var discCount = rowsForSection("discovered").length
    if (discCount > 0) {
      s.push({ id: "discovered", count: discCount, floor: 0, horizontal: "none" })
    }
    return s
  }

  readonly property int scrollRowIndex: {
    if (focusSection !== "known" && focusSection !== "discovered") return -1
    return CursorModel.scrollRowIndex(focusSection, selectedIndex, BluetoothService.scrollRows)
  }

  function targetDeviceAt(section, index) {
    var list = rowsForSection(section)
    if (index < 0 || index >= list.length) return null
    var entry = section === "connected" ? { dev: list[index] } : list[index]
    return BluetoothService.deviceFor(entry)
  }

  function moveCursor(delta) {
    applyCursorState(CursorModel.moveVertical(cursorState(), delta, cursorSections, headerActionCount, {
      emptyToHeader: true
    }))
  }

  function moveCursorH(delta) {
    if (!cursorActive) { cursorActive = true; return }
    applyCursorState(CursorModel.moveHorizontal(cursorState(), delta, cursorSections, headerActionCount, function(secId, idx) {
      if (secId !== "known" && secId !== "connected") return false
      var dev = targetDeviceAt(secId, idx)
      return !!(dev && dev.address)
    }))
  }

  function activateCursor() {
    if (focusSection === "header") {
      if (headerIndex === refreshHeaderIndex) BluetoothService.scanBluetoothDevices()
      else BluetoothService.toggleBluetooth()
      return
    }
    if (actionFocused) {
      deleteSelected()
      return
    }
    var dev = targetDeviceAt(focusSection, selectedIndex)
    if (!dev) return
    if (!dev.connected) BluetoothService.connectDevice(dev)
  }

  function deleteSelected() {
    if (focusSection !== "known" && focusSection !== "connected") return
    var dev = targetDeviceAt(focusSection, selectedIndex)
    if (dev) BluetoothService.forgetDevice(dev)
  }

  function updateFocusedAddress() {
    var d = targetDeviceAt(focusSection, selectedIndex)
    focusedDeviceAddress = d ? (d.address || "") : ""
  }

  function clampCursor() {
    applyCursorState(CursorModel.clampState(cursorState(), cursorSections, headerActionCount, {}))
  }

  function reselectFocusedDevice() {
    applyCursorState(CursorModel.reselectByKey(
      cursorState(), cursorSections, headerActionCount, focusedDeviceAddress,
      function(section, addr) {
        var list = rowsForSection(section)
        for (var i = 0; i < list.length; i++) {
          var devObj = section === "connected" ? list[i] : list[i].dev
          if (devObj && devObj.address === addr) return i
        }
        return -1
      },
      {}
    ))
  }

  onSelectedIndexChanged: updateFocusedAddress()
  onFocusSectionChanged: updateFocusedAddress()

  onOpenedChanged: {
    if (opened) {
      applyCursorState(CursorModel.initialState(cursorSections, headerActionCount, { emptyToHeader: true }))
    }
  }

  onMoveRequested: function(dx, dy) {
    if (!root.cursorActive) { root.cursorActive = true; return }
    if (dy !== 0) root.moveCursor(dy)
    else if (dx !== 0) root.moveCursorH(dx)
  }
  onActivateRequested: if (root.cursorActive) root.activateCursor()
  onKeyCloseRequested: {
    if (BluetoothService.pairPromptAddress !== "") BluetoothService.cancelPairPrompt()
    root.close()
  }
  onDeleteRequested: if (root.cursorActive) root.deleteSelected()
  onKeyText: function(t) {
    if (t === "b" || t === "B") BluetoothService.toggleBluetooth()
    else if (t === "r" || t === "R") BluetoothService.scanBluetoothDevices()
  }

  Connections {
    target: BluetoothService
    function onListsUpdated() { root.reselectFocusedDevice() }
    function onPairPromptAddressChanged() {
      if (BluetoothService.pairPromptAddress === "" && root.opened) root.refocusKeyCatcher()
    }
  }

  headerActions: Component {
    RowLayout {
      spacing: Style.space(6)

      Button {
        visible: BluetoothService.canScanBluetooth
        enabled: !BluetoothService.scanning
        iconSpinning: BluetoothService.scanning
        iconText: ""
        tooltipText: BluetoothService.scanning ? "Scanning for devices…" : "Scan for devices (r)"
        hasCursor: root.refreshHeaderHasCursor && !BluetoothService.scanning
        foreground: PanelStyle.foreground
        accent: PanelStyle.accent
        bordered: false
        borderHoverOnly: true
        onHovered: function(on) { if (on && !BluetoothService.scanning) root.setHeaderCursor(root.refreshHeaderIndex) }
        onClicked: BluetoothService.scanBluetoothDevices()
      }

      ToggleSwitch {
        id: powerSwitch
        visible: BluetoothService.canToggleBluetooth
        checked: !!BluetoothService.adapter && BluetoothService.adapter.enabled
        hasCursor: root.toggleHeaderHasCursor
        foreground: PanelStyle.foreground
        onHovered: function(on) { if (on) root.setHeaderCursor(root.toggleHeaderIndex) }
        onToggled: BluetoothService.toggleBluetooth()

        PanelToolTip {
          visible: powerSwitch.containsMouse
          text: BluetoothService.toggleHint
          fontFamily: PanelStyle.fontFamily
        }
      }
    }
  }

  body: Component {
    Column {
      id: bodyColumn
      width: parent ? parent.width : 0
      spacing: Style.space(6)

      Column {
        id: connectedList
        visible: BluetoothService.connectedRows.length > 0
        width: parent.width
        spacing: 0

        PanelSectionHeader {
          text: "CONNECTED"
          foreground: PanelStyle.foreground
          bottomPad: Style.space(4)
        }

        Repeater {
          model: BluetoothService.connectedRows
          DeviceRow {
            required property var modelData
            required property int index
            width: connectedList.width
            dev: modelData
            rowIndex: index
            sectionName: "connected"
            isDiscovered: false
            isLastInSection: index === BluetoothService.connectedRows.length - 1
          }
        }
      }

      PanelSeparator {
        visible: BluetoothService.connectedRows.length > 0 && (BluetoothService.scrollRows.length > 0 || BluetoothService.scanning)
        bleedX: root.panelPadding
      }

      PanelListView {
        id: deviceListView
        visible: BluetoothService.scrollRows.length > 0
        bleedX: root.panelPadding
        width: parent.width + (root.panelPadding * 2)
        maxViewportHeight: root.maxListViewportHeight(bodyColumn, deviceListView)
        containCurrentAsync: true

        model: BluetoothService.scrollRows
        currentIndex: root.scrollRowIndex

        delegate: Item {
          required property var modelData
          required property int index
          readonly property string sectionTitle: root.scrollSectionTitle(index)
          readonly property bool nextIsNewSection: index + 1 >= BluetoothService.scrollRows.length
            || BluetoothService.scrollRows[index + 1].section !== modelData.section
          readonly property int sectionRowIdx: {
            var sec = modelData.section
            var count = 0
            for (var i = 0; i < index; i++) {
              if (BluetoothService.scrollRows[i].section === sec) count++
            }
            return count
          }

          width: ListView.view.width
          height: delegateColumn.implicitHeight

          Column {
            id: delegateColumn
            x: root.panelPadding
            width: deviceListView.contentColumnWidth
            spacing: 0

            Item {
              visible: index > 0 && sectionTitle !== ""
              width: parent.width
              height: visible ? Style.space(8) : 0
              PanelSeparator {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                bleedX: root.panelPadding
              }
            }

            PanelSectionHeader {
              visible: sectionTitle !== ""
              height: visible ? implicitHeight : 0
              bottomPad: Style.space(4)
              text: sectionTitle
              foreground: PanelStyle.foreground
            }

            DeviceRow {
              width: parent.width
              dev: modelData.dev
              rowIndex: sectionRowIdx
              sectionName: modelData.section
              isDiscovered: modelData.section === "discovered"
              isLastInSection: nextIsNewSection
            }
          }
        }
      }

      Column {
        visible: BluetoothService.scanning && BluetoothService.canScanBluetooth
        width: parent.width
        spacing: Style.space(6)

        PanelSeparator {
          visible: BluetoothService.scrollRows.length > 0
          bleedX: root.panelPadding
        }

        PanelSectionHeader {
          text: "AVAILABLE"
          foreground: PanelStyle.foreground
          bottomPad: 0
        }

        PanelBusyBar {
          running: BluetoothService.scanning
        }

        Item {
          width: parent.width
          height: PanelStyle.rowHeightSingle
          Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "Scanning for nearby devices…"
            color: PanelStyle.mutedText
            font.family: PanelStyle.fontFamily
            font.pixelSize: PanelStyle.smallSize
          }
        }
      }

      Text {
        textFormat: Text.PlainText
        visible: !BluetoothService.scanning && BluetoothService.connectedRows.length === 0 && BluetoothService.scrollRows.length === 0
        text: !BluetoothService.adapter
          ? "No Bluetooth adapter"
          : !BluetoothService.adapter.enabled
            ? "Turn Bluetooth on to scan"
            : "No devices found — click refresh to scan"
        color: PanelStyle.mutedText
        font.family: PanelStyle.fontFamily
        font.pixelSize: PanelStyle.smallSize
        wrapMode: Text.WordWrap
        width: parent.width
      }
    }
  }

  component DeviceRow: LedgerRow {
    id: row
    bleedX: root.panelPadding
    property bool isLastInSection: false
    showHairline: !isLastInSection
    required property var dev
    required property int rowIndex
    required property string sectionName
    required property bool isDiscovered

    readonly property bool isPromptOpen: BluetoothService.pairPromptAddress !== ""
      && BluetoothService.pairPromptAddress.toUpperCase() === String(dev ? dev.address : "").toUpperCase()
    readonly property bool isConnected: !!(dev && dev.connected)
    readonly property int devState: dev && dev.state !== undefined ? dev.state : -1
    readonly property string action: BluetoothService.pendingAction(dev ? dev.address : "")
    readonly property string actionTooltip: {
      if (!dev) return ""
      if (isConnected) return "Disconnect"
      if (isDiscovered) return "Pair"
      return "Connect"
    }

    readonly property bool rowSelected: root.cursorActive && root.focusSection === sectionName && root.selectedIndex === rowIndex
    readonly property bool forgetAvailable: (sectionName === "known" || sectionName === "connected") && !isDiscovered

    hasCursor: rowSelected && !root.actionFocused && !row.isPromptOpen
    current: isConnected
    drawerOpen: row.isPromptOpen
    rowCursorShape: row.dev && !row.isConnected ? Qt.PointingHandCursor : Qt.ArrowCursor

    iconText: row.isConnected ? "󰂱" : "󰂯"
    iconColor: row.isConnected ? PanelStyle.accent : (row.hasCursor ? PanelStyle.lightForeground : row.statusColor)
    titleText: BluetoothService.deviceLabel(row.dev) || "Device"
    titleColor: (row.isConnected || row.hasCursor) ? PanelStyle.lightForeground : PanelStyle.mutedText
    titleBold: row.isConnected || row.hasCursor

    statusText: {
      if (!dev) return ""
      if (row.isPromptOpen) return "Pairing…"
      if (action === "forgetting") return "Forgetting…"
      if (action === "disconnecting" || devState === 2) return "Disconnecting…"
      if (isConnected) {
        if (dev.batteryAvailable) return Math.round(dev.battery * 100) + "%"
        return "Connected"
      }
      if (action === "connecting" || devState === 3 || dev.pairing === true) return "Connecting…"
      return ""
    }

    statusColor: {
      if (action !== "" || devState === 3 || (dev && dev.pairing === true) || row.isPromptOpen) return PanelStyle.foreground
      return PanelStyle.mutedText
    }

    onRowHover: function(hovered) {
      if (hovered) root.setCursor(row.sectionName, row.rowIndex, false)
    }

    onRowClicked: {
      if (row.isPromptOpen) return
      var d = BluetoothService.deviceFor({ dev: row.dev })
      if (!d || row.isConnected) return
      BluetoothService.connectDevice(d)
    }

    PanelToolTip {
      visible: !row.isConnected && row.actionTooltip !== "" && row.rowHovered && !root.actionFocused && !row.isPromptOpen
      text: row.actionTooltip
      fontFamily: PanelStyle.fontFamily
    }

    rightActions: [
      InlineTextAction {
        visible: row.forgetAvailable && !row.isPromptOpen
        text: "Unpair"
        minWidth: Style.space(46)
        hotColor: root.bar ? root.bar.urgent : PanelStyle.accent
        focused: row.rowSelected && root.actionFocused
        anchors.verticalCenter: parent.verticalCenter
        onHoveredChanged: if (hovered) root.setCursor(row.sectionName, row.rowIndex, true)
        onClicked: {
          var d = BluetoothService.deviceFor({ dev: row.dev })
          if (d) BluetoothService.forgetDevice(d)
        }
      },
      InlineTextAction {
        visible: row.isConnected && !row.isPromptOpen
        text: "Disconnect"
        minWidth: Style.space(68)
        hotColor: root.bar ? root.bar.urgent : PanelStyle.accent
        anchors.verticalCenter: parent.verticalCenter
        onClicked: {
          var d = BluetoothService.deviceFor({ dev: row.dev })
          if (d) BluetoothService.disconnectDevice(d)
        }
      }
    ]

    drawerComponent: Component {
      RowLayout {
        id: promptRow
        spacing: Style.space(6)

        TextField {
          id: pinField
          visible: BluetoothService.pairPromptType === "pin" || BluetoothService.pairPromptType === "passkey"
          Layout.fillWidth: true
          placeholderText: BluetoothService.pairPromptType === "pin" ? "Enter PIN" : "Enter Passkey"
          font.family: PanelStyle.fontFamily
          font.pixelSize: PanelStyle.smallSize
          foreground: PanelStyle.foreground
          horizontalPadding: Style.spacing.controlGap
          verticalPadding: Style.spacing.controlPaddingY
          text: BluetoothService.pairPinText
          onTextChanged: if (row.isPromptOpen && text !== BluetoothService.pairPinText) BluetoothService.pairPinText = text
          onAccepted: BluetoothService.confirmPairPrompt(text)
          Keys.onEscapePressed: BluetoothService.cancelPairPrompt()
          onVisibleChanged: if (visible && row.isPromptOpen) Qt.callLater(forceActiveFocus)
          Component.onCompleted: if (visible && row.isPromptOpen) Qt.callLater(forceActiveFocus)
          Component.onDestruction: text = ""

          Connections {
            target: BluetoothService
            function onPairPromptAddressChanged() {
              if (BluetoothService.pairPromptAddress === "" || !row.isPromptOpen) pinField.text = ""
            }
          }
        }

        Text {
          id: promptLabel
          visible: !(BluetoothService.pairPromptType === "pin" || BluetoothService.pairPromptType === "passkey")
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: {
            if (BluetoothService.pairPromptType === "confirmation") {
              return BluetoothService.pairPromptPasskey !== ""
                ? ("Pair code: " + BluetoothService.pairPromptPasskey)
                : "Confirm pairing?"
            }
            if (BluetoothService.pairPromptType === "display" || BluetoothService.pairPromptType === "display_pin") {
              return "Code on device: " + BluetoothService.pairPromptPasskey
            }
            if (BluetoothService.pairPromptType === "authorize") {
              return "Authorize connection?"
            }
            return "Initiating pairing…"
          }
          color: PanelStyle.foreground
          font.family: PanelStyle.fontFamily
          font.pixelSize: PanelStyle.smallSize
          font.bold: true
          elide: Text.ElideRight
        }

        Button {
          text: "Cancel"
          iconText: "󰅙"
          bordered: true
          foreground: PanelStyle.foreground
          fontSize: PanelStyle.captionSize
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(3)
          onClicked: BluetoothService.cancelPairPrompt()
        }

        Button {
          visible: BluetoothService.pairPromptType !== "display" && BluetoothService.pairPromptType !== "display_pin"
          text: "Pair"
          iconText: "󰄬"
          bordered: true
          foreground: PanelStyle.foreground
          fontSize: PanelStyle.captionSize
          horizontalPadding: Style.space(8)
          verticalPadding: Style.space(3)
          enabled: BluetoothService.pairPromptType !== ""
            && ((BluetoothService.pairPromptType !== "pin" && BluetoothService.pairPromptType !== "passkey")
              || pinField.text.length > 0)
          onClicked: BluetoothService.confirmPairPrompt(pinField.text)
        }
      }
    }
  }
}
