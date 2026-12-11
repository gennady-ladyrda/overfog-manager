# Overfog Manager — Agent instructions

Overfog Manager manages VLESS+REALITY profiles for sing-box on OpenWrt through
`overfogctl` and LuCI. Read [PROJECT_STATE.md](PROJECT_STATE.md) for the latest
verification, [ARCHITECTURE.md](ARCHITECTURE.md) for design constraints, and
[DEVELOPMENT_PLAN.md](DEVELOPMENT_PLAN.md) for pending work.
[DEPLOYMENT_LOG.md](DEPLOYMENT_LOG.md) is chronological history.

## Protect the working router

- Develop locally. Use isolated paths and sanitized fixtures. Check the
  worktree and preserve existing changes.
- Make router changes only when requested. Before deployment or a live test
  that changes state, confirm the current state, preserve a recovery path, and
  verify the result. Prefer atomic file replacement and explicit backups.
- Preserve the current TUN stack, routing, firewall, and rule-set cache.
  `gvisor` is required on the verified router because `system` caused TCP
  failures. Keep Podkop out of the setup.
- Never print or commit provider credentials, UUIDs, REALITY keys, short IDs,
  passwords, session cookies, or raw provider configs. Keep real inputs in
  protected files outside Git. When needed, pass them via private temp files
  or standard input and clean up afterward. Keep secrets out of process
  arguments and diagnostic output.

## Verified router environment

- GL.iNet GL-MT3000 (Beryl AX), OpenWrt 25.12.6, `mediatek/filogic`,
  `aarch64_cortex-a53`, kernel 6.12.94, package manager `apk`.
- sing-box 1.14.6 with gVisor and uTLS. The manager and the sing-box package
  have separate installation paths.
- Uplink `sta1`, LAN `br-lan`. sing-box runs as root through
  `/etc/init.d/sing-box`, with `/etc/sing-box/config.json` and work directory
  `/usr/share/sing-box`. Process detection uses `pgrep -f '/usr/bin/sing-box run'`.
- TUN `tun0` uses auto and strict routing with the `gvisor` stack. Preserve the
  `singbox` fw4 zone on `tun0`, LAN-to-singbox forwarding, and direct-routing
  exceptions. Preserve the persistent rule-set cache at `/etc/sing-box/cache.db`.
- The VPN route targets tag `overfog`. That tag can be a single VLESS exit
  or a sing-box `urltest` group. The live routing rules are authoritative.
- AmneziaWG tools and kernel modules are installed separately by the owner.
  No AmneziaWG interface or LuCI protocol package was present on 2026-12-12.
  Do not assume that AmneziaWG is configured or alter the sing-box routing
  and firewall while troubleshooting it.

## Implementation constraints

- LuCI delegates profile operations and diagnostics to the shared CLI. It
  uses the authenticated admin path and session-token-protected POSTs.
- Import accepts HAPP/Xray JSON and creates one profile per export. One
  VLESS+REALITY TCP exit uses the legacy format. Multiple distinct supported
  exits use a `urltest` group. Keep existing single-exit profiles readable.
- Treat a group and its managed members as one unit. Preserve unrelated
  outbounds. Compare both the group and its members when checking for drift.
- `test` validates a full candidate through `sing-box check` without
  restarting the service. `switch` validates, backs up, installs atomically,
  restarts, and checks runtime and connectivity before updating
  `active-profile`. Restore the prior files and verify recovery on failure.
- Keep group selection inside sing-box. The optional watchdog handles
  failover between whole profiles through the shared CLI and retains one
  automatic recovery snapshot after successful or failed attempts.
- Keep router dependencies minimal and shell code POSIX-compatible. Test jq
  filters on OpenWrt when they depend on optional build features such as regex.
  Python is for repository tests only.

## Verification and release

- Run `python3 -m unittest discover -s tests -v`, `make test-shell`, and
  `git diff --check`. Use documented path overrides and an isolated operation
  lock for shell integration.
- Prefer the GitHub Release installer for user deployments. Verify its
  SHA-256, run `--check`, then preserve existing manager UCI settings during
  upgrades unless the task calls for changing them.
- Update the relevant design, status, and test documentation with substantial
  changes. Record live deployment and verification in `DEPLOYMENT_LOG.md`.
