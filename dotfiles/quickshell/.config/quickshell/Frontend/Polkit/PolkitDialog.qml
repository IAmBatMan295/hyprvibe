import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Backend.Config
import qs.Backend.Services
import qs.Frontend.Styles
import qs.Frontend.Ui
import "PolkitModel.js" as Model

// Native Polkit authentication dialog styled in HyprVibe's Twin-Chamber + Header-Identity layout.
// Reads ThemeStore.polkit, PanelStyle, and Style tokens dynamically so Settings & themes propagate live.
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

  readonly property bool _explicitBgAlpha: ThemeStore.userShellValues["polkit.background-alpha"] !== undefined
  readonly property color _baseBg: ThemeStore.polkit.background
  readonly property color cardBackground: (_explicitBgAlpha || _baseBg.a < 0.999)
    ? _baseBg
    : Util.alpha(_baseBg, 0.85)
  readonly property color _darkBase: Qt.darker(_baseBg, 1.35)
  readonly property color headerDarkBackground: Qt.rgba(
    _darkBase.r, _darkBase.g, _darkBase.b,
    Math.min(0.92, Math.max(0.75, cardBackground.a))
  )
  readonly property color accentColor: root.hasError ? ThemeStore.polkit.borderError : ThemeStore.polkit.accent
  readonly property color borderColor: root.hasError ? ThemeStore.polkit.borderError : ThemeStore.polkit.border
  readonly property color textColor: ThemeStore.polkit.text
  readonly property color errorColor: ThemeStore.polkit.textError
  readonly property color mutedText: Util.alpha(textColor, 0.65)
  readonly property int cornerRadius: PanelStyle.cornerRadius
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

  signal submitRequested(string response)
  signal cancelRequested()

  implicitWidth: Style.space(390)
  implicitHeight: card.implicitHeight
  width: implicitWidth
  height: implicitHeight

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
      if (passwordInput.text.length > 0) root._pendingSubmit = true
      return
    }
    var secret = passwordInput.text
    clearSecret()
    root.authenticating = true
    root.hasError = false
    root.submitRequested(secret)
  }

  function cancel() {
    clearSecret()
    root.authenticating = false
    root.hasError = false
    root.cancelRequested()
  }

  function cycleIdentity() {
    if (!root.flow || root.identities.length <= 1 || root.authenticating) return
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
    Qt.callLater(root.focusInput)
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
    }

    function onAuthenticationRequestCancelled() {
      root.authenticating = false
      root.clearSecret()
    }

    function onIsResponseRequiredChanged() {
      var nowRequired = !!(root.flow && root.flow.isResponseRequired)
      if (!nowRequired) {
        if (root._wasResponseRequired) root.clearSecret()
        root.authenticating = false
      } else {
        Qt.callLater(root.focusInput)
        if (root._pendingSubmit) {
          root._pendingSubmit = false
          root.submit()
        }
      }
      root._wasResponseRequired = nowRequired
    }
  }

  Keys.onEscapePressed: function(event) {
    event.accepted = true
    root.cancel()
  }

  SequentialAnimation {
    id: shakeAnim
    NumberAnimation { target: card; property: "shakeOffset"; to: -8; duration: 45; easing.type: Easing.OutQuad }
    NumberAnimation { target: card; property: "shakeOffset"; to: 8; duration: 55; easing.type: Easing.InOutQuad }
    NumberAnimation { target: card; property: "shakeOffset"; to: -5; duration: 45; easing.type: Easing.InOutQuad }
    NumberAnimation { target: card; property: "shakeOffset"; to: 4; duration: 45; easing.type: Easing.InOutQuad }
    NumberAnimation { target: card; property: "shakeOffset"; to: 0; duration: 40; easing.type: Easing.OutQuad }
  }

  BorderSurface {
    id: card

    property real shakeOffset: 0

    x: shakeOffset
    width: root.width
    padding: PanelStyle.padding
    implicitHeight: mainColumn.implicitHeight + contentTopInset + contentBottomInset
    height: implicitHeight
    radius: root.cornerRadius
    color: root.cardBackground
    borderSpec: Border.panelsOrPopupSpec(root.borderColor, root.borderColor, Math.max(1, Style.space(2)))

    Column {
      id: mainColumn
      x: card.contentLeftInset
      y: card.contentTopInset
      width: card.width - card.contentLeftInset - card.contentRightInset
      spacing: Style.space(12)

      // Header pill pairing left LeadingIconCell badge with right identity badge
      Rectangle {
        id: headerBar
        width: parent.width
        height: Math.max(Style.space(38), headerTitle.implicitHeight + Style.space(16))
        radius: root.cornerRadius
        color: root.headerDarkBackground

        RowLayout {
          anchors.fill: parent
          anchors.margins: 1
          spacing: 0

          LeadingIconCell {
            Layout.preferredWidth: headerBar.height - 2
            Layout.fillHeight: true
            outerRadius: headerBar.radius
            borderInset: 1
            fillColor: root.accentColor
            dividerWidth: 0
            iconText: GlitchBus.panelGlyph(root.hasError ? "" : "")
            iconColor: Qt.rgba(root.headerDarkBackground.r, root.headerDarkBackground.g, root.headerDarkBackground.b, 1.0)
            fontFamily: PanelStyle.iconFontFamily
            fontSize: PanelStyle.titleSize
          }

          RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.leftMargin: Style.space(10)
            Layout.rightMargin: Style.space(8)
            spacing: Style.space(6)

            Text {
              id: headerTitle
              Layout.fillWidth: true
              textFormat: Text.PlainText
              text: GlitchBus.panelText("Authenticate")
              color: Qt.lighter(root.textColor, 1.18)
              font.family: PanelStyle.headingFontFamily
              font.pixelSize: PanelStyle.subtitleSize
              font.bold: true
              elide: Text.ElideRight
            }

            Rectangle {
              visible: root.selectedIdentityLabel !== ""
              implicitWidth: identityPillRow.implicitWidth + Style.space(10)
              implicitHeight: Style.space(22)
              radius: Math.max(0, Math.min(root.cornerRadius > 2 ? root.cornerRadius - 2 : root.cornerRadius, Style.space(6)))
              color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.16)
              border.width: 1
              border.color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.35)

              Row {
                id: identityPillRow
                anchors.centerIn: parent
                spacing: Style.space(4)

                Text {
                  textFormat: Text.PlainText
                  text: ""
                  color: root.accentColor
                  font.family: PanelStyle.iconFontFamily
                  font.pixelSize: PanelStyle.captionSize
                  anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                  textFormat: Text.PlainText
                  text: root.selectedIdentityLabel + (root.identities.length > 1 ? " ▾" : "")
                  color: root.textColor
                  font.family: PanelStyle.fontFamily
                  font.pixelSize: PanelStyle.captionSize
                  font.bold: true
                  anchors.verticalCenter: parent.verticalCenter
                }
              }

              MouseArea {
                anchors.fill: parent
                enabled: root.identities.length > 1 && !root.authenticating
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: root.cycleIdentity()
              }
            }
          }
        }

        Rectangle {
          anchors.fill: parent
          radius: parent.radius
          color: "transparent"
          border.width: 1
          border.color: root.hasError
            ? Util.alpha(root.errorColor, 0.55)
            : Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.30)
        }
      }

      // Subject Chamber (bordered compartment framing request & action ID)
      BorderSurface {
        width: parent.width
        padding: Style.space(10)
        implicitHeight: subjCol.implicitHeight + contentTopInset + contentBottomInset
        radius: Math.max(0, root.cornerRadius > 2 ? root.cornerRadius - 2 : root.cornerRadius)
        color: Qt.rgba(0, 0, 0, 0.20)
        borderSpec: Border.flat(Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.20), 1)

        Column {
          id: subjCol
          x: parent.contentLeftInset
          y: parent.contentTopInset
          width: parent.width - parent.contentLeftInset - parent.contentRightInset
          spacing: Style.space(4)

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: root.flow ? Model.authorizationLabel(root.flow.message) : "Authentication required"
            color: root.textColor
            font.family: PanelStyle.fontFamily
            font.pixelSize: PanelStyle.bodySize
            font.bold: true
            wrapMode: Text.Wrap
          }

          Text {
            width: parent.width
            visible: text !== ""
            textFormat: Text.PlainText
            text: root.flow && root.flow.actionId ? root.flow.actionId : ""
            color: root.mutedText
            font.family: PanelStyle.monoFontFamily
            font.pixelSize: PanelStyle.captionSize
            elide: Text.ElideMiddle
          }
        }
      }

      // Credential Area: Fingerprint above input, bare input row, plain error text below
      Column {
        width: parent.width
        spacing: Style.space(6)
        visible: root.showInputField

        RowLayout {
          id: fingerprintRow
          width: parent.width
          visible: root.fingerprintHintVisible
          spacing: Style.space(6)

          Text {
            textFormat: Text.PlainText
            text: "󰈷"
            color: root.accentColor
            font.family: PanelStyle.iconFontFamily
            font.pixelSize: PanelStyle.subtitleSize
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

        RowLayout {
          width: parent.width
          spacing: Style.space(6)

          TextField {
            id: passwordInput
            Layout.fillWidth: true
            focus: root.showInputField
            readOnly: root.authenticating
            password: !(root.flow && root.flow.responseVisible) && !root.showPassword
            foreground: root.textColor
            accent: root.hasError ? root.errorColor : root.accentColor
            font.family: PanelStyle.fontFamily
            font.pixelSize: root.passwordFontSize
            font.letterSpacing: (password && text.length > 0) ? Style.space(4) : 0
            placeholderText: {
              var p = (root.flow && root.flow.inputPrompt) ? String(root.flow.inputPrompt).replace(/:\s*$/, "").trim() : ""
              return p || "Password"
            }
            onAccepted: root.submit()
            Keys.onEscapePressed: function(event) {
              event.accepted = true
              root.cancel()
            }
          }

          PanelActionButton {
            visible: !(root.flow && root.flow.responseVisible)
            size: passwordInput.implicitHeight
            iconText: root.showPassword ? "" : ""
            tooltipText: root.showPassword ? "Hide password" : "Show password"
            foreground: root.textColor
            hoverColor: root.accentColor
            accent: root.accentColor
            bordered: true
            focusable: true
            enabled: !root.authenticating
            onClicked: {
              root.showPassword = !root.showPassword
              passwordInput.forceActiveFocus()
            }
          }
        }

        Text {
          id: suppLabel
          width: parent.width
          visible: text !== ""
          textFormat: Text.PlainText
          text: {
            var formatted = (root.flow && root.flow.supplementaryMessage) ? Model.formatSupplementaryMessage(root.flow.supplementaryMessage) : ""
            if (formatted) return formatted
            return root.hasError ? "Authentication failed. Please try again." : ""
          }
          color: (root.hasError || (root.flow && (root.flow.supplementaryIsError || Model.isLockoutMessage(root.flow.supplementaryMessage))))
            ? root.errorColor
            : root.mutedText
          font.family: PanelStyle.fontFamily
          font.pixelSize: PanelStyle.smallSize
          wrapMode: Text.Wrap
        }
      }

      // Fingerprint-only fallback action error if waiting without text input
      Text {
        width: parent.width
        visible: !root.showInputField && suppLabel.text !== ""
        textFormat: Text.PlainText
        text: suppLabel.text
        color: root.errorColor
        font.family: PanelStyle.fontFamily
        font.pixelSize: PanelStyle.smallSize
        wrapMode: Text.Wrap
      }

      // Action row: Cancel left, Authenticate right
      RowLayout {
        width: parent.width
        spacing: Style.space(8)

        Button {
          id: cancelBtn
          text: "Cancel"
          foreground: root.textColor
          accent: root.accentColor
          fontFamily: PanelStyle.fontFamily
          fontSize: PanelStyle.bodySize
          bordered: true
          focusable: true
          onClicked: root.cancel()
        }

        Item { Layout.fillWidth: true }

        Button {
          id: authBtn
          text: root.authenticating ? "Verifying..." : "Authenticate"
          visible: root.showInputField || root.authenticating
          enabled: Model.canSubmitResponse(root.flow, root.authenticating)
          selected: true
          foreground: root.textColor
          accent: root.accentColor
          fontFamily: PanelStyle.fontFamily
          fontSize: PanelStyle.bodySize
          bordered: true
          focusable: true
          onClicked: root.submit()
        }
      }
    }
  }
}
