/* MarvinOS Extras — simple checkbox list (defaults: all on except passwordless sudo). */
import io.calamares.core 1.0
import io.calamares.ui 1.0

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: root
    anchors.fill: parent

    readonly property int contentWidth: Math.max(width - 32, 640)

    // Keep ids in sync with /usr/sbin/marvinos-apply-extras and wipe script.
    // defaultOn: firmware/flathub/snap on; wipe and passwordless-sudo off
    // (2 TiB random wipe would take many hours and hang e2e/installs).
    readonly property var extras: [
        {
            key: "luks-wipe",
            title: qsTr("Random-wipe disk before encrypt (SLOW)"),
            detail: qsTr("Overwrites the disk with random data before LUKS. Very slow — skip for a normal install (encryption still applies on Partitions)."),
            defaultOn: false
        },
        {
            key: "nonfree-firmware",
            title: qsTr("Non-free firmware"),
            detail: qsTr("Wi-Fi/GPU/sound firmware + microcode. NVIDIA drivers still come from marvinos-setup."),
            defaultOn: true
        },
        {
            key: "flathub",
            title: qsTr("Flathub (Flatpak)"),
            detail: qsTr("Enable Flatpak + Flathub store remote (apps need network later)."),
            defaultOn: true
        },
        {
            key: "snap",
            title: qsTr("Snap"),
            detail: qsTr("Enable snapd (Snap Store needs network later)."),
            defaultOn: true
        },
        {
            key: "passwordless-sudo",
            title: qsTr("Passwordless sudo"),
            detail: qsTr("Allow your user to run sudo without a password (less safe on shared machines)."),
            defaultOn: false
        }
    ]

    function syncChoice() {
        var ids = []
        for (var i = 0; i < listColumn.children.length; i++) {
            var row = listColumn.children[i]
            if (row && row.extraKey && row.checked)
                ids.push(row.extraKey)
        }
        config.packageChoice = ids.join(",")
    }

    ScrollView {
        id: scroller
        anchors.fill: parent
        anchors.margins: 16
        clip: true
        contentWidth: availableWidth

        Column {
            id: listColumn
            width: scroller.availableWidth
            spacing: 10

            Label {
                width: parent.width
                wrapMode: Text.WordWrap
                font.pointSize: 14
                font.bold: true
                text: qsTr("Optional extras")
            }

            Label {
                width: parent.width
                wrapMode: Text.WordWrap
                font.pointSize: 10
                text: qsTr("Check the options you want. Defaults already select a typical full install; only Passwordless sudo starts unchecked.")
            }

            Repeater {
                model: root.extras

                delegate: Item {
                    id: rowRoot
                    width: listColumn.width
                    height: rowInner.implicitHeight + 20

                    property string extraKey: modelData.key
                    property alias checked: box.checked

                    Rectangle {
                        anchors.fill: parent
                        radius: 6
                        color: box.checked ? "#EAF2FB" : "#FFFFFF"
                        border.color: box.checked ? "#4A90D9" : "#C8C8C8"
                        border.width: 1
                    }

                    Row {
                        id: rowInner
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 10
                        spacing: 12

                        CheckBox {
                            id: box
                            anchors.top: parent.top
                            checked: modelData.defaultOn
                            onCheckedChanged: root.syncChoice()
                        }

                        Column {
                            width: parent.width - box.width - parent.spacing
                            spacing: 4

                            Label {
                                width: parent.width
                                wrapMode: Text.WordWrap
                                font.pointSize: 11
                                font.bold: true
                                text: modelData.title
                            }
                            Label {
                                width: parent.width
                                wrapMode: Text.WordWrap
                                font.pointSize: 9
                                text: modelData.detail
                            }
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton
                        onClicked: function(mouse) {
                            // Don't steal clicks from the checkbox indicator itself.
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
                text: qsTr("After reboot, Finish MarvinOS Setup (or sudo marvinos-setup) configures NVIDIA/CUDA and the AIFS stack.")
            }
        }
    }

    Component.onCompleted: Qt.callLater(syncChoice)
}
