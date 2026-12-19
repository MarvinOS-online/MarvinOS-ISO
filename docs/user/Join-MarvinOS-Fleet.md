# Join a MarvinOS fleet

A fleet is a group of MarvinOS machines that can search each other’s indexed
files. One **thick** machine (full provider, NVIDIA GPU with enough VRAM)
creates the fleet. Other machines **join** it.

Screenshots below are from a three-machine lab:

| Machine | Role | Address in the screenshots |
|---|---|---|
| `p100` | thick provider | `10.9.0.161` |
| `thin` | thin desktop | `10.9.0.128` |
| `headless` | thin, no desktop | `10.9.0.131` |

Your host names and addresses will differ. Finish install and first-boot setup
on every machine first: [Install MarvinOS](Install-MarvinOS.md).

## Before you start

- Every machine must be on the same LAN, and able to reach the thick host on
  port **8443**.
- Wait until login is available. Setup is finished when
  `/var/lib/marvinos/setup-completed` exists.
- On a desktop, log in, then open Terminal.

![Thin desktop login](screenshots/fleet-20261219/vm101_gdm_login.png)

![Thin desktop after login](screenshots/fleet-20261219/vm101_desktop.png)

A headless machine has a console login instead of GNOME:

![Headless console login](screenshots/fleet-20261219/vm102_console_login.png)

Confirm the role on each machine:

```bash
grep '^MARVINOS_MODE=' /etc/marvinos/system.env
```

- `MARVINOS_MODE=full` — this host can create the fleet.
- `MARVINOS_MODE=thin` — this host joins as a thin member.

Invite codes expire. Create the invite, then join within the printed lifetime
(default 10 minutes).

## 1. Create the fleet on the thick host

On the full provider:

```bash
sudo marvinos-peer fleet init --name p100 --host 10.9.0.161
sudo marvinos-peer fleet status
```

Replace the name and `--host` with this machine’s name and LAN address. The
address must be reachable from the other machines.

`fleet init` prints a Fleet ID and then asks you to back up and seal the
cluster root key. Keep a copy of that backup off the machine. Invite and
revoke need the root key unlocked, so leave it unlocked until every member
has joined:

```bash
sudo marvinos-peer fleet root export --to /root/marvinos-fleet-root.key
sudo marvinos-peer fleet root status
```

After the roster is complete, seal it:

```bash
sudo marvinos-peer fleet root seal
```

Unlock it again only when you invite or revoke a member:

```bash
sudo marvinos-peer fleet root unlock --key /root/marvinos-fleet-root.key
```

## 2. Invite each joining machine

Create one invite per machine. Thin desktop or thin headless:

```bash
sudo marvinos-peer fleet invite --name thin --role thin --host 10.9.0.161 --ttl 1800
```

The command prints a one-time code, the provider certificate fingerprint, and
the exact join line to run on the other machine.

![Fleet invite on the thick host](screenshots/fleet-20261219/vm100_fleet_invite.png)

Copy that join line. You will need:

- the thick host URL, for example `https://10.9.0.161:8443`
- the invite code, for example `MVO-WCY8-6H86`
- `--role thin`
- `--fingerprint` followed by the SHA-256 printed by invite

## 3. Join from the thin machines

On the joining machine, paste the line from invite. Example:

```bash
sudo marvinos-peer fleet join https://10.9.0.161:8443 --code MVO-WCY8-6H86 --role thin --fingerprint 095afb5c00016b6c52fe880b89ea47dc82142722bf09de6bfcf314539d917339
```

Use the code and fingerprint from **your** invite. Codes work once.

A headless machine joins the same way, at the console or over SSH.

If join prints `Fleet join refused` about the certificate, the fingerprint
did not match. Run invite again and copy the new fingerprint.

## 4. Confirm the roster

On every machine:

```bash
sudo marvinos-peer fleet status
```

All three members should appear, with the same Fleet ID. The `*` marks the
machine you are on.

Thick host:

![Fleet status on the thick host](screenshots/fleet-20261219/vm100_fleet_status.png)

Thin desktop:

![Fleet status on the thin desktop](screenshots/fleet-20261219/vm101_fleet_status.png)

Headless thin host:

![Fleet status on the headless host](screenshots/fleet-20261219/vm102_fleet_status.png)

## 5. Search files on the other machines

Indexing has to finish on each host first. In MarvinOS Files, wait until the
header says **Index idle**.

1. Open **MarvinOS Files**.
2. Type a search in **Ask your files**.
3. Set the scope menu to **All fleet hosts**.
4. Click **Search**.

![Files search scope menu](screenshots/fleet-20261219/vm101_files_scope.png)

A hit from another machine is labeled with that host name, for example
`[p100]`.

![Fleet search hit from the thick host](screenshots/fleet-20261219/vm101_files_fleet_search.png)

**Open on host** opens the file on the machine that owns it.

Chat uses the same **This machine** / **All fleet hosts** choice. Set Chat to
**All fleet hosts** before Search if you want hits from the rest of the fleet.

## If join fails

`HTTP 403` with **Cluster root key is sealed** means the thick host still has
the root key, but the peer gateway cannot read the fleet files. On the thick
host, check:

```bash
sudo ls -ld /etc/marvinos/fleet /etc/marvinos/fleet/ca.key /etc/marvinos/peers.json
```

The gateway service runs as user `marvinos`. Those paths must be readable by
that user. On the thick host:

```bash
sudo chown root:marvinos /etc/marvinos/fleet /etc/marvinos/fleet/ca.key /etc/marvinos/peers.json
sudo chmod 2770 /etc/marvinos/fleet
sudo chmod 660 /etc/marvinos/fleet/ca.key /etc/marvinos/peers.json
sudo systemctl restart marvinos-peer-gateway.service
sudo marvinos-peer fleet invite --name thin --role thin --host 10.9.0.161
```

Then join again with the new code and fingerprint.

`HTTP 403` with **Invalid or expired invite code** means the code was already
used, timed out, or the gateway could not read `/etc/marvinos/peers.json`.
Create a new invite after the files above are readable.

If fleet search finds only local files, wait for indexing, then run:

```bash
sudo marvinos-peer fleet sync
sudo systemctl restart marvinos-indexer.service
```

On a thin host the indexer rescans on a timer. A restart is the fast way to
pick up a file you just created.
