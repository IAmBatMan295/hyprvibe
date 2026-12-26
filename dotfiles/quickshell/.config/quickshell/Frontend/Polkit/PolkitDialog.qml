import QtQuick
import QtQuick.Layouts
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import "PolkitModel.js" as Model

// Native Polkit authentication dialog aligned with HyprVibe's Split Ledger language
// (Launcher, Panels, and SDDM): crisp 1px outer frame, 0.95 non-blurred card surface,
// 1px edge-to-edge dividers, bare same-background password row, animated verifying bar,
// and flush 50/50 Split Ledger action strip with GPU-scale hover feedback.
Item {
  id: root

  property var flow: null
  property bool fingerprintAvailable: false

  property bool authenticating: false
  property bool hasError: false
  property bool showPassword: false
  property bool _wasResponseRequired: false
  property bool _pendingSubmit: false

  readonly property bool passwordMasked: passwordInput.echoMode === TextInput.Password
  readonly property string currentInputText: passwordInput.text
  readonly property bool cancelBeforeAuthForTest: cancelBtn.x < authBtn.x
  readonly property bool passwordFontLargerForTest: passwordInput.font.pixelSize > PanelStyle.bodySize
  readonly property bool fingerprintFontBiggerForTest: fingerprintLabel.font.pixelSize > PanelStyle.smallSize

  readonly property bool _explicitBgAlpha: ThemeStore.shellValues["polkit.background-alpha"] !== undefined
  readonly property color _baseBg: ThemeStore.polkit.background
  readonly property color cardBackground: (_explicitBgAlpha || _baseBg.a < 0.999)
    ? _baseBg
    : Util.alpha(_baseBg, 0.95)
  readonly property color accentColor: root.hasError ? ThemeStore.polkit.borderError : ThemeStore.polkit.accent
  readonly property color borderColor: root.hasError ? ThemeStore.polkit.borderError : ThemeStore.polkit.border
  readonly property color textColor: ThemeStore.polkit.text
  readonly property color brightTextColor: Qt.lighter(textColor, 1.18)
  readonly property color errorColor: ThemeStore.polkit.textError
  readonly property color mutedText: Util.alpha(textColor, 0.62)
  readonly property color dividerColor: Qt.rgba(PanelStyle.mutedText.r, PanelStyle.mutedText.g, PanelStyle.mutedText.b, 0.34)
  readonly property color hairlineColor: Qt.rgba(PanelStyle.mutedText.r, PanelStyle.mutedText.g, PanelStyle.mutedText.b, 0.18)
  readonly property int cornerRadius: PanelStyle.cornerRadius
  readonly property int borderWidth: 1
  readonly property int dividerHeight: 1
  readonly property int padX: Style.space(20)
  readonly property int passwordFontSize: Math.max(PanelStyle.headingSize, PanelStyle.bodySize + 4)

  readonly property var selectedIdentity: root.flow ? root.flow.selectedIdentity : null
  readonly property string selectedIdentityLabel: Model.identityDisplayName(selectedIdentity)
  readonly property var identities: (root.flow && root.flow.identities) ? root.flow.identities : []
  readonly property bool fingerprintHintVisible: {
    if (!root.flow || root.hasError) return false
    if (Model.promptLooksFingerprint(root.flow.inputPrompt)) return true
    if (Model.promptLooksFingerprint(root.flow.supplementaryMessage)) return true
    return root.fingerprintAvailable && !root.flow.responseVisible
  }
  readonly property bool inputRequired: !!(root.flow && root.flow.isResponseRequired && !root.flow.isCompleted)
  readonly property bool fingerprintWaiting: root.fingerprintHintVisible && !root.inputRequired
  readonly property bool showInputField: !root.fingerprintWaiting
  readonly property string supplementaryText: {
    var formatted = (root.flow && root.flow.supplementaryMessage) ? Model.formatSupplementaryMessage(root.flow.supplementaryMessage) : ""
    if (formatted) return formatted
    return root.hasError ? "Authentication failed. Please try again." : ""
  }
  readonly property bool supplementaryIsDanger: root.hasError || !!(root.flow && (root.flow.supplementaryIsError || Model.isLockoutMessage(root.flow.supplementaryMessage)))

  signal submitRequested(string response)
  signal cancelRequested()

  implicitWidth: Style.space(448)
  implicitHeight: card.height
  width: implicitWidth
  height: implicitHeight

  component EdgeDivider: Rectangle {
    width: cardCol.width
    height: root.dividerHeight
    antialiasing: false
    color: root.dividerColor
  }

  function clearSecret() {
    passwordInput.text = ""
    root.showPassword = false
    root._pendingSubmit = false
  }

  function setInputForTest(value) {
    passwordInput.text = String(value || "")
  }

  function passwordLetterSpacingForTest(revealed) {
    var prev = root.showPassword
    var prevText = passwordInput.text
    passwordInput.text = "secret"
    root.showPassword = !!revealed
    var spacing = passwordInput.font.letterSpacing
    root.showPassword = prev
    passwordInput.text = prevText
    return spacing
  }

  function inputEnabledDuringSubmitForTest() {
    var prevAuth = root.authenticating
    root.authenticating = true
    var ok = passwordInput.enabled === true && passwordInput.readOnly === true
    root.authenticating = prevAuth
    return ok
  }

  function earlyTypingPreservedForTest(mockFlow) {
    if (!mockFlow) return false
    var prevReq = mockFlow.isResponseRequired
    root._wasResponseRequired = false
    mockFlow.isResponseRequired = false
    root.focusInput()
    setInputForTest("early123")
    mockFlow.isResponseRequired = true
    var ok = root.showInputField && passwordInput.enabled && passwordInput.text === "early123"
    mockFlow.isResponseRequired = prevReq
    root.clearSecret()
    return ok
  }

  function focusInput() {
    if (root.showInputField) {
      passwordInput.forceActiveFocus()
    } else {
      card.forceActiveFocus()
    }
  }

  function submit() {
    if (root.authenticating || !root.flow || root.flow.isCompleted || root.flow.isCancelled) return
    if (!root.flow.isResponseRequired) {
      if (passwordInput.text.length > 0 && !root.flow.responseVisible) root._pendingSubmit = true
      return
    }
    var secret = passwordInput.text
    clearSecret()
    root.authenticating = true
    root.hasError = false
    root.submitRequested(secret)
    Qt.callLater(gc)
  }

  function cancel() {
    clearSecret()
    root.authenticating = false
    root.hasError = false
    root.cancelRequested()
    Qt.callLater(gc)
  }

  function cycleIdentity() {
    if (!root.flow || root.identities.length <= 1 || root.authenticating) return
    root.clearSecret()
    var cur = root.flow.selectedIdentity
    var idx = root.identities.indexOf(cur)
    var nextIdx = (idx + 1) % root.identities.length
    root.flow.selectedIdentity = root.identities[nextIdx]
  }

  onFlowChanged: {
    root.authenticating = false
    root.hasError = false
    root._wasResponseRequired = !!(root.flow && root.flow.isResponseRequired)
    root.clearSecret()
    if (PanelStyle.openAnimMs > 0) openAnim.restart()
    Qt.callLater(root.focusInput)
  }

  Component.onCompleted: {
    if (PanelStyle.openAnimMs > 0) openAnim.start()
  }

  Component.onDestruction: root.clearSecret()

  Connections {
    target: root.flow

    function onAuthenticationFailed() {
      root.authenticating = false
      root.hasError = true
      root.clearSecret()
      shakeAnim.restart()
      Qt.callLater(root.focusInput)
    }

    function onAuthenticationSucceeded() {
      root.authenticating = false
      root.hasError = false
      root.clearSecret()
      Qt.callLater(gc)
    }

    function onAuthenticationRequestCancelled() {
      root.authenticating = false
      root.clearSecret()
      Qt.callLater(gc)
    }

    function onInputPromptChanged() {
      if (root._pendingSubmit) root.clearSecret()
    }

    function onResponseVisibleChanged() {
      if (root._pendingSubmit) root.clearSecret()
    }

    function onIsResponseRequiredChanged() {
      var nowRequired = !!(root.flow && root.flow.isResponseRequired)
      if (!nowRequired) {
        if (root._wasResponseRequired) root.clearSecret()
        root.authenticating = false
      } else {
        Qt.callLater(root.focusInput)
        if (root._pendingSubmit && !root.flow.responseVisible) {
          root._pendingSubmit = false
          root.submit()
        } else if (root._pendingSubmit) {
          root.clearSecret()
        }
      }
      root._wasResponseRequired = nowRequired
    }
  }

  Keys.onEscapePressed: function(event) {
    event.accepted = true
    root.cancel()
  }

  ParallelAnimation {
    id: openAnim
    NumberAnimation { target: card; property: "opacity"; from: 0.0; to: 1.0; duration: 130; easing.type: Easing.OutCubic }
    NumberAnimation { target: card; property: "scale"; from: 0.965; to: 1.0; duration: 140; easing.type: Easing.OutCubic }
    NumberAnimation { target: card; property: "enterOffset"; from: 8; to: 0; duration: 140; easing.type: Easing.OutCubic }
  }

  SequentialAnimation {
    id: shakeAnim
    NumberAnimation { target: card; property: "shakeOffset"; to: -8; duration: 40; easing.type: Easing.OutQuad }
    NumberAnimation { target: card; property: "shakeOffset"; to: 8; duration: 50; easing.type: Easing.InOutQuad }
    NumberAnimation { target: card; property: "shakeOffset"; to: -5; duration: 40; easing.type: Easing.InOutQuad }
    NumberAnimation { target: card; property: "shakeOffset"; to: 4; duration: 40; easing.type: Easing.InOutQuad }
    NumberAnimation { target: card; property: "shakeOffset"; to: 0; duration: 35; easing.type: Easing.OutQuad }
  }

  BorderSurface {
    id: card
    property real shakeOffset: 0
    property real enterOffset: 0

    x: shakeOffset
    y: enterOffset
    width: root.width
    height: cardCol.implicitHeight + (root.borderWidth * 2)
    radius: root.cornerRadius
    color: root.cardBackground
    borderSpec: Border.flat(root.borderColor, root.borderWidth)
    transformOrigin: Item.Center

    Column {
      id: cardCol
      x: root.borderWidth
      y: root.borderWidth
      width: card.width - (root.borderWidth * 2)

      // Split Header: icon + bold title left, quiet identity switcher right
      Item {
        width: parent.width
        height: Math.max(Style.space(48), headerTitle.implicitHeight + Style.space(22))

        RowLayout {
          anchors.fill: parent
          anchors.leftMargin: root.padX
          anchors.rightMargin: root.padX
          spacing: Style.space(12)

          Text {
            textFormat: Text.PlainText
            text: root.hasError ? "" : "󰯅"
            color: root.hasError ? root.errorColor : root.accentColor
            font.family: PanelStyle.iconFontFamily
            font.pixelSize: PanelStyle.titleSize

            Behavior on color {
              enabled: PanelStyle.hoverColorAnimMs > 0
              ColorAnimation { duration: PanelStyle.hoverColorAnimMs; easing.type: Easing.OutCubic }
            }
          }

          Text {
            id: headerTitle
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: "Authenticate"
            color: root.brightTextColor
            font.family: PanelStyle.headingFontFamily
            font.pixelSize: PanelStyle.subtitleSize
            font.bold: true
            elide: Text.ElideRight
          }

          Item {
            visible: root.selectedIdentityLabel !== ""
            implicitWidth: identityText.implicitWidth
            implicitHeight: identityText.implicitHeight + Style.space(8)

            Text {
              id: identityText
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: root.selectedIdentityLabel + (root.identities.length > 1 ? " ▾" : "")
              color: (identityMouse.containsMouse && root.identities.length > 1) ? root.accentColor : root.mutedText
              font.family: PanelStyle.monoFontFamily
              font.pixelSize: PanelStyle.captionSize

              Behavior on color {
                enabled: PanelStyle.hoverColorAnimMs > 0
                ColorAnimation { duration: PanelStyle.hoverColorAnimMs; easing.type: Easing.OutCubic }
              }
            }

            MouseArea {
              id: identityMouse
              anchors.fill: parent
              hoverEnabled: true
              enabled: root.identities.length > 1 && !root.authenticating
              cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
              onClicked: root.cycleIdentity()
            }
          }
        }
      }

      EdgeDivider {}

      // Open Subject Section (zero nested box)
      Column {
        width: parent.width
        topPadding: Style.space(16)
        bottomPadding: Style.space(16)
        leftPadding: root.padX
        rightPadding: root.padX
        spacing: Style.space(6)

        Text {
          width: parent.width - (root.padX * 2)
          textFormat: Text.PlainText
          text: root.flow ? Model.authorizationLabel(root.flow.message) : "Authentication required"
          color: root.textColor
          font.family: PanelStyle.fontFamily
          font.pixelSize: PanelStyle.bodySize
          wrapMode: Text.Wrap
        }

        Text {
          width: parent.width - (root.padX * 2)
          visible: text !== ""
          textFormat: Text.PlainText
          text: root.flow && root.flow.actionId ? root.flow.actionId : ""
          color: root.mutedText
          font.family: PanelStyle.monoFontFamily
          font.pixelSize: PanelStyle.captionSize
          elide: Text.ElideMiddle
        }
      }

      // Fingerprint hint (open row with subtle biometric pulse)
      Item {
        visible: root.fingerprintHintVisible
        width: parent.width
        height: fingerprintRow.implicitHeight + Style.space(18)

        Rectangle {
          anchors.top: parent.top
          width: parent.width
          height: 1
          antialiasing: false
          color: root.hairlineColor
        }

        RowLayout {
          id: fingerprintRow
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.leftMargin: root.padX
          anchors.rightMargin: root.padX
          spacing: Style.space(10)

          Text {
            textFormat: Text.PlainText
            text: "󰈷"
            color: root.accentColor
            font.family: PanelStyle.iconFontFamily
            font.pixelSize: PanelStyle.titleSize

            SequentialAnimation on opacity {
              running: root.fingerprintHintVisible && !root.hasError && !root.authenticating && Style.effects.animations
              loops: Animation.Infinite
              NumberAnimation { from: 1.0; to: 0.42; duration: 1100; easing.type: Easing.InOutSine }
              NumberAnimation { from: 0.42; to: 1.0; duration: 1100; easing.type: Easing.InOutSine }
            }
          }

          Text {
            id: fingerprintLabel
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: "Touch fingerprint sensor or enter password"
            color: root.mutedText
            font.family: PanelStyle.fontFamily
            font.pixelSize: PanelStyle.subtitleSize
            wrapMode: Text.Wrap
          }
        }
      }

      EdgeDivider {}

      // Bare Full-Width Password Row (EXACT same background as card — zero different bg tint or nested box)
      Item {
        visible: root.showInputField
        width: parent.width
        height: Math.max(Style.space(54), root.passwordFontSize + Style.space(28))

        RowLayout {
          anchors.fill: parent
          anchors.leftMargin: root.padX
          anchors.rightMargin: root.padX
          spacing: Style.space(12)

          Text {
            textFormat: Text.PlainText
            text: root.hasError ? "" : ""
            color: root.hasError ? root.errorColor : (passwordInput.activeFocus ? root.accentColor : root.mutedText)
            font.family: PanelStyle.iconFontFamily
            font.pixelSize: PanelStyle.subtitleSize

            Behavior on color {
              enabled: PanelStyle.hoverColorAnimMs > 0
              ColorAnimation { duration: PanelStyle.hoverColorAnimMs; easing.type: Easing.OutCubic }
            }
          }

          Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            TextInput {
              id: passwordInput
              anchors.fill: parent
              verticalAlignment: TextInput.AlignVCenter
              focus: root.showInputField
              enabled: true
              readOnly: root.authenticating
              echoMode: (!(root.flow && root.flow.responseVisible) && !root.showPassword)
                ? TextInput.Password
                : TextInput.Normal
              passwordCharacter: "•"
              color: root.brightTextColor
              selectionColor: PanelStyle.selectionFill
              selectedTextColor: root.brightTextColor
              font.family: PanelStyle.fontFamily
              font.pixelSize: root.passwordFontSize
              font.letterSpacing: (echoMode === TextInput.Password && text.length > 0) ? Style.space(4) : 0
              rightPadding: 12
              clip: true

              onAccepted: root.submit()
              Keys.onEscapePressed: function(event) {
                event.accepted = true
                root.cancel()
              }
            }

            Text {
              anchors.verticalCenter: parent.verticalCenter
              visible: passwordInput.text.length === 0
              textFormat: Text.PlainText
              text: {
                var p = (root.flow && root.flow.inputPrompt) ? String(root.flow.inputPrompt).replace(/:\s*$/, "").trim() : ""
                return p || "Password"
              }
              color: root.mutedText
              font.family: PanelStyle.fontFamily
              font.pixelSize: PanelStyle.bodySize
              opacity: passwordInput.activeFocus ? 0.65 : 0.90
            }
          }

          Item {
            visible: !(root.flow && root.flow.responseVisible)
            Layout.preferredWidth: Style.space(28)
            Layout.preferredHeight: Style.space(28)

            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: root.showPassword ? "󰈈" : "󰈉"
              color: eyeMouse.containsMouse ? root.brightTextColor : root.mutedText
              font.family: PanelStyle.iconFontFamily
              font.pixelSize: PanelStyle.titleSize
              renderType: Text.QtRendering
              transformOrigin: Item.Center
              scale: eyeMouse.containsMouse ? 1.12 : 1.0

              Behavior on scale {
                enabled: PanelStyle.rowScaleAnimMs > 0
                NumberAnimation { duration: PanelStyle.rowScaleAnimMs; easing.type: Easing.OutCubic }
              }
              Behavior on color {
                enabled: PanelStyle.hoverColorAnimMs > 0
                ColorAnimation { duration: PanelStyle.hoverColorAnimMs; easing.type: Easing.OutCubic }
              }
            }

            MouseArea {
              id: eyeMouse
              anchors.fill: parent
              hoverEnabled: true
              enabled: !root.authenticating
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                root.showPassword = !root.showPassword
                passwordInput.forceActiveFocus()
              }
            }
          }
        }
      }

      // Smoothly Animated Supplementary / Error Strip
      Item {
        visible: height > 0
        clip: true
        width: parent.width
        height: root.supplementaryText !== "" ? (suppLabel.implicitHeight + Style.space(18)) : 0
        opacity: root.supplementaryText !== "" ? 1.0 : 0.0

        Behavior on height {
          enabled: PanelStyle.drawerAnimMs > 0
          NumberAnimation { duration: PanelStyle.drawerAnimMs; easing.type: Easing.OutCubic }
        }
        Behavior on opacity {
          enabled: PanelStyle.drawerAnimMs > 0
          NumberAnimation { duration: PanelStyle.drawerAnimMs; easing.type: Easing.OutCubic }
        }

        Text {
          id: suppLabel
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.leftMargin: root.padX
          anchors.rightMargin: root.padX
          textFormat: Text.PlainText
          text: root.supplementaryText
          color: root.supplementaryIsDanger ? root.errorColor : root.mutedText
          font.family: PanelStyle.monoFontFamily
          font.pixelSize: PanelStyle.smallSize
          wrapMode: Text.Wrap
        }
      }

      // Edge Divider with animated verifying progress sweep
      Rectangle {
        width: cardCol.width
        height: root.authenticating ? 2 : root.dividerHeight
        antialiasing: false
        color: root.dividerColor
        clip: true

        Rectangle {
          visible: root.authenticating
          width: parent.width * 0.35
          height: parent.height
          color: root.accentColor
          antialiasing: false

          SequentialAnimation on x {
            running: root.authenticating && Style.effects.animations
            loops: Animation.Infinite
            NumberAnimation { from: -cardCol.width * 0.35; to: cardCol.width; duration: 750; easing.type: Easing.InOutCubic }
          }
        }
      }

      // Split Ledger Flush 50/50 Action Footer (Cancel left | 1px divider | Authenticate right)
      RowLayout {
        width: parent.width
        height: Style.space(46)
        spacing: 0

        Item {
          id: cancelBtn
          Layout.fillWidth: true
          Layout.fillHeight: true

          Rectangle {
            anchors.fill: parent
            color: cancelMouse.containsMouse
              ? Qt.rgba(root.errorColor.r, root.errorColor.g, root.errorColor.b, 0.16)
              : "transparent"

            Behavior on color {
              enabled: PanelStyle.hoverColorAnimMs > 0
              ColorAnimation { duration: PanelStyle.hoverColorAnimMs; easing.type: Easing.OutCubic }
            }
          }

          Text {
            id: cancelLabel
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "CANCEL"
            color: cancelMouse.containsMouse ? root.errorColor : root.mutedText
            font.family: PanelStyle.fontFamily
            font.pixelSize: PanelStyle.smallSize
            font.bold: true
            font.letterSpacing: 1.3
            renderType: Text.QtRendering
            transformOrigin: Item.Center
            scale: cancelMouse.containsMouse ? 1.05 : 1.0

            Behavior on scale {
              enabled: PanelStyle.rowScaleAnimMs > 0
              NumberAnimation { duration: PanelStyle.rowScaleAnimMs; easing.type: Easing.OutCubic }
            }
            Behavior on color {
              enabled: PanelStyle.hoverColorAnimMs > 0
              ColorAnimation { duration: PanelStyle.hoverColorAnimMs; easing.type: Easing.OutCubic }
            }
          }

          MouseArea {
            id: cancelMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.cancel()
          }
        }

        Rectangle {
          visible: authBtn.visible
          Layout.preferredWidth: 1
          Layout.fillHeight: true
          antialiasing: false
          color: root.dividerColor
        }

        Item {
          id: authBtn
          visible: root.showInputField || root.authenticating
          enabled: Model.canSubmitResponse(root.flow, root.authenticating)
          Layout.fillWidth: true
          Layout.fillHeight: true

          Rectangle {
            anchors.fill: parent
            color: (authBtn.enabled && authMouse.containsMouse)
              ? Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.16)
              : "transparent"

            Behavior on color {
              enabled: PanelStyle.hoverColorAnimMs > 0
              ColorAnimation { duration: PanelStyle.hoverColorAnimMs; easing.type: Easing.OutCubic }
            }
          }

          Text {
            id: authLabel
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.authenticating ? "VERIFYING..." : "AUTHENTICATE"
            color: !authBtn.enabled
              ? root.mutedText
              : (authMouse.containsMouse ? root.brightTextColor : root.textColor)
            font.family: PanelStyle.fontFamily
            font.pixelSize: PanelStyle.smallSize
            font.bold: true
            font.letterSpacing: 1.3
            renderType: Text.QtRendering
            transformOrigin: Item.Center
            scale: (authBtn.enabled && authMouse.containsMouse) ? 1.05 : 1.0

            Behavior on scale {
              enabled: PanelStyle.rowScaleAnimMs > 0
              NumberAnimation { duration: PanelStyle.rowScaleAnimMs; easing.type: Easing.OutCubic }
            }
            Behavior on color {
              enabled: PanelStyle.hoverColorAnimMs > 0
              ColorAnimation { duration: PanelStyle.hoverColorAnimMs; easing.type: Easing.OutCubic }
            }
          }

          MouseArea {
            id: authMouse
            anchors.fill: parent
            hoverEnabled: true
            enabled: authBtn.enabled
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.submit()
          }
        }
      }
    }
  }
}
