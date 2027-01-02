pragma Singleton
import QtQuick
import Quickshell.Bluetooth
import HyprVibeLauncher
import qs.Backend.Config
import "."
import "../Models/BluetoothModel.js" as Model

// Event-driven BlueZ + C++ Agent1 + rfkill + reactive AudioService sink auto-switch service.
QtObject {
  id: root

  signal listsUpdated()

  readonly property int activeConsumers: _consumer.count
  readonly property bool panelOpen: _consumer.open

  property var pendingActions: ({})
  property bool owesDiscoveryStop: false
  readonly property bool scanning: _scan.active
  property var pendingAudioOutputDevice: null
  property string pairPromptAddress: ""
  property string pairPromptType: ""
  property string pairPromptPasskey: ""
  property string pairPinText: ""

  readonly property var adapter: Bluetooth.defaultAdapter
  readonly property var devices: Bluetooth.devices ? Bluetooth.devices.values : []

  // Gate full partitioning & localeCompare sorting on panelOpen; when idle only
  // scan connected devices for the bar icon and tooltip count.
  readonly property var deviceGroups: root.panelOpen ? Model.deviceLists(devices) : null
  readonly property var connectedDevices: {
    if (root.panelOpen) return deviceGroups ? deviceGroups.connected : []
    var list = []
    var devs = devices || []
    for (var i = 0; i < devs.length; i++) {
      var d = devs[i]
      if (d && d.connected && Model.hasHumanName(d)) list.push(d)
    }
    return list
  }
  readonly property var knownDevices: root.panelOpen && deviceGroups ? deviceGroups.known : []
  readonly property var discoveredDevices: root.panelOpen && deviceGroups ? deviceGroups.discovered : []

  readonly property bool canToggleBluetooth: !!root.adapter
  readonly property bool canScanBluetooth: !!root.adapter && root.adapter.enabled
  readonly property string toggleHint: root.adapter && root.adapter.enabled ? "Turn Bluetooth off" : "Turn Bluetooth on"

  readonly property string icon: {
    if (!adapter) return ""
    if (!adapter.enabled) return "󰂲"
    if (connectedDevices.length > 0) return "󰂱"
    return "󰂯"
  }

  readonly property var connectedRows: {
    if (!root.panelOpen) return []
    var rows = []
    for (var i = 0; i < connectedDevices.length; i++)
      rows.push(Model.deviceRow(connectedDevices[i]))
    return rows
  }

  readonly property var scrollRows: {
    if (!root.panelOpen) return []
    var rows = []
    for (var k = 0; k < knownDevices.length; k++)
      rows.push({ dev: Model.deviceRow(knownDevices[k]), section: "known", indexInSection: k })
    if (!root.scanning && sectionVisible("discovered"))
      for (var d = 0; d < discoveredDevices.length; d++)
        rows.push({ dev: Model.deviceRow(discoveredDevices[d]), section: "discovered", indexInSection: d })
    return rows
  }

  onDevicesChanged: if (!root.panelOpen) syncPendingActions()
  onConnectedDevicesChanged: { syncPendingActions(); if (root.panelOpen) listsUpdated() }
  onKnownDevicesChanged: { syncPendingActions(); if (root.panelOpen) listsUpdated() }
  onDiscoveredDevicesChanged: { syncPendingActions(); if (root.panelOpen) listsUpdated() }

  function ensureDiscoveryActive() {
    if (!panelOpen || !adapter || !adapter.enabled) return
    if (!adapter.discovering) {
      owesDiscoveryStop = true
      adapter.discovering = true
    }
  }

  function acquireConsumer() { _consumer.acquire() }
  function releaseConsumer() { _consumer.release() }

  property PanelConsumer _consumer: PanelConsumer {
    onAcquired: {
      if (root.adapter !== null && root.adapter.discovering) root.owesDiscoveryStop = true
      root.ensureDiscoveryActive()
    }
    onReleasedAll: {
      root._scan.cancel()
      SystemCore.cancelBluetoothPair()
      if (root.pairPromptAddress !== "") root.setPendingAction(root.pairPromptAddress, "")
      root.clearPairState()
      if (root.owesDiscoveryStop && root.adapter && root.adapter.discovering) {
        root.adapter.discovering = false
        root.owesDiscoveryStop = false
      }
    }
  }

  function clearPairState() {
    pairPromptAddress = ""
    pairPromptType = ""
    pairPromptPasskey = ""
    pairPinText = ""
  }

  function deviceLabel(device) { return Model.deviceLabel(device) }

  function sectionVisible(section) {
    if (section === "connected") return connectedDevices.length > 0
    if (section === "known") return knownDevices.length > 0
    if (section === "discovered") return !!(adapter && adapter.enabled && (adapter.discovering || discoveredDevices.length > 0)) && discoveredDevices.length > 0
    return false
  }

  readonly property var visibleSections: root.panelOpen
    ? Model.visibleSections(deviceGroups, !!(adapter && adapter.enabled && discoveredDevices.length > 0))
    : []

  function deviceFor(row) {
    if (!row || !row.dev) return null
    var addr = row.dev.address || ""
    var devs = devices || []
    for (var i = 0; i < devs.length; i++) {
      if ((devs[i].address || "") === addr) return devs[i]
    }
    return null
  }

  function scheduleAudioOutputSwitch(device) {
    pendingAudioOutputDevice = {
      address: device && device.address ? device.address : "",
      name: device && device.name ? device.name : "",
      deviceName: device && device.deviceName ? device.deviceName : ""
    }
    audioSwitchExpiry.restart()
    switchPendingAudioOutput()
  }

  function switchPendingAudioOutput() {
    if (!pendingAudioOutputDevice) return
    var sinks = AudioService.candidateSinks || []
    for (var i = 0; i < sinks.length; i++) {
      if (Model.bluetoothSinkMatchesDevice(sinks[i], pendingAudioOutputDevice)) {
        AudioService.setDefaultSink(sinks[i])
        pendingAudioOutputDevice = null
        audioSwitchExpiry.stop()
        return
      }
    }
  }

  function pendingAction(address) { return Model.pendingAction(pendingActions, address) }
  function setPendingAction(address, action) {
    if (!address) return
    pendingActions = Model.withPendingAction(pendingActions, address, action)
    if (action) pendingTimeout.restart()
  }

  function connectDevice(device) {
    if (!device || device.connected) return
    if (device.bonded && (device.paired || device.trusted)) {
      setPendingAction(device.address, "connecting")
      if (device.connect) device.connect()
    } else {
      startPairing(device)
    }
  }

  function disconnectDevice(device) {
    if (!device || !device.address || !device.connected) return
    setPendingAction(device.address, "disconnecting")
    if (device.disconnect) device.disconnect()
  }

  function forgetDevice(device) {
    if (!device || !device.address) return
    setPendingAction(device.address, "forgetting")
    if (device.forget) device.forget()
    SystemCore.forgetBluetoothDevice(device.address)
  }

  function syncPendingActions() {
    var hasPending = false
    for (var k in pendingActions) { hasPending = true; break }
    if (!hasPending) return
    var next = Model.cloneMap(pendingActions)
    var changed = false
    for (var address in next) {
      var action = next[address]
      var found = null
      for (var i = 0; i < devices.length; i++) {
        var d = devices[i]
        if (d && d.address === address) { found = d; break }
      }
      var finishedConnecting = action === "connecting" && found && found.connected
      if (finishedConnecting
          || (action === "disconnecting" && found && !found.connected)
          || (action === "forgetting" && (!found || (!found.paired && !found.bonded && !found.trusted)))) {
        if (finishedConnecting) scheduleAudioOutputSwitch(found)
        delete next[address]
        changed = true
      }
    }
    if (changed) pendingActions = next
  }

  function startPairing(device) {
    if (!device || !device.address) return
    setPendingAction(device.address, "connecting")
    clearPairState()
    pairPromptAddress = device.address
    SystemCore.pairBluetoothDevice(device.address)
  }

  function confirmPairPrompt(val) {
    if (pairPromptType === "") return
    var response = (val !== undefined && val !== "" ? val : (pairPinText !== "" ? pairPinText : "yes"))
    SystemCore.confirmBluetoothPair(response)
    clearPairState()
  }

  function cancelPairPrompt() {
    SystemCore.cancelBluetoothPair()
    clearPairState()
  }

  function scanBluetoothDevices() {
    if (!canScanBluetooth || scanning) return
    var needsRestart = false
    if (adapter) {
      owesDiscoveryStop = true
      if (adapter.discovering) {
        // Force a clean BlueZ inquiry restart instead of no-oping on an already-true flag
        adapter.discovering = false
        needsRestart = true
      } else {
        adapter.discovering = true
      }
    }
    _scan.start(needsRestart)
  }

  function toggleBluetooth() {
    if (!adapter) return
    SystemCore.setBluetoothEnabled(!adapter.enabled)
  }

  property Connections audioSinkConn: Connections {
    target: root.pendingAudioOutputDevice ? AudioService : null
    function onCandidateSinksChanged() { root.switchPendingAudioOutput() }
  }

  property Connections dbusConn: Connections {
    target: SystemCore
    function onBluetoothPairPrompt(address, promptType, passkey) {
      if (promptType === "canceled") {
        root.clearPairState()
        return
      }
      if (!root.pairPromptAddress || root.pairPromptAddress.toUpperCase() === String(address).toUpperCase()) {
        root.pairPromptAddress = String(address || "")
        root.pairPromptType = promptType || "confirmation"
        root.pairPromptPasskey = passkey || ""
      }
    }
    function onBluetoothPairFinished(address, success, error) {
      if (address) root.setPendingAction(address, "")
      root.clearPairState()
      root.syncPendingActions()
    }
  }

  property Connections adapterConn: Connections {
    target: root.adapter
    function onEnabledChanged() {
      if (root.panelOpen && root.adapter && root.adapter.enabled) root.ensureDiscoveryActive()
    }
    function onDiscoveringChanged() {
      if (!root.adapter.discovering) root.owesDiscoveryStop = false
    }
  }

  property ScanCycle _scan: ScanCycle {
    restartInterval: 180
    duration: 5000
    onRestartRequested: {
      if (root.panelOpen && root.adapter && root.adapter.enabled) {
        root.owesDiscoveryStop = true
        root.adapter.discovering = true
      }
    }
    onFinished: root.listsUpdated()
  }

  property Timer pendingTimeout: Timer {
    interval: 20000
    repeat: false
    onTriggered: root.pendingActions = ({})
  }

  property Timer audioSwitchExpiry: Timer {
    interval: 4000
    repeat: false
    onTriggered: root.pendingAudioOutputDevice = null
  }

  Component.onDestruction: {
    SystemCore.cancelBluetoothPair()
    if (owesDiscoveryStop && adapter !== null && adapter.discovering) adapter.discovering = false
  }
}
