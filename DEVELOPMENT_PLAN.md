# Development plan

## Implemented and verified

- [x] Shared CLI and LuCI operations for profiles, switching, rollback, and
  diagnostics, with serialized state mutations and protected deletion.
- [x] HAPP/Xray VLESS+REALITY TCP import with support for `password` and
  `publicKey`, duplicate-exit filtering, and profile-name collision protection.
- [x] Native grouped import and `urltest` selection, including live Beryl AX
  activation, switch to a single exit, exact rollback, and isolated failover.
- [x] Optional `procd` watchdog with configurable profile order and cooldown,
  plus bounded automatic snapshots after both successful and failed attempts.
- [x] Interactive online/offline installer with checksum validation and
  rollback backups. Verified installation of published rc.1 and rc.2 on
  Beryl AX, including checksum verification and post-install diagnostics.
- [x] Installer detects missing or outdated sing-box, requires version 1.14.6
  or newer for grouped REALITY profiles, and installs the pinned upstream APK
  on the verified `aarch64_cortex-a53` router when the firmware feed is old.
  The installer validates the full config and starts the service before
  updating manager files. Stable `v0.2.2` was control-installed on Beryl AX.
  That router confirmed 1.12.22 fails connectivity while 1.14.6 passes Doctor.

- [x] Verify grouped file upload in authorized LuCI after installing rc.2.

- [x] Verify the responsive layout and Test result on a phone in LuCI.

- [x] Make activation and rollback recover from failed runtime checks and
  handled interruption. Bound health probes and validate a single IPv4.
- [x] Stage LuCI imports privately and require confirmation before installer
  writes. Verified on OpenWrt with synthetic uploads and an Abort run.

## Pending verification

- [ ] Verify an authenticated browser flow with the installed recovery
  release candidate.
- [ ] Verify pasted grouped import in an authorized LuCI
  session on the native-URLTest implementation.
- [ ] Test the published stable installer on additional OpenWrt devices. Record
  dependencies, installed groups, import, native selection, and rollback.
- [ ] Validate an inactive-profile deletion from LuCI on a disposable profile.

- [ ] Verify import, switching, and failover controls on a phone with the
  responsive LuCI layout.

## Possible extensions

- Evaluate Hysteria 2 conversion and test UDP connectivity on the verified
  router before adding it to the importer.
- Evaluate VLESS/XHTTP compatibility separately from VLESS+REALITY TCP.

Keep current results in [PROJECT_STATE.md](PROJECT_STATE.md) and dated router
operations in [DEPLOYMENT_LOG.md](DEPLOYMENT_LOG.md).
