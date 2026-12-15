/* MarvinOS finished page: mandatory reboot with 60s countdown (no optional checkbox). */
import io.calamares.core 1.0
import io.calamares.ui 1.0

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root
    anchors.fill: parent

    property int secondsLeft: 60
    property bool rebootStarted: false
    // True when the install used LUKS on a partition (usually root).
    property bool diskEncryptionEnabled: false

    function startReboot() {
        if (root.rebootStarted)
            return
        root.rebootStarted = true
        countdown.stop()
        statusLabel.text = qsTr("Rebooting…")
        config.doRestart(true)
    }

    function refreshEncryptionFlag() {
        // Prefer GlobalStorage partitions[].luksMapperName from the partition module.
        // If we cannot read GS, assume encrypted — MarvinOS defaults to LUKS on.
        root.diskEncryptionEnabled = true
        try {
            var parts = Global.value("partitions")
            if (parts === undefined || parts === null)
                return
            var list = parts
            var foundAny = false
            var foundLuks = false
            for (var i = 0; i < list.length; i++) {
                var p = list[i]
                if (p === undefined || p === null)
                    continue
                foundAny = true
                if (p.luksMapperName !== undefined && p.luksMapperName !== null && String(p.luksMapperName).length > 0)
                    foundLuks = true
            }
            if (foundAny)
                root.diskEncryptionEnabled = foundLuks
        } catch (e) {
            root.diskEncryptionEnabled = true
        }
    }

    // Must stay stopped until onActivate — Calamares may construct this QML
    // when the installer starts; running:true here rebooted the live session ~60s in.
    Timer {
        id: countdown
        interval: 1000
        repeat: true
        running: false
        onTriggered: {
            if (root.secondsLeft <= 1) {
                root.secondsLeft = 0
                root.startReboot()
            } else {
                root.secondsLeft -= 1
            }
        }
    }

    ScrollView {
        anchors.fill: parent
        anchors.margins: 12
        clip: true
        contentWidth: availableWidth

    ColumnLayout {
        width: root.width - 24
        anchors.margins: 12
        spacing: 12

        Label {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            font.pointSize: 18
            font.bold: true
            text: qsTr("Installation complete")
        }

        Label {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            font.pointSize: 11
            text: qsTr("MarvinOS is installed. The computer will reboot into the new system.")
        }

        Frame {
            Layout.fillWidth: true
            Layout.maximumWidth: Math.min(root.width - 48, 640)
            Layout.alignment: Qt.AlignHCenter
            padding: 12

            // Frame children live under contentItem — use parent.width, not availableWidth.
            Label {
                width: parent.width
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
                font.pointSize: 10
                font.bold: true
                text: qsTr("Keep the install DVD/USB inserted through the first setup reboot.\nOffline models/drivers may still be copied from it.\nYou will be told when it is safe to remove (at login).")
            }
        }

        Frame {
            visible: root.diskEncryptionEnabled
            Layout.fillWidth: true
            Layout.maximumWidth: Math.min(root.width - 48, 640)
            Layout.alignment: Qt.AlignHCenter
            padding: 12

            Label {
                width: parent.width
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
                font.pointSize: 10
                text: qsTr("Disk encryption is enabled. Enter your disk encryption passphrase at each boot —\nincluding during initial setup (may reboot more than once). Keep that passphrase until you reach the login screen.")
            }
        }

        Item { Layout.fillHeight: true }

        Label {
            id: statusLabel
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            font.pointSize: 14
            text: root.rebootStarted
                  ? qsTr("Rebooting…")
                  : qsTr("Rebooting in %1 seconds…").arg(root.secondsLeft)
        }

        ProgressBar {
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: Math.min(root.width - 80, 480)
            from: 0
            to: 60
            value: 60 - root.secondsLeft
        }

        Button {
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: 220
            Layout.preferredHeight: 40
            text: qsTr("Reboot now")
            enabled: !root.rebootStarted
            onClicked: root.startReboot()
        }

        Item { Layout.fillHeight: true }

        Label {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            font.pointSize: 9
            opacity: 0.8
            text: qsTr("After reboot: Finish MarvinOS Setup configures NVIDIA/CUDA and the AIFS stack.")
        }
    }
    }

    function onActivate() {
        root.refreshEncryptionFlag()
        root.secondsLeft = 60
        root.rebootStarted = false
        countdown.start()
    }

    function onLeave() {
        // Stop timer only — do not reboot here. onLeave can run when the
        // view is torn down during normal navigation/shutdown of other pages
        // if the QML was constructed early.
        countdown.stop()
    }
}
