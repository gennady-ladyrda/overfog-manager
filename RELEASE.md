# Release and installation

The current stable release is
[Overfog Manager v0.2.0](https://github.com/gennady-ladyrda/overfog-manager/releases/tag/v0.2.0).
It includes the responsive LuCI layout and native sing-box `urltest` selection.
The verified device is Beryl AX with OpenWrt 25.12.5 and sing-box 1.14.6.
See [PROJECT_STATE.md](PROJECT_STATE.md) for the tested scenarios and device scope.

The release installer updates Overfog Manager. Install or update sing-box
separately when required. For manager upgrades, keep the existing
`configuration` group to preserve watchdog settings.

## Online installation on the router

Download both assets from the release. As root:

```sh
cd /tmp
RELEASE_URL=https://github.com/gennady-ladyrda/overfog-manager/releases/download/v0.2.0
curl -fL "$RELEASE_URL/overfog-manager-installer.run" -o overfog-manager-installer.run
curl -fL "$RELEASE_URL/overfog-manager-installer.run.sha256" -o overfog-manager-installer.run.sha256
sha256sum -c overfog-manager-installer.run.sha256
sh ./overfog-manager-installer.run --check
```

Review the inventory, then run `sh ./overfog-manager-installer.run` to choose
the groups to install or update. Review the final group plan and confirm it
when prompted by the recovery release candidate. The installer backs up replaced manager files
and preserves the sing-box config, profile files, and active profile. It
prints the backup location. After the update, run `overfogctl doctor` and
remove the downloaded installer and checksum from `/tmp` when done.

## Offline installation

Download the same two assets on another machine and copy them to `/tmp` on the
router. Verify the SHA-256 and use the same check and install commands. The
bundle contains the full manager payload and its own file checksums.

## Publishing

Pushing a version tag matching `v*` triggers GitHub Actions to run tests,
build the installer, and publish the bundle and its SHA-256. Use an annotated
tag with release notes for a candidate such as `v0.1.12-rc.2`; version suffixes
publish as prereleases. Verify the published notes and download both assets to
check that `sha256sum -c` works from their download directory.
