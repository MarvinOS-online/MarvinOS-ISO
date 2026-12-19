---
name: marvinos-no-iso-build
description: >-
  Forbids this agent from triggering any MarvinOS ISO or live-build. Use on
  every MarvinOS task, and whenever a change, rule, or request would otherwise
  start ./build.sh, lb build, live-build, or an ISO rebuild. Allowed work is
  creating Debian packages and installing them on targets for testing or requests.
  If the change is in the setup program, tell the user at the end that the
  installer needs to be tested.
---

# No ISO builds

You are not allowed to trigger an ISO build unless the user asks, or a Debian package rebuild requires a matching ISO rebuild.

You are only allowed to create Debian packages and to install them on targets for testing or requests. When a Debian package rebuild requires an ISO rebuild, you may rebuild the ISO.

When rebuilding the ISO, leave the previous ISO intact. Do not delete the previous stamped ISO from `out/`, Proxmox, or any other store.

Do not run `./build.sh`, `./build.sh iso`, `./build.sh clean`, `lb build`, `lb clean`, or any other live-build / ISO pipeline except when the user asks or a Debian package rebuild requires it. `./build.sh clean` deletes `out/*.iso`; preserve the previous ISO before any clean.

If an ISO rebuild is required, stop and leave that work to the ISO builder. Do not treat a finished host-side edit as an ISO deliverable.

If the change is in the setup program, then the installer needs to be tested. Just tell the user at the end. Do not start the ISO build or the installer test yourself.
