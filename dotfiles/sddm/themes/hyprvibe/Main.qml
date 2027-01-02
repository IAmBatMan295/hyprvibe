import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import QtQuick.Effects
import "components" as Components

Rectangle {
    id: root
    width: Screen.width
    height: Screen.height
    color: root.surfaceColor

    function cfgStr(key, fallback) {
        return (typeof config !== "undefined" && config && config[key]) ? config[key] : fallback
    }
    function cfgNum(key, fallback) {
        if (typeof config === "undefined" || !config || config[key] === undefined || config[key] === "")
            return fallback
        const n = Number(config[key])
        return isNaN(n) ? fallback : n
    }
    function cfgInt(key, fallback, allowZero) {
        const n = cfgNum(key, NaN)
        return (!isNaN(n) && (allowZero ? n >= 0 : n > 0)) ? Math.round(n) : fallback
    }

    // Configuration directly from theme.conf (written dynamically by bin/hyprvibe-theme) with safe fallbacks
    readonly property string rawBgSource: cfgStr("background", "")
    readonly property string bgSource: /^assets\/default-bg\.(jpg|jpeg|png|webp)$/i.test(rawBgSource) ? rawBgSource : ""
    readonly property real blurAmount: Math.min(1.0, Math.max(0.0, cfgNum("blurRadius", 32) / 100.0))
    readonly property color accentColor: cfgStr("accentColor", "#e0e0e0")
    readonly property color surfaceColor: cfgStr("surfaceColor", "#0d0d0d")
    readonly property color textColor: cfgStr("textColor", "#f2f2f2")
    readonly property color brightTextColor: Qt.lighter(root.textColor, 1.25)
    readonly property color mutedColor: cfgStr("mutedColor", "#8a8a8a")
    readonly property color errorColor: cfgStr("errorColor", "#e06c75")
    readonly property color borderColor: cfgStr("borderColor", "#3a3a3a")
    readonly property color dividerColor: Qt.rgba(root.mutedColor.r, root.mutedColor.g, root.mutedColor.b, 0.34)
    readonly property color hairlineColor: Qt.rgba(root.mutedColor.r, root.mutedColor.g, root.mutedColor.b, 0.18)
    readonly property color washStrongColor: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.24)
    readonly property string fontFamily: cfgStr("fontFamily", "JetBrainsMono Nerd Font")
    readonly property string headingFontFamily: cfgStr("headingFontFamily", root.fontFamily)
    readonly property string clockFontFamily: cfgStr("clockFontFamily", root.headingFontFamily)
    readonly property string iconFontFamily: cfgStr("iconFontFamily", "Symbols Nerd Font")
    readonly property int bodyFontSize: cfgInt("fontSize", 15, false)
    readonly property int headingFontSize: cfgInt("headingFontSize", 14, false)
    readonly property int clockFontSize: cfgInt("clockFontSize", 55, false)
    readonly property int cornerRadius: cfgInt("cornerRadius", 0, true)

    readonly property bool capsLockOn: (typeof keyboard !== "undefined" && keyboard) ? !!keyboard.capsLock : false
    readonly property bool anySelectorOpen: userSelect.isOpen || sessionSelect.isOpen
    property bool loginFailed: false
    property bool showPassword: false

    function closeSelectors() {
        userSelect.close()
        sessionSelect.close()
    }

    component EdgeDivider: Rectangle {
        width: parent ? parent.width : 0
        height: 1
        antialiasing: false
        color: root.dividerColor
    }

    component IconButton: Item {
        id: iconBtn
        required property string icon
        property color baseColor: root.mutedColor
        property color hoverColor: root.brightTextColor
        property real hoverScale: 1.12
        signal clicked()

        implicitWidth: 28
        implicitHeight: 28

        Text {
            anchors.centerIn: parent
            text: iconBtn.icon
            font.family: root.iconFontFamily
            font.pixelSize: root.bodyFontSize + 4
            color: iconArea.containsMouse ? iconBtn.hoverColor : iconBtn.baseColor
            renderType: Text.QtRendering
            transformOrigin: Item.Center
            scale: iconArea.containsMouse ? iconBtn.hoverScale : 1.0

            Behavior on scale { NumberAnimation { duration: 135; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
        }

        MouseArea {
            id: iconArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: iconBtn.clicked()
        }
    }

    Connections {
        target: sddm
        function onLoginFailed() {
            root.loginFailed = true
            passwordInput.text = ""
            passwordInput.forceActiveFocus()
            shakeAnim.restart()
        }
        function onLoginSucceeded() {
            root.loginFailed = false
            unlockAnim.restart()
        }
    }

    // Background Wallpaper Image
    Image {
        id: bgImage
        anchors.fill: parent
        source: root.bgSource
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        visible: false
    }

    // Realtime MultiEffect Blur on wallpaper backdrop ONLY (never on the card itself)
    MultiEffect {
        anchors.fill: bgImage
        source: bgImage
        blurEnabled: true
        blur: root.blurAmount
        blurMax: 42
        brightness: -0.18
        contrast: 0.04
    }

    // Subtle dark scrim for legibility
    Rectangle {
        anchors.fill: parent
        color: "#050508"
        opacity: 0.38
    }

    // Click outside card closes open inline selectors smoothly
    MouseArea {
        anchors.fill: parent
        z: 5
        enabled: root.anySelectorOpen
        onClicked: root.closeSelectors()
    }

    // Split Ledger Login Card: crisp 1px outer border, opaque non-blurred 0.96 surface,
    // 1px edge dividers, smooth animated dropdowns, and same-background bare password row.
    Item {
        id: cardHost
        z: 10
        width: 468
        height: authCard.height
        anchors.centerIn: parent
        transformOrigin: Item.Center

        property real shakeX: 0
        property real enterY: 0

        transform: Translate {
            x: cardHost.shakeX
            y: cardHost.enterY
        }

        ParallelAnimation {
            id: openAnim
            NumberAnimation { target: cardHost; property: "opacity"; from: 0.0; to: 1.0; duration: 150; easing.type: Easing.OutCubic }
            NumberAnimation { target: cardHost; property: "scale"; from: 0.965; to: 1.0; duration: 160; easing.type: Easing.OutCubic }
            NumberAnimation { target: cardHost; property: "enterY"; from: 10; to: 0; duration: 160; easing.type: Easing.OutCubic }
        }

        ParallelAnimation {
            id: unlockAnim
            NumberAnimation { target: cardHost; property: "opacity"; to: 0.0; duration: 110; easing.type: Easing.OutCubic }
            NumberAnimation { target: cardHost; property: "scale"; to: 0.97; duration: 110; easing.type: Easing.OutCubic }
            NumberAnimation { target: actionButtons; property: "opacity"; to: 0.0; duration: 90; easing.type: Easing.OutCubic }
        }

        Rectangle {
            id: authCard
            width: parent.width
            height: cardCol.implicitHeight + 2
            radius: root.cornerRadius
            color: Qt.rgba(root.surfaceColor.r, root.surfaceColor.g, root.surfaceColor.b, 0.96)
            border.width: 1
            border.color: root.loginFailed ? root.errorColor : root.accentColor
            antialiasing: root.cornerRadius > 0
            clip: true

            Behavior on border.color { ColorAnimation { duration: 140; easing.type: Easing.OutCubic } }

            Column {
                id: cardCol
                x: 1
                y: 1
                width: parent.width - 2

                // Split Header
                Item {
                    width: parent.width
                    height: Math.max(48, root.headingFontSize + 33)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 20
                        anchors.rightMargin: 20

                        Text {
                            Layout.fillWidth: true
                            text: "Sign In"
                            font.family: root.headingFontFamily
                            font.pixelSize: root.headingFontSize
                            font.bold: true
                            color: root.brightTextColor
                            renderType: Text.NativeRendering
                        }

                        Text {
                            text: "WAYLAND"
                            font.family: root.clockFontFamily
                            font.pixelSize: Math.max(9, root.bodyFontSize - 3)
                            font.letterSpacing: 1.0
                            color: root.mutedColor
                            renderType: Text.NativeRendering
                        }
                    }
                }

                EdgeDivider {}

                // Time & Date Band
                Components.Clock {
                    width: parent.width
                    textColor: root.brightTextColor
                    accentColor: root.accentColor
                    mutedColor: root.mutedColor
                    fontFamily: root.fontFamily
                    headingFontFamily: root.headingFontFamily
                    clockFontFamily: root.clockFontFamily
                    bodyFontSize: root.bodyFontSize
                    headingFontSize: root.headingFontSize
                    clockFontSize: root.clockFontSize
                }

                EdgeDivider {}

                // Split Ledger Animated Inline Selectors
                Components.LedgerSelect {
                    id: userSelect
                    width: parent.width
                    label: "USER"
                    model: userModel
                    primaryRole: 257
                    fallbackRole: Qt.DisplayRole
                    rowFallbackPrefix: "user"
                    preferredExact: (typeof userModel !== "undefined" && userModel && userModel.lastUser) ? String(userModel.lastUser) : ""
                    valueMaxWidthOffset: 130
                    brightTextColor: root.brightTextColor
                    accentColor: root.accentColor
                    mutedColor: root.mutedColor
                    fontFamily: root.fontFamily
                    clockFontFamily: root.clockFontFamily
                    iconFontFamily: root.iconFontFamily
                    bodyFontSize: root.bodyFontSize
                    onIsOpenChanged: if (isOpen) sessionSelect.close()
                }

                EdgeDivider { color: root.hairlineColor }

                Components.LedgerSelect {
                    id: sessionSelect
                    width: parent.width
                    label: "SESSION"
                    model: sessionModel
                    primaryRole: 260
                    fallbackRole: Qt.DisplayRole
                    emptyFallback: "Hyprland"
                    preferredTokens: [["uwsm", "hyprland"], ["hyprland"]]
                    valueMaxWidthOffset: 150
                    brightTextColor: root.brightTextColor
                    accentColor: root.accentColor
                    mutedColor: root.mutedColor
                    fontFamily: root.fontFamily
                    clockFontFamily: root.clockFontFamily
                    iconFontFamily: root.iconFontFamily
                    bodyFontSize: root.bodyFontSize
                    onIsOpenChanged: if (isOpen) userSelect.close()
                }

                EdgeDivider {}

                // Bare Password Row (EXACT same surface background as card — zero tint difference)
                Item {
                    width: parent.width
                    height: Math.max(58, root.bodyFontSize + 44)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 20
                        anchors.rightMargin: 18
                        spacing: 12

                        Text {
                            text: root.loginFailed ? "" : ""
                            font.family: root.iconFontFamily
                            font.pixelSize: root.bodyFontSize + 2
                            color: root.loginFailed ? root.errorColor : (passwordInput.activeFocus ? root.accentColor : root.mutedColor)

                            Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true

                            TextInput {
                                id: passwordInput
                                anchors.fill: parent
                                verticalAlignment: TextInput.AlignVCenter
                                echoMode: root.showPassword ? TextInput.Normal : TextInput.Password
                                passwordCharacter: "•"
                                font.family: root.fontFamily
                                font.pixelSize: root.bodyFontSize + 2
                                font.letterSpacing: (!root.showPassword && text.length > 0) ? 3 : 0
                                color: root.brightTextColor
                                selectionColor: root.washStrongColor
                                selectedTextColor: root.brightTextColor
                                rightPadding: 12
                                clip: true
                                focus: true

                                onTextChanged: {
                                    if (root.loginFailed) root.loginFailed = false
                                }

                                Keys.onReturnPressed: root.submitLogin()
                                Keys.onEnterPressed: root.submitLogin()
                                Keys.onEscapePressed: {
                                    if (root.anySelectorOpen) root.closeSelectors()
                                }
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: passwordInput.text.length === 0
                                text: root.capsLockOn ? "Password  [CAPS]" : "Enter password..."
                                font.family: root.fontFamily
                                font.pixelSize: root.bodyFontSize
                                color: root.capsLockOn ? root.accentColor : root.mutedColor
                                opacity: passwordInput.activeFocus ? 0.65 : 0.90
                                renderType: Text.NativeRendering
                            }
                        }

                        IconButton {
                            icon: root.showPassword ? "󰈈" : "󰈉"
                            onClicked: {
                                root.showPassword = !root.showPassword
                                passwordInput.forceActiveFocus()
                            }
                        }

                        IconButton {
                            icon: "󰁔"
                            baseColor: passwordInput.text.length > 0 ? root.brightTextColor : root.mutedColor
                            hoverColor: root.accentColor
                            hoverScale: 1.14
                            onClicked: root.submitLogin()
                        }
                    }
                }

                // Smoothly Animated Inline Status Strip (shown only on auth failure or Caps Lock)
                Item {
                    visible: height > 0
                    clip: true
                    width: parent.width
                    height: (root.loginFailed || root.capsLockOn) ? Math.max(32, root.bodyFontSize + 18) : 0
                    opacity: (root.loginFailed || root.capsLockOn) ? 1.0 : 0.0

                    Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 20
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.loginFailed ? "Authentication failed. Try again." : "Caps Lock is on"
                        font.family: root.fontFamily
                        font.pixelSize: Math.max(10, root.bodyFontSize - 2)
                        color: root.loginFailed ? root.errorColor : root.accentColor
                        renderType: Text.NativeRendering
                    }
                }
            }
        }

        SequentialAnimation {
            id: shakeAnim
            NumberAnimation { target: cardHost; property: "shakeX"; from: 0; to: -9; duration: 40; easing.type: Easing.OutQuad }
            NumberAnimation { target: cardHost; property: "shakeX"; from: -9; to: 9; duration: 50; easing.type: Easing.InOutQuad }
            NumberAnimation { target: cardHost; property: "shakeX"; from: 9; to: -5; duration: 40; easing.type: Easing.InOutQuad }
            NumberAnimation { target: cardHost; property: "shakeX"; from: -5; to: 5; duration: 40; easing.type: Easing.InOutQuad }
            NumberAnimation { target: cardHost; property: "shakeX"; from: 5; to: 0; duration: 35; easing.type: Easing.OutQuad }
        }
    }

    // Split Ledger Action Buttons (Bottom Right)
    Components.ActionButtons {
        id: actionButtons
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 36
        textColor: root.textColor
        accentColor: root.accentColor
        errorColor: root.errorColor
        fontFamily: root.fontFamily
        bodyFontSize: root.bodyFontSize
        cornerRadius: root.cornerRadius
    }

    function submitLogin() {
        if (!userSelect.currentValue) return
        sddm.login(userSelect.currentValue, passwordInput.text, sessionSelect.currentIndex)
    }

    Component.onCompleted: {
        openAnim.start()
        passwordInput.forceActiveFocus()
    }
}
