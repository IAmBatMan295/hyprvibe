pragma Singleton
import QtQuick
import Quickshell.Networking
import HyprVibeLauncher
import qs.Backend.Config
import "../Models/NetworkModel.js" as Model

// Event-driven NetworkManager + C++ DBus Wi-Fi band & 802.1X EAP backend service.
QtObject {
  id: root

  signal repromptPassphrase(string ssid)

  readonly property int activeConsumers: _consumer.count
  readonly property bool panelOpen: _consumer.open

  readonly property bool networkManagerAvailable: Networking.backend === NetworkBackendType.NetworkManager
  readonly property var networkDevices: Networking.devices ? Networking.devices.values : []
  readonly property var wifiDevice: findDevice(DeviceType.Wifi)
  readonly property var wiredDevice: findDevice(DeviceType.Wired)
  readonly property var wifiNetworkObjects: wifiDevice && wifiDevice.networks ? wifiDevice.networks.values : []
  readonly property var connectedWifiNetwork: findConnectedWifiNetwork()

  property var wifiNetworks: []
  readonly property bool scanning: _scan.active
  property bool wifiStationAvailable: false
  readonly property string bandCurrent: SystemCore.wifiBandCurrent || ""
  property string bandSelected: SystemCore.wifiBandSelected || "auto"
  readonly property var bandAvailable: SystemCore.wifiBandAvailable || []
  property string pendingBand: ""

  property string actionSsid: ""
  property string actionKind: ""
  property bool actionManagedByDbus: false
  property string failureSsid: ""
  property string failureReason: ""
  property var scannerDevice: null
  property bool listUpdatesPaused: false

  readonly property var connectionFailReasons: ({
    NoSecrets: ConnectionFailReason.NoSecrets,
    WifiAuthTimeout: ConnectionFailReason.WifiAuthTimeout,
    WifiNetworkLost: ConnectionFailReason.WifiNetworkLost,
    WifiClientDisconnected: ConnectionFailReason.WifiClientDisconnected,
    WifiClientFailed: ConnectionFailReason.WifiClientFailed
  })

  readonly property bool busy: actionKind !== ""
  readonly property var activeNetworkObj: actionSsid !== "" ? networkForSsid(actionSsid) : null
  readonly property string kind: {
    if (wiredDevice && wiredDevice.connected) return "ethernet"
    if (connectedWifiNetwork) return "wifi"
    return "disconnected"
  }
  readonly property bool wiredConnected: !!(wiredDevice && wiredDevice.connected)
  readonly property string wiredInterface: (wiredDevice && wiredDevice.name) ? String(wiredDevice.name) : ""
  readonly property bool wiredIsUsbTether: /^(usb\d*|enx|rndis|enp\d+s\d+f\d+u\d+)/i.test(wiredInterface)
  readonly property string wiredTypeLabel: wiredIsUsbTether ? "USB Tethering" : "Ethernet"
  readonly property string wiredLabel: {
    if (!wiredConnected) return ""
    if (wiredDevice.network && wiredDevice.network.name) return String(wiredDevice.network.name)
    return wiredInterface || wiredTypeLabel
  }
  readonly property bool canDisconnectWired: !!(wiredConnected && wiredDevice && wiredDevice.network)
  readonly property int signalStrength: connectedWifiNetwork
    ? Math.round((connectedWifiNetwork.signalStrength || 0) * 100)
    : -1
  readonly property string icon: Model.connectionIcon(kind, signalStrength)

  readonly property bool canToggleWifi: networkManagerAvailable && wifiStationAvailable
  readonly property bool canScanWifi: networkManagerAvailable && wifiStationAvailable && Networking.wifiEnabled
  readonly property string toggleHint: Networking.wifiEnabled ? "Turn Wi-Fi off" : "Turn Wi-Fi on"
  readonly property string bandEffective: pendingBand !== "" ? pendingBand : bandSelected
  readonly property bool bandPinned: bandEffective !== "auto"
  readonly property bool bandBusy: pendingBand !== ""
  readonly property bool canSelectBand: (kind === "wifi" || bandBusy) && (bandAvailable.length > 1 || bandPinned)
  readonly property bool bandPillsVisible: canSelectBand && bandPinned
  readonly property string bandSectionTitle: Model.bandSectionTitle(bandEffective, bandCurrent)

  readonly property var displayedWifiNetworks: {
    if (!wifiStationAvailable) return []
    if (!root.scanning) return wifiNetworks
    // Hide unsaved Available Networks while an explicit refresh scan is in progress
    var knownOnly = []
    for (var i = 0; i < wifiNetworks.length; i++) {
      if (wifiNetworks[i] && wifiNetworks[i].known) knownOnly.push(wifiNetworks[i])
    }
    return knownOnly
  }

  onWifiDeviceChanged: {
    setScannerEnabled(root.panelOpen)
    syncWifiNetworks()
  }
  onWifiNetworkObjectsChanged: if (root.panelOpen || actionKind !== "") syncWifiNetworks()

  function acquireConsumer() { _consumer.acquire() }
  function releaseConsumer() { _consumer.release() }

  property PanelConsumer _consumer: PanelConsumer {
    onAcquired: root.refresh(true)
    onReleasedAll: {
      root.listUpdatesPaused = false
      root._scan.cancel()
      root.setScannerEnabled(false)
    }
  }

  function setListUpdatesPaused(paused) {
    var next = !!paused && root.panelOpen
    if (listUpdatesPaused === next) return
    listUpdatesPaused = next
    if (next) {
      setScannerEnabled(false)
    } else {
      syncWifiNetworks()
      if (panelOpen && !scanning) setScannerEnabled(true)
    }
  }

  function setScannerEnabled(enabled) {
    var nextDevice = (root.panelOpen && enabled && !root.listUpdatesPaused) ? wifiDevice : null
    if (scannerDevice && scannerDevice !== nextDevice)
      scannerDevice.scannerEnabled = false
    scannerDevice = nextDevice
    if (scannerDevice) scannerDevice.scannerEnabled = true
  }

  function toggleNetwork() {
    if (!networkManagerAvailable) return
    var nextEnabled = !Networking.wifiEnabled
    Networking.wifiEnabled = nextEnabled
    if (!nextEnabled && actionKind !== "" && actionKind !== "connect") {
      clearNetworkAction()
    }
    Qt.callLater(function() { root.refresh(true) })
  }

  function bandLabel(band) { return Model.bandLabel(band) }
  function bandTooltip(band) { return Model.bandTooltip(band) }
  function wifiIconFor(strength) { return Model.wifiIconFor(strength) }
  function canForgetNetwork(net) { return Model.canForgetNetwork(net) }
  function requiresCredentials(security) { return Model.requiresCredentials(security, WifiSecurityType.Open, WifiSecurityType.Owe) }
  function networkFailureReason(reason, needsCreds) { return Model.networkFailureReason(reason, needsCreds, connectionFailReasons) }
  function shouldRepromptPassphrase(reason, needsCreds) { return Model.shouldRepromptPassphrase(reason, needsCreds, connectionFailReasons) }

  function refresh(scanWifi) {
    SystemCore.refreshWifiBand()
    if (panelOpen && wifiDevice && scanWifi !== false) {
      setScannerEnabled(true)
    }
    syncWifiNetworks()
  }

  function findDevice(type) {
    var devices = networkDevices || []
    var fallback = null
    for (var i = 0; i < devices.length; i++) {
      var device = devices[i]
      if (!device || device.type !== type) continue
      if (device.connected) return device
      if (!fallback) fallback = device
    }
    return fallback
  }

  function findConnectedWifiNetwork() {
    var networks = wifiNetworkObjects || []
    for (var i = 0; i < networks.length; i++) {
      if (networks[i] && networks[i].connected) return networks[i]
    }
    return null
  }

  function syncWifiNetworks() {
    var nets = []
    var networks = wifiNetworkObjects || []
    for (var i = 0; i < networks.length; i++) {
      var network = networks[i]
      if (!network) continue
      checkActionCompletion(network)
      if (!root.listUpdatesPaused) {
        var row = Model.wifiRow(network)
        if (row) nets.push(row)
      }
    }
    wifiStationAvailable = !!wifiDevice
    if (actionKind !== "" && actionSsid !== "" && !networkForSsid(actionSsid)
        && (actionKind === "forget" || actionKind === "disconnect" || !Networking.wifiEnabled)) {
      clearNetworkAction()
    }
    if (root.listUpdatesPaused) return
    var sorted = Model.sortWifiRows(nets)
    if (!Model.wifiRowsVisuallyEqual(wifiNetworks, sorted)) {
      wifiNetworks = sorted
    }
  }

  function setBand(band) {
    if (!band || root.pendingBand !== "") return
    root.pendingBand = band
    SystemCore.setWifiBand(band)
  }

  function networkForSsid(ssid) {
    var networks = wifiNetworkObjects || []
    for (var i = 0; i < networks.length; i++) {
      if (networks[i] && networks[i].name === ssid) return networks[i]
    }
    return null
  }

  function runNetworkAction(kind, network, callback) {
    if (actionKind !== "" || !network) return
    actionManagedByDbus = false
    actionSsid = network.name || ""
    actionKind = kind
    failureSsid = ""
    failureReason = ""
    callback(network)
    actionTimeout.restart()
  }

  function clearNetworkAction() {
    actionTimeout.stop()
    failureSsid = ""
    failureReason = ""
    actionManagedByDbus = false
    actionSsid = ""
    actionKind = ""
    SystemCore.refreshWifiBand()
    Qt.callLater(function() { if (!root.listUpdatesPaused) root.syncWifiNetworks() })
  }

  function failNetworkAction(network, reason) {
    if (!network || actionKind === "" || actionSsid !== (network.name || "")) return
    actionTimeout.stop()
    failureSsid = actionSsid
    failureReason = networkFailureReason(reason, requiresCredentials(network.security))
    actionManagedByDbus = false
    actionSsid = ""
    actionKind = ""
    SystemCore.refreshWifiBand()
  }

  function checkActionCompletion(network) {
    if (!network || actionKind === "" || actionSsid !== (network.name || "")) return
    if (actionKind === "connect" && network.connected) clearNetworkAction()
    else if (actionKind === "disconnect" && !network.connected && !network.stateChanging) clearNetworkAction()
    else if (actionKind === "forget" && !network.known && !network.stateChanging) clearNetworkAction()
  }

  function connectDirectly(ssid) {
    if (actionKind !== "") return
    var net = networkForSsid(ssid)
    if (!net) {
      failureSsid = ssid
      failureReason = "Network out of range"
      return
    }
    runNetworkAction("connect", net, function(network) { network.connect() })
  }

  function connectWithPassphrase(ssid, passphrase, security) {
    if (!ssid || !passphrase || actionKind !== "") return false
    actionManagedByDbus = true
    actionSsid = ssid
    actionKind = "connect"
    failureSsid = ""
    failureReason = ""
    actionTimeout.restart()
    var km = (security === WifiSecurityType.Sae) ? "sae" : "wpa-psk"
    SystemCore.connectWifiPsk(ssid, passphrase, km)
    return true
  }

  function connectEnterprise(ssid, identity, passphrase) {
    if (!ssid || !identity || !passphrase || actionKind !== "") return false
    actionManagedByDbus = true
    actionSsid = ssid
    actionKind = "connect"
    failureSsid = ""
    failureReason = ""
    actionTimeout.restart()
    SystemCore.connectWifiEnterprise(ssid, identity, passphrase)
    return true
  }

  function disconnect(network) {
    runNetworkAction("disconnect", network || connectedWifiNetwork, function(net) { net.disconnect() })
  }

  function disconnectWired() {
    if (wiredDevice && wiredDevice.network) wiredDevice.network.disconnect()
  }

  function disconnectRow(ssid) {
    var network = networkForSsid(ssid)
    if (network) disconnect(network)
  }

  function forget(net) {
    runNetworkAction("forget", net ? networkForSsid(net.ssid) : null, function(network) { network.forget() })
  }

  function scanWifiNetworks() {
    if (!canScanWifi || scanning) return
    var needsRestart = false
    if (wifiDevice) {
      // Deterministic off->150ms->on cycle so NetworkManager issues a real RequestScan instead of coalescing
      wifiDevice.scannerEnabled = false
      needsRestart = true
    }
    _scan.start(needsRestart)
  }

  property Connections dbusConn: Connections {
    target: SystemCore
    function onWifiBandUpdated() {
      root.bandSelected = SystemCore.wifiBandSelected || "auto"
    }
    function onWifiBandSetFinished(success, error) {
      if (success && root.pendingBand !== "") root.bandSelected = root.pendingBand
      root.pendingBand = ""
      SystemCore.refreshWifiBand()
    }
    function onWifiPskFinished(ssid, success, error) {
      if (root.actionKind !== "connect" || root.actionSsid !== ssid) return
      if (success) {
        root.clearNetworkAction()
      } else {
        actionTimeout.stop()
        root.failureSsid = ssid
        root.failureReason = error || "Failed to connect"
        root.actionManagedByDbus = false
        root.actionSsid = ""
        root.actionKind = ""
        SystemCore.refreshWifiBand()
        if (root.panelOpen) root.repromptPassphrase(ssid)
      }
    }
    function onWifiEnterpriseFinished(ssid, success, error) {
      if (root.actionKind !== "connect" || root.actionSsid !== ssid) return
      if (success) {
        root.clearNetworkAction()
      } else {
        actionTimeout.stop()
        var lower = String(error || "").toLowerCase()
        root.failureSsid = ssid
        root.failureReason = (lower.indexOf("secret") !== -1 || lower.indexOf("auth") !== -1 || lower.indexOf("password") !== -1)
          ? "Wrong password"
          : "Connection failed"
        root.actionManagedByDbus = false
        root.actionSsid = ""
        root.actionKind = ""
        SystemCore.refreshWifiBand()
        if (root.panelOpen) root.repromptPassphrase(ssid)
      }
    }
  }

  property Connections activeNetworkConn: Connections {
    target: root.actionManagedByDbus ? null : root.activeNetworkObj
    function onConnectionFailed(reason) {
      var net = root.activeNetworkObj
      var ssid = root.actionSsid
      var ours = root.actionKind === "connect" && ssid !== ""
      var needsCreds = net ? root.requiresCredentials(net.security) : false
      root.failNetworkAction(net, reason)
      if (ours && root.panelOpen && root.shouldRepromptPassphrase(reason, needsCreds)) root.repromptPassphrase(ssid)
    }
    function onConnectedChanged() { if (root.activeNetworkObj) root.checkActionCompletion(root.activeNetworkObj) }
    function onKnownChanged() { if (root.activeNetworkObj) root.checkActionCompletion(root.activeNetworkObj) }
    function onStateChangingChanged() { if (root.activeNetworkObj) root.checkActionCompletion(root.activeNetworkObj) }
  }

  property ScanCycle _scan: ScanCycle {
    restartInterval: 150
    duration: 4000
    onRestartRequested: {
      if (root.panelOpen && root.wifiDevice) {
        root.wifiDevice.scannerEnabled = true
      }
    }
    onFinished: root.syncWifiNetworks()
  }

  property Timer actionTimeout: Timer {
    interval: 30000
    repeat: false
    onTriggered: {
      if (!root.actionKind) return
      var reason
      if (root.actionKind === "connect") reason = "Timed out connecting"
      else if (root.actionKind === "disconnect") reason = "Timed out disconnecting"
      else reason = "Timed out forgetting"
      root.failureSsid = root.actionSsid
      root.failureReason = reason
      root.actionManagedByDbus = false
      root.actionSsid = ""
      root.actionKind = ""
      SystemCore.refreshWifiBand()
      Qt.callLater(function() { if (!root.listUpdatesPaused) root.syncWifiNetworks() })
    }
  }

  Component.onCompleted: syncWifiNetworks()
  Component.onDestruction: if (scannerDevice) scannerDevice.scannerEnabled = false
}
