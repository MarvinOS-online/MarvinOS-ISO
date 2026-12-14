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
                    onTextChanged: config.setUserPassword(text)
                }
                TextField {
                    id: pw2
                    Layout.fillWidth: true
                    placeholderText: qsTr("Repeat password")
                    text: config.userPasswordSecondary
                    echoMode: root.showPasswords ? TextInput.Normal : TextInput.Password
                    passwordMaskDelay: 300
                    inputMethodHints: Qt.ImhNoAutoUppercase
                    onTextChanged: {
                        if (pw1.text === text) {
                            config.setUserPasswordSecondary(text)
                            pwMismatch.visible = false
                        } else {
                            pwMismatch.visible = true
                        }
                    }
                }
            }
            Label {
                id: pwMismatch
                visible: false
                Layout.fillWidth: true
                color: "#8B1A1A"
                text: qsTr("The passwords do not match.")
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                font.pointSize: 8
                color: "#6D6D6D"
                text: qsTr("Enter the same password twice, so that it can be checked for typing errors.")
            }

            CheckBox {
                id: reuseRoot
                visible: config.writeRootPassword
                text: qsTr("Reuse user password as root password")
                checked: config.reuseUserPasswordForRoot
                onCheckedChanged: config.setReuseUserPasswordForRoot(checked)
            }

            ColumnLayout {
                visible: config.writeRootPassword && !reuseRoot.checked
                Layout.fillWidth: true
                spacing: 8
                Label { text: qsTr("Choose a root password.") }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    TextField {
                        id: rpw1
                        Layout.fillWidth: true
                        placeholderText: qsTr("Root password")
                        text: config.rootPassword
                        echoMode: root.showPasswords ? TextInput.Normal : TextInput.Password
                        onTextChanged: config.setRootPassword(text)
                    }
                    TextField {
                        id: rpw2
                        Layout.fillWidth: true
                        placeholderText: qsTr("Repeat root password")
                        text: config.rootPasswordSecondary
                        echoMode: root.showPasswords ? TextInput.Normal : TextInput.Password
                        onTextChanged: {
                            if (rpw1.text === text)
                                config.setRootPasswordSecondary(text)
                        }
                    }
                }
            }

            CheckBox {
                text: qsTr("Log in automatically without asking for the password")
                checked: config.doAutoLogin
                onCheckedChanged: config.setAutoLogin(checked)
            }

            CheckBox {
                visible: config.permitWeakPasswords
                text: qsTr("Validate password quality")
                checked: config.requireStrongPasswords
                onCheckedChanged: config.setRequireStrongPasswords(checked)
            }

            Item { Layout.preferredHeight: 16 }
        }
    }
}
