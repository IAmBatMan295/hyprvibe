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

    // Configuration directly from theme.conf (written dynamically by bin/hyprvibe-theme) with safe fallbacks
    readonly property string bgSource: (typeof config !== "undefined" && config && config.background) ? config.background : ""
    readonly property real blurAmount: Math.min(1.0, Math.max(0.0, Number((typeof config !== "undefined" && config && config.blurRadius !== undefined) ? config.blurRadius : 32) / 100.0))
    readonly property color accentColor: (typeof config !== "undefined" && config && config.accentColor) ? config.accentColor : "#e0e0e0"
    readonly property color surfaceColor: (typeof config !== "undefined" && config && config.surfaceColor) ? config.surfaceColor : "#0d0d0d"
    readonly property color textColor: (typeof config !== "undefined" && config && config.textColor) ? config.textColor : "#f2f2f2"
    readonly property color brightTextColor: Qt.lighter(root.textColor, 1.25)
    readonly property color mutedColor: (typeof config !== "undefined" && config && config.mutedColor) ? config.mutedColor : "#8a8a8a"
    readonly property color errorColor: (typeof config !== "undefined" && config && config.errorColor) ? config.errorColor : "#e06c75"
    readonly property color borderColor: (typeof config !== "undefined" && config && config.borderColor) ? config.borderColor : "#3a3a3a"
    readonly property color dividerColor: Qt.rgba(root.mutedColor.r, root.mutedColor.g, root.mutedColor.b, 0.34)
    readonly property color hairlineColor: Qt.rgba(root.mutedColor.r, root.mutedColor.g, root.mutedColor.b, 0.18)
    readonly property color washStrongColor: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.24)
    readonly property string fontFamily: (typeof config !== "undefined" && config && config.fontFamily) ? config.fontFamily : "JetBrainsMono Nerd Font"
    readonly property string headingFontFamily: (typeof config !== "undefined" && config && config.headingFontFamily) ? config.headingFontFamily : root.fontFamily
    readonly property string clockFontFamily: (typeof config !== "undefined" && config && config.clockFontFamily) ? config.clockFontFamily : root.headingFontFamily
    readonly property string iconFontFamily: (typeof config !== "undefined" && config && config.iconFontFamily) ? config.iconFontFamily : "JetBrainsMono Nerd Font"
    readonly property int cornerRadius: (typeof config !== "undefined" && config && config.cornerRadius !== undefined && Number(config.cornerRadius) >= 0)
        ? Math.round(Number(config.cornerRadius))
        : 0

    readonly property bool capsLockOn: (typeof keyboard !== "undefined" && keyboard) ? !!keyboard.capsLock : false
    property bool loginFailed: false
    property bool showPassword: false

    component EdgeDivider: Rectangle {
        width: parent ? parent.width : 0
        height: 1
        antialiasing: false
        color: root.dividerColor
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

    Connections {
        target: userSelect
        function onIsOpenChanged() {
            if (userSelect.isOpen) sessionSelect.close()
        }
    }

    Connections {
        target: sessionSelect
        function onIsOpenChanged() {
            if (sessionSelect.isOpen) userSelect.close()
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
        enabled: userSelect.isOpen || sessionSelect.isOpen
        onClicked: {
            userSelect.close()
            sessionSelect.close()
        }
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
            antialiasing: false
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
                    height: 48

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 20
                        anchors.rightMargin: 20

                        Text {
                            Layout.fillWidth: true
                            text: "Sign In"
                            font.family: root.headingFontFamily
                            font.pixelSize: 15
                            font.bold: true
                            color: root.brightTextColor
                            renderType: Text.NativeRendering
                        }

                        Text {
                            text: "WAYLAND"
                            font.family: root.clockFontFamily
                            font.pixelSize: 11
                            font.letterSpacing: 1.0
                            color: root.mutedColor
                            renderType: Text.NativeRendering
                        }
                    }
                }

                EdgeDivider { width: parent.width }

                // Time & Date Band
                Components.Clock {
                    width: parent.width
                    textColor: root.brightTextColor
                    accentColor: root.accentColor
                    mutedColor: root.mutedColor
                    fontFamily: root.fontFamily
                    headingFontFamily: root.headingFontFamily
                    clockFontFamily: root.clockFontFamily
                }

                EdgeDivider { width: parent.width }

                // Split Ledger Animated Inline Selectors
                Components.UserSelect {
                    id: userSelect
                    width: parent.width
                    model: userModel
                    surfaceColor: root.surfaceColor
                    textColor: root.textColor
                    brightTextColor: root.brightTextColor
                    accentColor: root.accentColor
                    mutedColor: root.mutedColor
                    fontFamily: root.fontFamily
                    clockFontFamily: root.clockFontFamily
                    iconFontFamily: root.iconFontFamily
                }

                Rectangle {
                    width: parent.width
                    height: 1
                    antialiasing: false
                    color: root.hairlineColor
                }

                Components.SessionSelect {
                    id: sessionSelect
                    width: parent.width
                    model: sessionModel
                    surfaceColor: root.surfaceColor
                    textColor: root.textColor
                    brightTextColor: root.brightTextColor
                    accentColor: root.accentColor
                    mutedColor: root.mutedColor
                    fontFamily: root.fontFamily
                    clockFontFamily: root.clockFontFamily
                    iconFontFamily: root.iconFontFamily
                }

                EdgeDivider { width: parent.width }

                // Bare Password Row (EXACT same surface background as card — zero tint difference)
                Item {
                    width: parent.width
                    height: 58

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 20
                        anchors.rightMargin: 18
                        spacing: 12

                        Text {
                            text: root.loginFailed ? "" : ""
                            font.family: root.iconFontFamily
                            font.pixelSize: 16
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
                                font.pixelSize: 16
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
                                    if (userSelect.isOpen || sessionSelect.isOpen) {
                                        userSelect.close()
                                        sessionSelect.close()
                                    }
                                }
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: passwordInput.text.length === 0
                                text: root.capsLockOn ? "Password  [CAPS]" : "Enter password..."
                                font.family: root.fontFamily
                                font.pixelSize: 14
                                color: root.capsLockOn ? root.accentColor : root.mutedColor
                                opacity: passwordInput.activeFocus ? 0.65 : 0.90
                                renderType: Text.NativeRendering
                            }
                        }

                        Item {
                            Layout.preferredWidth: 28
                            Layout.preferredHeight: 28

                            Text {
                                anchors.centerIn: parent
                                text: root.showPassword ? "󰈈" : "󰈉"
                                font.family: root.iconFontFamily
                                font.pixelSize: 18
                                color: eyeArea.containsMouse ? root.brightTextColor : root.mutedColor
                                renderType: Text.QtRendering
                                transformOrigin: Item.Center
                                scale: eyeArea.containsMouse ? 1.12 : 1.0

                                Behavior on scale { NumberAnimation { duration: 135; easing.type: Easing.OutCubic } }
                                Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            }

                            MouseArea {
                                id: eyeArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.showPassword = !root.showPassword
                                    passwordInput.forceActiveFocus()
                                }
                            }
                        }

                        Item {
                            Layout.preferredWidth: 28
                            Layout.preferredHeight: 28

                            Text {
                                anchors.centerIn: parent
                                text: "󰁔"
                                font.family: root.iconFontFamily
                                font.pixelSize: 18
                                color: submitArea.containsMouse ? root.accentColor : (passwordInput.text.length > 0 ? root.brightTextColor : root.mutedColor)
                                renderType: Text.QtRendering
                                transformOrigin: Item.Center
                                scale: submitArea.containsMouse ? 1.14 : 1.0

                                Behavior on scale { NumberAnimation { duration: 135; easing.type: Easing.OutCubic } }
                                Behavior on color { ColorAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            }

                            MouseArea {
                                id: submitArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.submitLogin()
                            }
                        }
                    }
                }

                // Smoothly Animated Inline Status Strip (shown only on auth failure or Caps Lock)
                Item {
                    visible: height > 0
                    clip: true
                    width: parent.width
                    height: (root.loginFailed || root.capsLockOn) ? 32 : 0
                    opacity: (root.loginFailed || root.capsLockOn) ? 1.0 : 0.0

                    Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 20
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.loginFailed ? "Authentication failed. Try again." : "Caps Lock is on"
                        font.family: root.fontFamily
                        font.pixelSize: 12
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
        surfaceColor: root.surfaceColor
        textColor: root.textColor
        accentColor: root.accentColor
        errorColor: root.errorColor
        borderColor: root.borderColor
        fontFamily: root.fontFamily
    }

    function submitLogin() {
        if (!userSelect.currentUserName) return
        sddm.login(userSelect.currentUserName, passwordInput.text, sessionSelect.currentIndex)
    }

    Component.onCompleted: {
        openAnim.start()
        passwordInput.forceActiveFocus()
    }
}
