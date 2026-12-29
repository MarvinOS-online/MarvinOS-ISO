# Install MarvinOS

This is the step-by-step install path. Screenshots are from a MarvinOS 0.1
installer run. Your disk names, time zone, and user name will differ.

Download and checksum the ISO first: [DOWNLOAD.md](https://github.com/MarvinOS-online/MarvinOS-ISO/blob/main/docs/DOWNLOAD.md).

## Before you start

- Use a machine you can erase, or a spare disk. **Erase disk** deletes the
  selected disk.
- Have the install USB or DVD ready. Leave it inserted until the login screen
  says setup is complete.
- Choose a disk passphrase you can type at every boot. The LUKS passphrase is
  separate from the idea of “just press Enter”.
- If the machine has Secure Boot and an NVIDIA GPU, the MokManager password is
  always `MarvinOS`. Setup clears the screen, shows that password, and waits
  for Enter before the blue enrollment screen. Machines without Secure Boot
  skip this screen and reboot on their own.

## 1. Boot the installer

1. Write the ISO to USB, or attach it as a VM DVD.
2. Boot that media. If the firmware shows a boot menu, pick the USB or DVD.
3. On the MarvinOS boot menu, leave **MarvinOS Installer (amd64)** selected and
   press Enter. The menu waits until you do.
4. To restore a client from a snapshot instead of installing, choose
   **MarvinOS Rescue (amd64)** and press Enter.

The live desktop opens the installer by itself. Rescue opens a window that
asks for the disk passphrase, lists snapshots, and restores the one you pick.
After a restore, reboot into the restored system.

You can also start **MarvinOS Rescue** from the live desktop.

## 2. Welcome

Choose the installer language. **American English** is the usual choice.
Click **Next**.

## 3. License

Open each **Show the license text** entry and read it:

- MarvinOS License (AGPLv3)
- MarvinOS AS-IS Notice
- NVIDIA Driver License Agreement
- CUDA / related texts if they are listed

**Next** stays disabled until you check **I accept the terms and conditions
above.** There is one checkbox for the whole page.

## 4. Location

Pick your region and zone, or click the map. Confirm the language and number
format, then click **Next**.

## 5. Keyboard

Choose the layout that matches the keyboard. For a US keyboard, select
**English (US)** and **Default**. Use the test box, then click **Next**.

## 6. Partitions

The default is:

- **Erase disk**
- **Encrypt system** turned on
- filesystem **btrfs**
- **No swap** as a disk partition (MarvinOS uses compressed RAM swap later)

Select the disk you intend to erase. Type the encryption passphrase in both
boxes. **Next** stays disabled while the two boxes differ. The screenshot
below is that mismatch state.

The installed layout is:

| Mount | What it is |
|---|---|
| EFI system | Small FAT32 boot partition |
| `/boot` | About 1 GiB, not encrypted |
| `/` | Btrfs inside LUKS |

## 7. Users

Fill in:

- your name
- the login name
- the computer name
- the password, twice

Leave the root password blank to disable root login, or set one if you want
it. **Validate password quality** is on by default. Click **Next**.

## 8. Extras

Leave **Full Graphical Desktop** checked for a normal PC.

| Choice | Default | Use it when |
|---|---|---|
| Full Graphical Desktop | on | You want GNOME, Chromium, Flatpak, and Snap |
| Headless | off | The machine should have no desktop. SSH is forced on |
| OpenSSH server (+ fail2ban) | off on desktop | You want to log in over the local network |
| Random-wipe disk before encrypt | on when Encrypt is on | You want the disk overwritten first. This is slow |
| Passwordless sudo | off | Leave this off unless you are in a throwaway lab |

After install, the firewall keeps the Web Console (8444) and peer gateway
(8443) on the local network. SSH stays closed unless you checked OpenSSH or
installed headless. Do not publish those ports on the public internet.

For a headless machine, check **Headless**. The live installer itself stays
graphical until the reboot.

Uncheck **Random-wipe** if you do not want to wait for a full-disk overwrite.
The default follows encryption, so it starts checked when Encrypt is on.

## 9. Summary and install

Read the summary. It should say the disk will be erased and show the EFI,
boot, and LUKS partitions. Click **Install**, then confirm.

When the page says **Installation complete**, leave the install media inserted
and reboot.

## 10. First boot: unlock, then wait

Every boot asks for the disk passphrase.

Do not expect a login screen yet. Setup runs across reboots:

1. **First reboot** installs the NVIDIA driver when the machine has a GPU.
2. **Second reboot** finishes the MarvinOS stack and models.
3. **Third reboot** shows the login screen.

A machine with no NVIDIA GPU usually skips the driver install and still
reboots until setup is complete.

## 11. Secure Boot and MokManager

On a Secure Boot machine with an NVIDIA GPU, the setup log clears and the
screen switches to 80-column text. It shows:

```text
MokManager password: MarvinOS
```

Write that down, then press Enter to reboot. On the blue MokManager screen:

1. **Enroll MOK**
2. **Continue**
3. **Yes**
4. Type `MarvinOS` and press Enter
5. Reboot

The password is case-sensitive. A machine without Secure Boot does not show
this screen. If Secure Boot is on and this screen never appears, the NVIDIA
driver cannot load and setup will not finish as a GPU machine.

## 12. Log in

After the last reboot, unlock the disk again and log in with the user name
and password from the Users page. On GNOME, click your user tile if the
password box is not already showing.

A headless install shows a text console instead of GNOME:

Remove the install USB or DVD only after login is available and setup has
finished.

Firmware updates, if you want them, are a later step when the machine is
online. They are not part of first-boot setup.

To put several MarvinOS machines on one fleet, continue with
[Join a MarvinOS fleet](Join-MarvinOS-Fleet.md).
