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
    property bool syncingProfile: false
    // Last encryption state we applied to the wipe checkbox (so Back→Partitions→
    // Extras re-syncs the *default* when Encrypt changes; user can still override).
    property bool wipeDefaultApplied: false
    property bool lastEncryptionForWipe: true

    // Full Desktop (default) vs Headless are mutually exclusive.
    // Snap / Flatpak / Accessories / Chromium / non-free firmware are always-on
    // for desktop (no checkboxes).
    readonly property var extras: [
        {
            key: "full-desktop",
            title: qsTr("Full Graphical Desktop Install"),
            detail: qsTr("Default profile: GNOME desktop, Snap, Flatpak/Flathub, GNOME Accessories, and Chromium. Non-free firmware is always included."),
            defaultOn: true,
            desktopOnly: false,
            profileExclusive: true
        },
        {
            key: "headless",
            title: qsTr("Headless (no graphical desktop)"),
            detail: qsTr("Installed system has no Wayland/X/GNOME — console and SSH only. Forces OpenSSH + fail2ban. Live installer stays graphical. Flatpak/Snap GUI stacks and Accessories are skipped."),
            defaultOn: false,
            desktopOnly: false,
            profileExclusive: true
        },
        {
            key: "ssh",
            title: qsTr("OpenSSH server (+ fail2ban)"),
            detail: qsTr("Optional on desktop (off by default). Headless always enables SSH + fail2ban."),
            defaultOn: false,
            desktopOnly: false
        },
        {
            key: "luks-wipe",
            title: qsTr("Random-wipe disk before encrypt (SLOW)"),
            detail: qsTr("Security Warning: This operation overwrites the disk with random data before encryption. It can take a considerable amount of time, depending on disk capacity and performance. This process is intended to make previously stored data more difficult to recover. It is destructive and irreversible. Ensure that you have selected the correct disk and backed up any data you need before proceeding. Default: on when Encrypt system is selected on Partitions; off when the volume is not encrypted. You can still check or uncheck this box."),
            // Static fallback only — applyEncryptionWipeDefault() sets the real
            // default from Partitions (LUKS on → wipe on; plain → wipe off).
            defaultOn: false,
            desktopOnly: false
        },
        {
            key: "passwordless-sudo",
            title: qsTr("Passwordless sudo"),
            detail: qsTr("Security Warning: Passwordless sudo is insecure because it allows commands to run with administrator privileges without requiring a password. This option should only be used for testing and is not recommended for everyday use."),
            defaultOn: false,
            desktopOnly: false
        }
    ]

    function rowByKey(key) {
        var i
        for (i = 0; i < listColumn.children.length; i++) {
            var row = listColumn.children[i]
            if (row && row.extraKey === key)
                return row
        }
        return null
    }

    // Encrypt on Partitions → non-empty luksPassphrase and/or partitions with
    // luksMapperName. Do NOT default-true when GS is empty (that left wipe ON
    // after a plain install). Extras always follows Partitions in the sequence.
    function partitionEncryptionEnabled() {
        try {
            var pw = Global.value("luksPassphrase")
            if (pw !== undefined && pw !== null && String(pw).length > 0)
                return true
        } catch (e) {
        }
        try {
            var parts = Global.value("partitions")
            if (parts === undefined || parts === null)
                return false
            for (var i = 0; i < parts.length; i++) {
                var p = parts[i]
                if (p === undefined || p === null)
                    continue
                if (p.luksMapperName !== undefined && p.luksMapperName !== null
                        && String(p.luksMapperName).length > 0)
                    return true
            }
        } catch (e) {
        }
        return false
    }

    function applyEncryptionWipeDefault(force) {
        var wipe = root.rowByKey("luks-wipe")
        if (!wipe)
            return
        var enc = root.partitionEncryptionEnabled()
        if (!force && root.wipeDefaultApplied && enc === root.lastEncryptionForWipe)
            return
        if (wipe.checked !== enc)
            wipe.checked = enc
        root.lastEncryptionForWipe = enc
        root.wipeDefaultApplied = true
        root.syncChoice()
    }

    function onProfileToggled(key, checked) {
        if (root.syncingProfile)
            return
        root.syncingProfile = true
        var otherKey = (key === "headless") ? "full-desktop" : "headless"
        var other = root.rowByKey(otherKey)
        var self = root.rowByKey(key)
        if (checked) {
            if (other && other.checked)
                other.checked = false
        } else {
            // Keep exactly one profile selected
            if (other && !other.checked) {
                if (self)
                    self.checked = true
            }
        }
        root.syncingProfile = false
        root.syncChoice()
    }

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
            // full-desktop is UI-only (absence of headless); do not plant the id
            if (row.extraKey === "full-desktop")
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
        // GS key packagechooser_packagechooserq — MUST stay a non-empty string.
        // Empty packageChoice removes the key; shellprocess ${gs[…]} then fails
        // the install with "variables that are not defined".
        config.packageChoice = ids.length ? ids.join(",") : "full-desktop"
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
                text: qsTr("Install profile and extras")
            }

            Label {
                width: parent.width
                wrapMode: Text.WordWrap
                font.pointSize: 9.5
                text: qsTr("Choose Full Graphical Desktop (default) or Headless. Desktop always includes GNOME, Snap, Flatpak/Flathub, GNOME Accessories, Chromium, and non-free firmware. SSH is optional on desktop; always on for headless.")
            }

            Repeater {
                model: root.extras

                delegate: Item {
                    id: rowRoot
                    width: listColumn.width
                    height: rowInner.implicitHeight + 14

                    property string extraKey: modelData.key
                    property bool desktopOnly: !!modelData.desktopOnly
                    property bool profileExclusive: !!modelData.profileExclusive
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
                        anchors.margins: 7
                        spacing: 10

                        CheckBox {
                            id: box
                            anchors.top: parent.top
                            checked: modelData.defaultOn
                            onCheckedChanged: {
                                if (rowRoot.profileExclusive)
                                    root.onProfileToggled(rowRoot.extraKey, checked)
                                else
                                    root.syncChoice()
                            }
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
                        onClicked: function(mouse) {
                            if (mouse.x < box.width + 20)
                                return
                            if (rowRoot.profileExclusive && box.checked)
                                return // keep one profile always on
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
            var n = 0
            for (var i = 0; i < listColumn.children.length; i++) {
                if (listColumn.children[i] && listColumn.children[i].extraKey)
                    n++
            }
            // 5 rows: full-desktop, headless, ssh, luks-wipe, passwordless-sudo
            if (n >= 5) {
                root.applyEncryptionWipeDefault(false)
                root.syncChoice()
                if (config.packageChoice !== undefined)
                    stop()
            } else {
                root.syncChoice()
            }
        }
    }

    // Calamares view hook — re-apply wipe default when entering Extras (e.g. after
    // Back → change Encrypt on Partitions → Next).
    function onActivate() {
        root.applyEncryptionWipeDefault(true)
    }

    Component.onCompleted: Qt.callLater(function() {
        root.applyEncryptionWipeDefault(false)
        root.syncChoice()
    })
}
