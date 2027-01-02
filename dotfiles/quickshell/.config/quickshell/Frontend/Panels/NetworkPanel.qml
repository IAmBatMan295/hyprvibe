import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Networking
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import "../Ui/PanelCursorModel.js" as CursorModel

// Launcher-aligned Network / Wi-Fi panel bound to C++ DBus NetworkService & PanelStyle.
BarPopoutPanel {
  id: root
  moduleName: "hyprvibe.network"
  titleText: "Network"
  service: NetworkService
  iconText: NetworkService.icon
  iconTooltip: NetworkService.kind === "wifi"
    ? ((NetworkService.connectedWifiNetwork ? NetworkService.connectedWifiNetwork.name : "Wi-Fi")
      + (NetworkService.signalStrength >= 0 ? " (" + NetworkService.signalStrength + "%)" : ""))
    : (NetworkService.kind === "ethernet"
      ? (NetworkService.wiredTypeLabel + (NetworkService.wiredLabel && NetworkService.wiredLabel !== NetworkService.wiredTypeLabel ? " · " + NetworkService.wiredLabel : ""))
      : "Disconnected")
  preventAutoClose: root.passwordSsid !== "" || NetworkService.busy
  keysBlocked: root.passwordSsid !== ""

  focusSection: "wifi"
  selectedIndex: -1

  property int bandIndex: 0
  readonly property bool bandAutoFocused: focusSection === "band" && selectedIndex === -1
  readonly property bool wifiActionFocused: focusSection === "wifi" && actionFocused

  property string passwordSsid: ""
  property string passwordText: ""
  property string identityText: ""
  property string lastServiceActionKind: ""

  readonly property int refreshHeaderIndex: NetworkService.canScanWifi ? 0 : -1
  readonly property int toggleHeaderIndex: NetworkService.canToggleWifi ? (NetworkService.canScanWifi ? 1 : 0) : -1
  readonly property int headerActionCount: (NetworkService.canScanWifi ? 1 : 0) + (NetworkService.canToggleWifi ? 1 : 0)
  readonly property bool refreshHeaderHasCursor: cursorActive && focusSection === "header" && headerIndex === refreshHeaderIndex
  readonly property bool toggleHeaderHasCursor: cursorActive && focusSection === "header" && headerIndex === toggleHeaderIndex

  readonly property var filteredWifiNetworks: NetworkService.displayedWifiNetworks || []

  readonly property var cursorSections: {
    var list = []
    if (NetworkService.canSelectBand) {
      list.push({
        id: "band",
        count: NetworkService.bandPillsVisible ? NetworkService.bandAvailable.length : 0,
        floor: -1,
        horizontal: "index"
      })
    }
    if (filteredWifiNetworks.length > 0) {
      list.push({
        id: "wifi",
        count: filteredWifiNetworks.length,
        floor: 0,
        horizontal: "action"
      })
    }
    return list
  }

  onHeaderActionCountChanged: headerIndex = CursorModel.clampHeaderIndex(headerIndex, headerActionCount)
  onSelectedIndexChanged: {
    if (focusSection === "band" && selectedIndex >= 0) bandIndex = selectedIndex
  }

  function sectionTitleAt(idx) {
    var nets = filteredWifiNetworks
    if (idx < 0 || idx >= nets.length) return ""
    var net = nets[idx]
    if (!net) return ""
    if (net.known && idx === 0) return "KNOWN NETWORKS"
    if (!net.known && (idx === 0 || (nets[idx - 1] && nets[idx - 1].known))) return "AVAILABLE NETWORKS"
    return ""
  }

  function openPasswordPrompt(ssid) {
    if (passwordSsid !== ssid) {
      passwordText = ""
      identityText = ""
    }
    passwordSsid = ssid
  }

  function cancelPasswordPrompt() {
    passwordSsid = ""
    passwordText = ""
    identityText = ""
  }

  function activateHeader() {
    if (headerIndex === refreshHeaderIndex) NetworkService.scanWifiNetworks()
    else if (headerIndex === toggleHeaderIndex) NetworkService.toggleNetwork()
  }

  function activateBand() {
    if (bandAutoFocused) {
      toggleBandAuto()
      return
    }
    if (bandIndex < 0 || bandIndex >= NetworkService.bandAvailable.length) return
    NetworkService.setBand(NetworkService.bandAvailable[bandIndex])
  }

  function toggleBandAuto() {
    if (NetworkService.bandSelected !== "auto") {
      NetworkService.setBand("auto")
      return
    }
    if (NetworkService.bandCurrent === "") return
    NetworkService.setBand(NetworkService.bandCurrent)
  }

  function syncBandIndex() {
    var idx = NetworkService.bandAvailable.indexOf(NetworkService.bandSelected)
    bandIndex = idx >= 0 ? idx : 0
    if (focusSection === "band") {
      selectedIndex = NetworkService.bandPillsVisible ? bandIndex : -1
    }
  }

  function activateSelected() {
    var nets = filteredWifiNetworks
    if (NetworkService.busy || selectedIndex < 0 || selectedIndex >= nets.length) return
    var net = nets[selectedIndex]
    if (!net) return
    if (wifiActionFocused && NetworkService.canForgetNetwork(net)) { NetworkService.forget(net); return }
    if (net.connected) return
    if (NetworkService.requiresCredentials(net.security) && !net.known) { openPasswordPrompt(net.ssid); return }
    NetworkService.connectDirectly(net.ssid)
  }

  function syncCursorAfterNetworks() {
    var nets = filteredWifiNetworks
    if (nets.length === 0) {
      selectedIndex = -1
      actionFocused = false
      if (focusSection === "wifi") focusSection = NetworkService.canSelectBand ? "band" : "header"
    } else if (passwordSsid !== "") {
      applyCursorState(CursorModel.reselectByKey(
        cursorState(), cursorSections, headerActionCount, passwordSsid,
        function(secId, ssid) {
          if (secId !== "wifi") return -1
          for (var i = 0; i < nets.length; i++) {
            if (nets[i] && nets[i].ssid === ssid) return i
          }
          return -1
        },
        {}
      ))
    } else if (selectedIndex >= nets.length) {
      selectedIndex = nets.length - 1
    } else if (selectedIndex < 0 && opened && focusSection === "wifi") {
      selectedIndex = 0
    }
    if (focusSection === "wifi" && (selectedIndex < 0 || selectedIndex >= nets.length || !NetworkService.canForgetNetwork(nets[selectedIndex]))) {
      actionFocused = false
    }
  }

  onOpenedChanged: {
    if (opened) {
      cancelPasswordPrompt()
      NetworkService.setListUpdatesPaused(false)
      var nets = filteredWifiNetworks
      selectedIndex = nets.length > 0 ? 0 : -1
      actionFocused = false
      focusSection = nets.length > 0 ? "wifi" : (NetworkService.canSelectBand ? "band" : "header")
      syncBandIndex()
      cursorActive = false
    } else {
      cancelPasswordPrompt()
      NetworkService.setListUpdatesPaused(false)
    }
  }

  Component.onDestruction: {
    NetworkService.setListUpdatesPaused(false)
  }

  onPasswordSsidChanged: {
    if (opened) NetworkService.setListUpdatesPaused(passwordSsid !== "")
    if (passwordSsid === "" && opened) {
      passwordText = ""
      refocusKeyCatcher()
    }
  }

  onMoveRequested: function(dx, dy) {
    if (!root.cursorActive) {
      root.cursorActive = true
      if (dy >= 0) return
    }
    var st = root.cursorState()
    if (dy !== 0) {
      var prevBandAuto = root.bandAutoFocused
      st = CursorModel.moveVertical(st, dy, root.cursorSections, root.headerActionCount, {
        resetHeaderOnEnter: true,
        requireHeaderCount: true,
        enterUpIndex: function(upSec) {
          return (upSec.id === "band" && NetworkService.bandPillsVisible)
            ? root.bandIndex
            : (upSec.count > 0 ? upSec.count - 1 : upSec.floor)
        }
      })
      if (dy > 0 && root.focusSection === "band" && prevBandAuto && NetworkService.bandPillsVisible && st.section === "band") {
        st.index = root.bandIndex
      }
    }
    if (dx !== 0) {
      st = CursorModel.moveHorizontal(st, dx, root.cursorSections, root.headerActionCount, function(secId, idx) {
        if (secId !== "wifi") return false
        var nets = root.filteredWifiNetworks
        return idx >= 0 && idx < nets.length && NetworkService.canForgetNetwork(nets[idx])
      })
    }
    root.applyCursorState(st)
  }

  onActivateRequested: {
    if (!root.cursorActive) return
    if (root.focusSection === "header") root.activateHeader()
    else if (root.focusSection === "band") root.activateBand()
    else root.activateSelected()
  }

  onKeyCloseRequested: {
    if (root.passwordSsid !== "") root.cancelPasswordPrompt()
    else root.close()
  }

  onKeyText: function(t) {
    if (t === "r" || t === "R") {
      if (root.passwordSsid !== "") root.cancelPasswordPrompt()
      NetworkService.scanWifiNetworks()
    } else if (t === "w" || t === "W") {
      NetworkService.toggleNetwork()
    }
  }

  Connections {
    target: Networking
    function onWifiEnabledChanged() {
      if (!Networking.wifiEnabled && root.passwordSsid !== "") root.cancelPasswordPrompt()
    }
  }

  Connections {
    target: NetworkService
    function onWifiNetworksChanged() { root.syncCursorAfterNetworks() }
    function onBandAvailableChanged() {
      if (root.bandIndex > NetworkService.bandAvailable.length - 1)
        root.bandIndex = Math.max(0, NetworkService.bandAvailable.length - 1)
    }
    function onCanSelectBandChanged() {
      if (!NetworkService.canSelectBand && root.focusSection === "band") {
        root.focusSection = root.filteredWifiNetworks.length > 0 ? "wifi" : "header"
        root.selectedIndex = root.filteredWifiNetworks.length > 0 ? 0 : -1
      }
    }
    function onBandPillsVisibleChanged() {
      if (!NetworkService.bandPillsVisible && root.focusSection === "band") root.selectedIndex = -1
    }
    function onRepromptPassphrase(ssid) {
      if (!root.opened) return
      root.openPasswordPrompt(ssid)
    }
    function onActionKindChanged() {
      if (root.lastServiceActionKind === "connect" && NetworkService.actionKind === "" && NetworkService.failureReason === "") {
        root.cancelPasswordPrompt()
      }
      root.lastServiceActionKind = NetworkService.actionKind
    }
  }

  headerActions: Component {
    RowLayout {
      spacing: Style.space(6)

      Button {
        visible: NetworkService.canScanWifi
        enabled: !NetworkService.scanning
        iconSpinning: NetworkService.scanning
        iconText: ""
        tooltipText: NetworkService.scanning ? "Scanning for networks…" : "Scan networks (r)"
        hasCursor: root.refreshHeaderHasCursor && !NetworkService.scanning
        foreground: PanelStyle.foreground
        accent: PanelStyle.accent
        bordered: false
        borderHoverOnly: true
        onHovered: function(on) { if (on && !NetworkService.scanning) root.setHeaderCursor(root.refreshHeaderIndex) }
        onClicked: {
          if (root.passwordSsid !== "") root.cancelPasswordPrompt()
          NetworkService.scanWifiNetworks()
        }
      }

      ToggleSwitch {
        id: powerSwitch
        visible: NetworkService.canToggleWifi
        checked: Networking.wifiEnabled
        hasCursor: root.toggleHeaderHasCursor
        foreground: PanelStyle.foreground
        onHovered: function(on) { if (on) root.setHeaderCursor(root.toggleHeaderIndex) }
        onToggled: {
          if (root.passwordSsid !== "") root.cancelPasswordPrompt()
          NetworkService.toggleNetwork()
        }

        PanelToolTip {
          visible: powerSwitch.containsMouse
          text: NetworkService.toggleHint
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

      // Connected Wired / USB Tethering status row
      Column {
        visible: NetworkService.wiredConnected
        width: parent.width
        spacing: Style.space(4)

        PanelSectionHeader {
          text: "WIRED"
          foreground: PanelStyle.foreground
        }

        LedgerRow {
          width: parent.width
          bleedX: root.panelPadding
          showHairline: false
          current: true
          interactive: false
          iconText: "󰈀"
          iconColor: PanelStyle.mutedText
          iconSize: PanelStyle.titleSize
          animateIcon: false
          titleText: NetworkService.wiredTypeLabel
          titleColor: PanelStyle.foreground
          titleBold: true
          titleSize: PanelStyle.bodySize
          animateTitle: false
          statusText: (NetworkService.wiredLabel && NetworkService.wiredLabel !== NetworkService.wiredTypeLabel)
            ? (NetworkService.wiredLabel + " · Connected")
            : "Connected"
          statusColor: PanelStyle.mutedText

          rightActions: [
            InlineTextAction {
              visible: NetworkService.canDisconnectWired
              text: "Disconnect"
              minWidth: Style.space(68)
              hotColor: root.bar ? root.bar.urgent : PanelStyle.accent
              anchors.verticalCenter: parent.verticalCenter
              onClicked: NetworkService.disconnectWired()
            }
          ]
        }
      }

      PanelSeparator {
        visible: NetworkService.wiredConnected && NetworkService.wifiStationAvailable
        bleedX: root.panelPadding
      }

      // Flat ledger Band selector row (no separate bg box or border)
      Item {
        visible: NetworkService.canSelectBand
        width: parent.width
        implicitHeight: bandCol.implicitHeight + Style.space(6)
        height: implicitHeight

        Column {
          id: bandCol
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(8)

          Item {
            width: parent.width
            implicitHeight: Math.max(bandHeader.implicitHeight, bandAutoRow.implicitHeight)

            PanelSectionHeader {
              id: bandHeader
              text: NetworkService.bandSectionTitle
              foreground: PanelStyle.foreground
              topPad: 0
              bottomPad: 0
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
            }

            Row {
              id: bandAutoRow
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(6)

              PanelSectionHeader {
                id: bandAutoLabel
                text: "AUTO"
                foreground: PanelStyle.foreground
                topPad: 0
                bottomPad: 0
                anchors.verticalCenter: parent.verticalCenter
              }

              ToggleSwitch {
                id: bandAutoSwitch
                anchors.verticalCenter: bandAutoLabel.verticalCenter
                anchors.verticalCenterOffset: Math.round(bandAutoLabel.topPadding / 2)
                checked: !NetworkService.bandPinned
                busy: NetworkService.bandBusy
                hasCursor: root.cursorActive && root.bandAutoFocused
                foreground: PanelStyle.foreground
                onToggled: root.toggleBandAuto()
                onHovered: function(isHovered) {
                  if (isHovered) root.setCursor("band", -1, false)
                }

                PanelToolTip {
                  visible: bandAutoSwitch.containsMouse
                  text: NetworkService.bandPinned
                    ? "Let Wi-Fi pick the band"
                    : "Stay on " + NetworkService.bandLabel(NetworkService.bandCurrent)
                  fontFamily: PanelStyle.fontFamily
                }
              }
            }
          }

          Item {
            id: bandPillsClip
            width: parent.width
            clip: true
            visible: height > 0
            height: NetworkService.bandPillsVisible ? bandRow.implicitHeight : 0
            opacity: NetworkService.bandPillsVisible ? 1 : 0

            Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

            Row {
              id: bandRow
              width: parent.width
              spacing: Style.space(6)

              readonly property int count: Math.max(1, NetworkService.bandAvailable.length)
              readonly property real cellWidth: (width - spacing * (count - 1)) / count

              Repeater {
                model: NetworkService.bandAvailable

                delegate: Item {
                  required property var modelData
                  required property int index
                  width: bandRow.cellWidth
                  height: bandPill.implicitHeight

                  BandPill {
                    id: bandPill
                    band: modelData
                    slot: index
                    width: parent.width
                  }
                }
              }
            }
          }
        }
      }

      PanelSeparator {
        visible: NetworkService.canSelectBand && NetworkService.wifiStationAvailable && root.filteredWifiNetworks.length > 0
        bleedX: root.panelPadding
      }

      PanelListView {
        id: networkList
        visible: NetworkService.wifiStationAvailable && root.filteredWifiNetworks.length > 0
        bleedX: root.panelPadding
        width: parent.width + (root.panelPadding * 2)
        maxViewportHeight: root.maxListViewportHeight(bodyColumn, networkList)

        model: root.filteredWifiNetworks
        currentIndex: root.focusSection === "wifi" ? root.selectedIndex : -1

        delegate: Item {
          required property var modelData
          required property int index
          readonly property string sectionTitle: root.sectionTitleAt(index)
          readonly property bool nextIsNewSection: index + 1 >= root.filteredWifiNetworks.length
            || root.sectionTitleAt(index + 1) !== ""
          width: ListView.view.width
          height: delegateColumn.implicitHeight

          Column {
            id: delegateColumn
            x: root.panelPadding
            width: networkList.contentColumnWidth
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

            NetworkRow {
              width: parent.width
              net: modelData
              index: parent.parent.index
              isLastInSection: nextIsNewSection
            }
          }
        }
      }

      Column {
        visible: NetworkService.wifiStationAvailable && NetworkService.scanning
        width: parent.width
        spacing: Style.space(6)

        PanelSeparator {
          visible: root.filteredWifiNetworks.length > 0
          bleedX: root.panelPadding
        }

        PanelSectionHeader {
          text: "AVAILABLE NETWORKS"
          foreground: PanelStyle.foreground
          bottomPad: 0
        }

        PanelBusyBar {
          running: NetworkService.scanning
        }

        Item {
          width: parent.width
          height: PanelStyle.rowHeightSingle
          Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "Scanning for Wi-Fi networks…"
            color: PanelStyle.mutedText
            font.family: PanelStyle.fontFamily
            font.pixelSize: PanelStyle.smallSize
          }
        }
      }

      Text {
        visible: !NetworkService.wifiStationAvailable && !NetworkService.wiredConnected
        width: parent.width
        textFormat: Text.PlainText
        text: "No network connection"
        color: PanelStyle.mutedText
        font.family: PanelStyle.fontFamily
        font.pixelSize: PanelStyle.smallSize
      }

      Text {
        visible: !NetworkService.scanning && NetworkService.wifiStationAvailable && root.filteredWifiNetworks.length === 0
        width: parent.width
        textFormat: Text.PlainText
        text: Networking.wifiEnabled
          ? "No networks found — click refresh to scan"
          : "Wi-Fi is disabled"
        color: PanelStyle.mutedText
        font.family: PanelStyle.fontFamily
        font.pixelSize: PanelStyle.smallSize
      }
    }
  }

  component BandPill: Button {
    id: pill
    required property string band
    required property int slot

    text: NetworkService.bandLabel(band)
    tooltipText: NetworkService.bandTooltip(band)
    fontSize: PanelStyle.smallSize
    foreground: PanelStyle.foreground
    fontFamily: PanelStyle.fontFamily
    horizontalPadding: Style.spacing.controlPaddingX
    verticalPadding: Style.spacing.controlPaddingY + Style.space(2)
    bordered: true

    active: NetworkService.bandCurrent === band
    selected: NetworkService.bandEffective === band
    hasCursor: root.cursorActive && root.focusSection === "band"
      && !root.bandAutoFocused && root.bandIndex === slot

    onClicked: NetworkService.setBand(band)
    onHovered: function(isHovered) {
      if (!isHovered) return
      root.bandIndex = pill.slot
      root.setCursor("band", pill.slot, false)
    }
  }

  component NetworkRow: LedgerRow {
    id: row
    bleedX: root.panelPadding
    property bool isLastInSection: false
    showHairline: !isLastInSection
    required property var net
    required property int index

    readonly property bool isConnected: !!(net && net.connected)
    readonly property bool isKnown: !!(net && net.known)
    readonly property bool requiresCredentials: net ? NetworkService.requiresCredentials(net.security) : false
    readonly property bool isEnterprise: net
      ? (net.security === WifiSecurityType.Wpa2Eap || net.security === WifiSecurityType.WpaEap)
      : false
    readonly property bool canForget: NetworkService.canForgetNetwork(net)
    readonly property bool isSelected: root.focusSection === "wifi" && root.selectedIndex === index
    readonly property bool forgetFocused: isSelected && root.wifiActionFocused && canForget
    readonly property bool isBusy: NetworkService.actionKind !== "" && NetworkService.actionSsid === (net ? net.ssid : "")
    readonly property bool isFailed: NetworkService.failureReason !== "" && NetworkService.failureSsid === (net ? net.ssid : "")
    readonly property bool isPasswordOpen: root.passwordSsid !== "" && root.passwordSsid === (net ? net.ssid : "")
    property bool showPassword: false

    hasCursor: root.cursorActive && isSelected && !root.wifiActionFocused
    current: isConnected
    rowEnabled: !NetworkService.busy
    rowCursorShape: row.net && !row.isConnected ? Qt.PointingHandCursor : Qt.ArrowCursor
    drawerOpen: row.isPasswordOpen
    drawerBottomPad: Style.spacing.md

    iconText: row.net ? NetworkService.wifiIconFor(row.net.signal) : ""
    iconColor: row.isConnected ? PanelStyle.accent : (row.hasCursor ? PanelStyle.lightForeground : row.statusColor)
    titleText: row.net ? (row.net.ssid || "Hidden") : ""
    titleColor: (row.isConnected || row.hasCursor) ? PanelStyle.lightForeground : PanelStyle.mutedText
    titleBold: row.isConnected || row.hasCursor

    statusText: {
      if (!net) return ""
      if (isPasswordOpen) return ""
      if (isBusy && NetworkService.actionKind === "connect") return "Connecting…"
      if (isBusy && NetworkService.actionKind === "disconnect") return "Disconnecting…"
      if (isBusy && NetworkService.actionKind === "forget") return "Forgetting…"
      if (isFailed) return NetworkService.failureReason || "Failed"
      if (isConnected) return "Connected"
      return ""
    }

    statusColor: {
      if (isFailed) return root.bar ? root.bar.urgent : PanelStyle.accent
      if (isBusy) return PanelStyle.lightForeground
      return PanelStyle.mutedText
    }

    onRowHover: function(hovered) {
      if (hovered) root.setCursor("wifi", row.index, false)
    }

    onRowClicked: {
      if (!row.net) return
      root.setCursor("wifi", row.index, false)
      if (row.isConnected) return
      if (row.requiresCredentials && !row.isKnown) {
        if (row.isPasswordOpen) root.cancelPasswordPrompt()
        else root.openPasswordPrompt(row.net.ssid)
        return
      }
      NetworkService.connectDirectly(row.net.ssid)
    }

    onDrawerLoaded: function(item) {
      if (row.isPasswordOpen) Qt.callLater(item.focusPrimaryInput)
    }

    rightActions: [
      Text {
        visible: row.requiresCredentials && !row.isKnown && !row.isConnected
        anchors.verticalCenter: parent.verticalCenter
        text: "󰌾"
        color: PanelStyle.mutedText
        font.family: PanelStyle.iconFontFamily
        font.pixelSize: PanelStyle.subtitleSize
      },
      InlineTextAction {
        visible: row.canForget && !row.isPasswordOpen
        text: "Forget"
        minWidth: Style.space(46)
        hotColor: root.bar ? root.bar.urgent : PanelStyle.accent
        focused: row.forgetFocused
        anchors.verticalCenter: parent.verticalCenter
        onHoveredChanged: if (hovered) root.setCursor("wifi", row.index, true)
        onClicked: if (row.net) NetworkService.forget(row.net)
      },
      InlineTextAction {
        visible: row.isConnected && !row.isPasswordOpen
        text: "Disconnect"
        minWidth: Style.space(68)
        hotColor: root.bar ? root.bar.urgent : PanelStyle.accent
        anchors.verticalCenter: parent.verticalCenter
        onClicked: if (row.net) NetworkService.disconnectRow(row.net.ssid)
      }
    ]

    drawerComponent: Component {
      Item {
        id: drawerContent
        implicitHeight: (idField.visible ? idField.implicitHeight + Style.space(4) : 0) + pwField.implicitHeight + Style.spacing.rowGap

        function focusPrimaryInput() {
          if (!row.isPasswordOpen || row.isBusy || row.isFailed) return
          if (row.isEnterprise && idField.visible) idField.forceActiveFocus()
          else if (pwField.visible) pwField.forceActiveFocus()
        }

        function submitCredentials() {
          if (!row.net || NetworkService.busy) return
          var pwd = pwField.text
          var ident = idField.text
          if (pwd.length === 0) return
          if (row.isEnterprise && ident.length === 0) {
            idField.forceActiveFocus()
            return
          }
          if (!row.isEnterprise) {
            var validPsk = (pwd.length >= 8 && pwd.length <= 63) || /^[0-9a-fA-F]{64}$/.test(pwd)
            if (!validPsk) {
              root.passwordText = pwd
              NetworkService.failureSsid = row.net.ssid
              NetworkService.failureReason = "Passphrase must be 8–63 characters"
              return
            }
          }
          var started = row.isEnterprise
            ? NetworkService.connectEnterprise(row.net.ssid, ident, pwd)
            : NetworkService.connectWithPassphrase(row.net.ssid, pwd, row.net.security)
          if (!started) return
          root.passwordText = ""
          pwField.text = ""
          row.showPassword = false
          Qt.callLater(gc)
        }

        Component.onDestruction: {
          idField.text = ""
          pwField.text = ""
          row.showPassword = false
        }

        Timer {
          id: failureTimer
          interval: 2000
          running: row.isFailed && row.isPasswordOpen
          onTriggered: {
            NetworkService.failureSsid = ""
            NetworkService.failureReason = ""
            if (row.isPasswordOpen && pwField.text === "" && root.passwordText !== "") {
              pwField.text = root.passwordText
            }
            pwField.forceActiveFocus()
          }
        }

        TextField {
          id: idField
          visible: row.isEnterprise && !row.isBusy && !row.isFailed
          anchors.left: parent.left
          anchors.right: connectPwBtn.left
          anchors.top: parent.top
          anchors.rightMargin: Style.space(6)
          placeholderText: "Identity (user@domain)"
          font.family: PanelStyle.fontFamily
          font.pixelSize: PanelStyle.bodySize
          foreground: PanelStyle.foreground
          horizontalPadding: Style.spacing.controlGap
          verticalPadding: Style.spacing.controlPaddingY
          enabled: !row.isBusy

          onAccepted: pwField.forceActiveFocus()
          onTextChanged: if (row.isPasswordOpen && text !== root.identityText) root.identityText = text
          Keys.onEscapePressed: root.cancelPasswordPrompt()

          onVisibleChanged: if (visible && row.isPasswordOpen) Qt.callLater(forceActiveFocus)
          Component.onCompleted: {
            if (row.isPasswordOpen) text = root.identityText
            if (visible && row.isPasswordOpen) Qt.callLater(forceActiveFocus)
          }
        }

        TextField {
          id: pwField
          visible: !row.isBusy && !row.isFailed
          anchors.left: parent.left
          anchors.right: connectPwBtn.left
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Style.spacing.rowGap / 2
          anchors.rightMargin: Style.space(6)
          password: !row.showPassword
          placeholderText: "Passphrase"
          font.family: PanelStyle.fontFamily
          font.pixelSize: PanelStyle.bodySize
          foreground: PanelStyle.foreground
          horizontalPadding: Style.spacing.controlGap
          rightPadding: horizontalPadding + Style.space(28)
          verticalPadding: Style.spacing.controlPaddingY
          enabled: !row.isBusy

          onAccepted: drawerContent.submitCredentials()
          onTextChanged: if (row.isPasswordOpen && text !== root.passwordText) root.passwordText = text
          Keys.onEscapePressed: root.cancelPasswordPrompt()

          onVisibleChanged: if (visible && row.isPasswordOpen && !row.isEnterprise) Qt.callLater(forceActiveFocus)
          Component.onCompleted: {
            if (row.isPasswordOpen) text = root.passwordText
            if (visible && row.isPasswordOpen && !row.isEnterprise) Qt.callLater(forceActiveFocus)
          }
        }

        PasswordEyeButton {
          z: 2
          visible: pwField.visible
          enabled: !row.isBusy
          shown: row.showPassword
          buttonSize: Style.space(24)
          iconSize: PanelStyle.subtitleSize
          anchors.right: pwField.right
          anchors.rightMargin: Style.space(4)
          anchors.verticalCenter: pwField.verticalCenter
          onToggled: {
            row.showPassword = !row.showPassword
            root.registerPopupInteraction()
            pwField.forceActiveFocus()
          }
        }

        Connections {
          target: root
          function onPasswordSsidChanged() {
            row.showPassword = false
            idField.text = row.isPasswordOpen ? root.identityText : ""
            pwField.text = row.isPasswordOpen ? root.passwordText : ""
          }
        }

        BorderSurface {
          id: statusMsgWrapper
          visible: row.isBusy || row.isFailed
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          height: Style.spacing.controlHeight
          color: "transparent"
          borderSpec: Border.flat(row.isFailed ? (root.bar ? root.bar.urgent : PanelStyle.accent) : PanelStyle.accent, 1)
          radius: Style.innerRadius(PanelStyle.cornerRadius, Math.round(root.panelPadding / 2))

          Text {
            textFormat: Text.PlainText
            anchors.fill: parent
            anchors.leftMargin: Style.space(8)
            anchors.rightMargin: Style.space(8)
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            text: row.isFailed ? (NetworkService.failureReason !== "" ? NetworkService.failureReason : "Connection failed") : "Connecting..."
            color: row.isFailed ? (root.bar ? root.bar.urgent : PanelStyle.accent) : PanelStyle.foreground
            font.family: PanelStyle.fontFamily
            font.pixelSize: PanelStyle.smallSize
          }
        }

        Button {
          id: connectPwBtn
          visible: !row.isBusy && !row.isFailed
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          enabled: row.net && pwField.text.length > 0 && (!row.isEnterprise || idField.text.length > 0)
          iconText: "󰄬"
          tooltipText: "Connect"
          bordered: true
          foreground: PanelStyle.foreground
          hoverColor: PanelStyle.accent
          iconFontFamily: PanelStyle.iconFontFamily
          fontFamily: PanelStyle.fontFamily
          onClicked: drawerContent.submitCredentials()
        }
      }
    }
  }
}
