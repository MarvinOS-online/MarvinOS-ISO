/* MarvinOS Extras — checkbox list (ids sync with packagechooser.conf / apply scripts). */
import io.calamares.core 1.0
import io.calamares.ui 1.0

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root
    anchors.fill: parent

    property bool headlessChecked: false

    readonly property var extras: [
        {
            key: "headless",
            title: qsTr("Headless (no graphical desktop)"),
            detail: qsTr("Installed system has no Wayland/X/GNOME — console and SSH only. Forces OpenSSH + fail2ban. Live installer stays graphical."),
            defaultOn: false,
            desktopOnly: false
        },
        {
            key: "ssh",
            title: qsTr("OpenSSH server (+ fail2ban)"),
            detail: qsTr("Optional on desktop (off by default). Headless always enables SSH + fail2ban."),
            defaultOn: false,
            desktopOnly: false
        },
        {
            key: "gnome-accessories",
            title: qsTr("GNOME Accessories"),
            detail: qsTr("Characters, Clocks, Calendar, Weather, Contacts, Connections, Snapshot, Font Viewer, Simple Scan, Backgrounds. Desktop installs only."),
            defaultOn: false,
            desktopOnly: true
        },
        {
            key: "luks-wipe",
            title: qsTr("Random-wipe disk before encrypt (SLOW)"),
            detail: qsTr("Overwrites the disk with random data before LUKS. Very slow — skip for a normal install (encryption still applies on Partitions)."),
            defaultOn: false,
            desktopOnly: false
        },
        {
            key: "nonfree-firmware",
            title: qsTr("Non-free firmware"),
            detail: qsTr("Wi-Fi/GPU/sound firmware + microcode. NVIDIA drivers still come from marvinos-setup."),
            defaultOn: true,
            desktopOnly: false
        },
        {
            key: "flathub",
            title: qsTr("Flathub (Flatpak)"),
            detail: qsTr("Enable Flatpak + Flathub store remote (apps need network later). Ignored when Headless is checked."),
            defaultOn: true,
            desktopOnly: true
        },
        {
            key: "snap",
            title: qsTr("Snap"),
            detail: qsTr("Enable snapd (Snap Store needs network later). Ignored when Headless is checked."),
            defaultOn: true,
            desktopOnly: true
        },
        {
            key: "passwordless-sudo",
            title: qsTr("Passwordless sudo"),
            detail: qsTr("Allow your user to run sudo without a password (less safe on shared machines)."),
            defaultOn: false,
            desktopOnly: false
        }
    ]

    function syncChoice() {
        var ids = []
        var hl = false
        var i
        var found = 0
        for (i = 0; i < listColumn.children.length; i++) {
            var row = listColumn.children[i]
            if (row && row.extraKey === "headless" && row.checked)
                hl = true
        }
        root.headlessChecked = hl
        for (i = 0; i < listColumn.children.length; i++) {
            row = listColumn.children[i]
            if (!row || !row.extraKey)
                continue
            found += 1
            if (hl && row.desktopOnly)
                continue
            if (row.checked)
                ids.push(row.extraKey)
        }
        // Do not wipe packagechooserq.conf defaults before Repeater rows exist —
        // an early empty sync clears GlobalStorage and Calamares then silently
        // skips every shellprocess that expands ${gs[packagechooser_…]}.
        if (found === 0)
            return
        if (hl && ids.indexOf("ssh") < 0)
            ids.push("ssh")
        // GS key packagechooser_packagechooserq — planted to sticky files by
        // shellprocess@marvinos-plant-extras-ids before the always-run apply jobs.
        config.packageChoice = ids.join(",")
    }

    ScrollView {
        id: scroller
        anchors.fill: parent
        anchors.margins: 12
        clip: true
        contentWidth: availableWidth

        Column {
            id: listColumn
            width: scroller.availableWidth
            spacing: 7
            bottomPadding: 8

            Label {
                width: parent.width
                wrapMode: Text.WordWrap
                font.pointSize: 13
                font.bold: true
                text: qsTr("Optional extras")
            }

            Label {
                width: parent.width
                wrapMode: Text.WordWrap
                font.pointSize: 9.5
                text: qsTr("Choose install profile and extras. Headless skips GNOME on the installed system. SSH (+ fail2ban) is optional on desktop and always on for headless.")
            }

            Repeater {
                model: root.extras

                delegate: Item {
                    id: rowRoot
                    width: listColumn.width
                    height: rowInner.implicitHeight + 14

                    property string extraKey: modelData.key
                    property bool desktopOnly: !!modelData.desktopOnly
                    property alias checked: box.checked
                    property bool dimmed: root.headlessChecked && desktopOnly

                    opacity: dimmed ? 0.45 : 1.0

                    Rectangle {
                        anchors.fill: parent
                        radius: 6
                        color: box.checked && !dimmed ? "#EAF2FB" : "#FFFFFF"
                        border.color: box.checked && !dimmed ? "#4A90D9" : "#C8C8C8"
                        border.width: 1
                    }

                    Row {
                        id: rowInner
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 7
                        spacing: 10

                        CheckBox {
                            id: box
                            anchors.top: parent.top
                            enabled: !rowRoot.dimmed
                            checked: modelData.defaultOn
                            onCheckedChanged: root.syncChoice()
                        }

                        Column {
                            width: parent.width - box.width - parent.spacing
                            spacing: 2

                            Label {
                                width: parent.width
                                wrapMode: Text.WordWrap
                                font.pointSize: 10.5
                                font.bold: true
                                text: modelData.title
                            }
                            Label {
                                width: parent.width
                                wrapMode: Text.WordWrap
                                font.pointSize: 8.5
                                text: modelData.detail
                            }
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton
                        enabled: !rowRoot.dimmed
                        onClicked: function(mouse) {
                            if (mouse.x < box.width + 20)
                                return
                            box.toggle()
                        }
                    }
                }
            }

            Label {
                width: parent.width
                wrapMode: Text.WordWrap
                font.pointSize: 9
                opacity: 0.75
                text: qsTr("After reboot, Finish MarvinOS Setup (or sudo marvinos-setup) configures NVIDIA/CUDA and the AIFS stack. Headless systems run setup on the console before multi-user login.")
            }
        }
    }

    Timer {
        interval: 300
        running: true
        repeat: true
        onTriggered: {
            root.syncChoice()
            // Stop once checkbox rows exist and choice is non-empty
            var n = 0
            for (var i = 0; i < listColumn.children.length; i++) {
                if (listColumn.children[i] && listColumn.children[i].extraKey)
                    n++
            }
            if (n >= 5 && config.packageChoice && config.packageChoice.length > 0)
                stop()
        }
    }

    Component.onCompleted: Qt.callLater(syncChoice)
}
