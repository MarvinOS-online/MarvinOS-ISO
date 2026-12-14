/* MarvinOS install slideshow (shown while Calamares copies the system). */
import QtQuick 2.0;
import calamares.slideshow 1.0;

Presentation
{
    id: presentation

    Timer {
        interval: 20000
        repeat: true
        onTriggered: presentation.goToNextSlide()
    }

    Slide {
        Image {
            id: background1
            source: "slide1.png"
            width: 467; height: 280
            fillMode: Image.PreserveAspectFit
            anchors.centerIn: parent
        }
        Text {
            anchors.horizontalCenter: background1.horizontalCenter
            anchors.top: background1.bottom
            text: qsTr("Installing MarvinOS.<br/>"+
                  "Defaults: LUKS on / (plain /boot), Btrfs, AIFS preinstalled.")
            wrapMode: Text.WordWrap
            width: Math.min(parent.width - 48, 560)
            horizontalAlignment: Text.Center
        }
    }

    Slide {
        Text {
            anchors.centerIn: parent
            text: qsTr("<b>Keep the install media inserted</b><br/><br/>"+
                  "Leave the DVD/USB in through the first setup reboot.<br/>"+
                  "Offline models and drivers may still be copied from it.<br/>"+
                  "You will be told when it is safe to remove (at login).<br/><br/>"+
                  "Setup then runs unattended (driver → models → login).<br/>"+
                  "Repair later: <b>Finish MarvinOS Setup</b> or <code>sudo marvinos-setup</code>")
            wrapMode: Text.WordWrap
            width: Math.min(parent.width - 48, 560)
            horizontalAlignment: Text.AlignHCenter
        }
    }

    Slide {
        Text {
            anchors.centerIn: parent
            text: qsTr("<b>NVIDIA / CUDA warning</b><br/><br/>"+
                  "<code>marvinos-setup</code> may install or replace the NVIDIA driver<br/>"+
                  "for your GPU, then ask for a reboot.<br/><br/>"+
                  "It snapshots the previous driver first.<br/>"+
                  "<code>sudo marvinos-restore-nvidia-driver</code> can put it back.<br/><br/>"+
                  "Full / provider mode wants ≥12 GiB NVIDIA VRAM.")
            wrapMode: Text.WordWrap
            width: Math.min(parent.width - 48, 560)
            horizontalAlignment: Text.AlignHCenter
        }
    }

    Slide {
        Text {
            anchors.centerIn: parent
            text: qsTr("<b>Disk encryption</b><br/><br/>"+
                  "Defaults: LUKS on root + Btrfs; /boot stays unencrypted.<br/><br/>"+
                  "Optional full-disk random wipe is on Extras<br/>"+
                  "(off by default — leave unchecked for a normal install).")
            wrapMode: Text.WordWrap
            width: Math.min(parent.width - 48, 560)
            horizontalAlignment: Text.AlignHCenter
        }
    }
}
