/* MarvinOS users page (QML) — includes a visible Show passwords toggle.
 * Avoids Kirigami so the live ISO does not need extra KDE QML stacks.
 */
import io.calamares.core 1.0
import io.calamares.ui 1.0

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Page {
    id: root
    width: parent ? parent.width : 800
    height: parent ? parent.height : 600

    property bool showPasswords: false
    readonly property color okBg: "#F0FFF0"
    readonly property color badBg: "#EBCED1"
    readonly property color emptyBg: "#FBFBFB"
    // Calamares Config::PasswordValidity: Valid=0, Weak=1, Invalid=2
    readonly property int pwValid: 0
    readonly property int pwWeak: 1
    readonly property int pwInvalid: 2

    function userPwMismatch() {
        return pw1.text.length > 0 && pw2.text.length > 0 && pw1.text !== pw2.text
    }
    function rootFieldsBlank() {
        return rpw1.text.length === 0 && rpw2.text.length === 0
    }
    function rootPwMismatch() {
        // Only when the user is setting a root password (not leaving blank).
        return !root.rootFieldsBlank()
               && rpw1.text.length > 0 && rpw2.text.length > 0
               && rpw1.text !== rpw2.text
    }
    // Backend (libpwquality score, minLength, …) — not a local length-only guess.
    function userPwBad() {
        return pw1.text.length > 0 && pw2.text.length > 0 && pw1.text === pw2.text
               && config.userPasswordValidity !== root.pwValid
               && (config.requireStrongPasswords || config.userPasswordValidity === root.pwInvalid)
    }
    function rootPwBad() {
        return !root.rootFieldsBlank()
               && rpw1.text.length > 0 && rpw2.text.length > 0
               && rpw1.text === rpw2.text
               && config.rootPasswordValidity !== root.pwValid
               && (config.requireStrongPasswords || config.rootPasswordValidity === root.pwInvalid)
    }
    function refreshUserPwMessages() {
        const mismatch = root.userPwMismatch()
        pwMismatch.visible = mismatch
        // Show Calamares' real reason (e.g. libpwquality "Password is too weak")
        // whenever both fields match and status is not Valid.
        const showQuality = !mismatch && pw1.text.length > 0 && pw2.text.length > 0
                            && config.userPasswordValidity !== root.pwValid
        pwQuality.visible = showQuality
        if (showQuality)
            pwQuality.text = config.userPasswordMessage.length
                ? config.userPasswordMessage
                : qsTr("Password is too weak. Choose a stronger password, or uncheck “Validate password quality” to continue anyway.")
    }
    function refreshRootPwMessages() {
        if (root.rootFieldsBlank()) {
            rootMismatch.visible = false
            rootQuality.visible = false
            return
        }
        const mismatch = root.rootPwMismatch()
        rootMismatch.visible = mismatch
        const showQuality = !mismatch
                            && rpw1.text.length > 0 && rpw2.text.length > 0
                            && config.rootPasswordValidity !== root.pwValid
        rootQuality.visible = showQuality
        if (showQuality)
            rootQuality.text = config.rootPasswordMessage.length
                ? config.rootPasswordMessage
                : qsTr("Root password is too weak. It uses the same rules as the user password.")
    }
    function syncUserSecondary() {
        if (pw1.text === pw2.text)
            config.setUserPasswordSecondary(pw2.text)
        root.refreshUserPwMessages()
    }
    // Sticky for shellprocess@marvinos-root-password (never ${gs[bool]} — Calamares
    // does not expand booleans and aborts with "variables that are not defined").
    function plantRootModeFlag(keep) {
        const path = keep ? "/tmp/marvinos-root-keep.flag"
                          : "/tmp/marvinos-root-disable.flag"
        rootModeFlag.grabToImage(function (result) {
            result.saveToFile(path)
        }, Qt.size(2, 2))
    }
    function syncRootSecondary() {
        // Blank root: reuse-user for isReady only; plant disable sticky so the
        // always-run shellprocess locks root after SetPasswordJob.
        if (root.rootFieldsBlank()) {
            config.setReuseUserPasswordForRoot(true)
            root.plantRootModeFlag(false)
            root.refreshRootPwMessages()
            return
        }
        config.setReuseUserPasswordForRoot(false)
        config.setRootPassword(rpw1.text)
        config.setRootPasswordSecondary(rpw2.text)
        root.plantRootModeFlag(true)
        root.refreshRootPwMessages()
    }

    // 1×1 grab target for plantRootModeFlag (QtQuick; no extra QML modules).
    Item {
        id: rootModeFlag
        width: 2
        height: 2
        visible: false
        Component.onCompleted: root.plantRootModeFlag(root.rootFieldsBlank() ? false : true)
    }

    Connections {
        target: config
        function onUserPasswordStatusChanged() { root.refreshUserPwMessages() }
        function onRootPasswordStatusChanged() { root.refreshRootPwMessages() }
        function onRequireStrongPasswordsChanged() {
            root.refreshUserPwMessages()
            root.refreshRootPwMessages()
        }
    }

    ScrollView {
        anchors.fill: parent
        anchors.margins: 12
        clip: true

        ColumnLayout {
            width: root.width - 40
            spacing: 10

            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                font.pointSize: 12
                font.weight: Font.Medium
                horizontalAlignment: Text.AlignHCenter
                text: qsTr("Pick your user name and credentials to login and perform admin tasks")
            }

            Label { text: qsTr("What is your name?") }
            TextField {
                id: fullName
                Layout.fillWidth: true
                enabled: config.isEditable("fullName")
                placeholderText: qsTr("Your full name")
                text: config.fullName
                onTextChanged: config.setFullName(text)
                background: Rectangle {
                    radius: 4
                    color: fullName.text.length ? root.okBg : root.emptyBg
                    border.color: "#ccc"
                }
            }

            Label { text: qsTr("What name do you want to use to log in?") }
            TextField {
                id: loginName
                Layout.fillWidth: true
                enabled: config.isEditable("loginName")
                placeholderText: qsTr("Login name")
                text: config.loginName
                validator: RegularExpressionValidator { regularExpression: /[a-z_][a-z0-9_-]*[$]?$/ }
                onTextChanged: {
                    if (!acceptableInput) {
                        loginErr.text = qsTr("Only lowercase letters, numbers, underscore and hyphen are allowed.")
                        loginErr.visible = true
                        return
                    }
                    if (text === "root") {
                        loginErr.text = qsTr("root is not allowed as username.")
                        loginErr.visible = true
                        return
                    }
                    loginErr.visible = false
                    config.setLoginName(text)
                }
                background: Rectangle {
                    radius: 4
                    color: !loginName.text.length ? root.emptyBg
                         : (!loginName.acceptableInput || loginName.text === "root") ? root.badBg
                         : root.okBg
                    border.color: "#ccc"
                }
            }
            Label {
                id: loginErr
                visible: false
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                color: "#8B1A1A"
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                font.pointSize: 8
                color: "#6D6D6D"
                text: qsTr("If more than one person will use this computer, you can create multiple accounts after installation.")
            }

            Label { text: qsTr("What is the name of this computer?") }
            TextField {
                id: hostName
                Layout.fillWidth: true
                placeholderText: qsTr("Computer name")
                text: config.hostname
                validator: RegularExpressionValidator { regularExpression: /[a-zA-Z0-9][-a-zA-Z0-9_]+/ }
                onTextChanged: {
                    if (!acceptableInput) {
                        hostErr.text = qsTr("Only letters, numbers, underscore and hyphen are allowed, minimal of two characters.")
                        hostErr.visible = true
                        return
                    }
                    if (text === "localhost") {
                        hostErr.text = qsTr("localhost is not allowed as hostname.")
                        hostErr.visible = true
                        return
                    }
                    hostErr.visible = false
                    config.setHostName(text)
                }
                background: Rectangle {
                    radius: 4
                    color: !hostName.text.length ? root.emptyBg
                         : (!hostName.acceptableInput || hostName.text === "localhost") ? root.badBg
                         : root.okBg
                    border.color: "#ccc"
                }
            }
            Label {
                id: hostErr
                visible: false
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                color: "#8B1A1A"
            }

            Label { text: qsTr("Choose a password to keep your account safe.") }
            CheckBox {
                id: showPw
                text: qsTr("Show passwords")
                checked: root.showPasswords
                onCheckedChanged: root.showPasswords = checked
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                TextField {
                    id: pw1
                    Layout.fillWidth: true
                    placeholderText: qsTr("Password")
                    text: config.userPassword
                    echoMode: root.showPasswords ? TextInput.Normal : TextInput.Password
                    passwordMaskDelay: 300
                    inputMethodHints: Qt.ImhNoAutoUppercase
                    onTextChanged: {
                        config.setUserPassword(text)
                        root.syncUserSecondary()
                    }
                    background: Rectangle {
                        radius: 4
                        color: !pw1.text.length ? root.emptyBg
                             : (root.userPwMismatch() || root.userPwBad()) ? root.badBg
                             : root.okBg
                        border.color: "#ccc"
                    }
                }
                TextField {
                    id: pw2
                    Layout.fillWidth: true
                    placeholderText: qsTr("Repeat password")
                    text: config.userPasswordSecondary
                    echoMode: root.showPasswords ? TextInput.Normal : TextInput.Password
                    passwordMaskDelay: 300
                    inputMethodHints: Qt.ImhNoAutoUppercase
                    onTextChanged: root.syncUserSecondary()
                    background: Rectangle {
                        radius: 4
                        color: !pw2.text.length ? root.emptyBg
                             : root.userPwMismatch() ? root.badBg
                             : root.userPwBad() ? root.badBg
                             : (pw1.text.length && pw1.text === pw2.text) ? root.okBg
                             : root.emptyBg
                        border.color: "#ccc"
                    }
                }
            }
            Label {
                id: pwMismatch
                visible: false
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                color: "#8B1A1A"
                text: qsTr("The passwords do not match.")
            }
            Label {
                id: pwQuality
                visible: false
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                color: "#8B1A1A"
                text: ""
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                font.pointSize: 8
                color: "#6D6D6D"
                text: qsTr("Enter the same password twice, so that it can be checked for typing errors.")
            }

            Label { text: qsTr("Root password (optional)") }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                font.pointSize: 8
                color: "#6D6D6D"
                text: qsTr("Leave both fields blank to disable the root account. If you set a password, it is checked with the same rules as the user password.")
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                TextField {
                    id: rpw1
                    Layout.fillWidth: true
                    placeholderText: qsTr("Root password")
                    // Do not bind config.rootPassword — while blank we set
                    // reuseUserPasswordForRoot(true), and that getter returns the
                    // *user* password (would fill these boxes incorrectly).
                    echoMode: root.showPasswords ? TextInput.Normal : TextInput.Password
                    onTextChanged: root.syncRootSecondary()
                    background: Rectangle {
                        radius: 4
                        color: root.rootFieldsBlank() ? root.emptyBg
                             : (root.rootPwMismatch() || root.rootPwBad()) ? root.badBg
                             : rpw1.text.length ? root.okBg : root.emptyBg
                        border.color: "#ccc"
                    }
                }
                TextField {
                    id: rpw2
                    Layout.fillWidth: true
                    placeholderText: qsTr("Repeat root password")
                    echoMode: root.showPasswords ? TextInput.Normal : TextInput.Password
                    onTextChanged: root.syncRootSecondary()
                    background: Rectangle {
                        radius: 4
                        color: root.rootFieldsBlank() ? root.emptyBg
                             : root.rootPwMismatch() ? root.badBg
                             : root.rootPwBad() ? root.badBg
                             : (rpw1.text.length && rpw1.text === rpw2.text) ? root.okBg
                             : root.emptyBg
                        border.color: "#ccc"
                    }
                }
            }
            Label {
                id: rootMismatch
                visible: false
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                color: "#8B1A1A"
                text: qsTr("The root passwords do not match.")
            }
            Label {
                id: rootQuality
                visible: false
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                color: "#8B1A1A"
                text: ""
            }

            CheckBox {
                text: qsTr("Log in automatically without asking for the password")
                checked: config.doAutoLogin
                onCheckedChanged: config.setAutoLogin(checked)
            }

            CheckBox {
                id: validatePw
                visible: config.permitWeakPasswords
                text: qsTr("Validate password quality")
                checked: config.requireStrongPasswords
                onCheckedChanged: {
                    config.setRequireStrongPasswords(checked)
                    root.syncUserSecondary()
                    root.syncRootSecondary()
                }
            }
            Label {
                visible: validatePw.visible
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                font.pointSize: 8
                color: "#6D6D6D"
                text: qsTr("Checked by default. Uncheck to allow a weak password and continue. When checked, Calamares rejects passwords that fail quality checks (even if they look long enough) — the reason appears above.")
            }

            Item { Layout.preferredHeight: 16 }
        }
    }

    Component.onCompleted: root.syncRootSecondary()
}
