# Release Notes

## v1.0.3
### Installation
```bash
wget https://github.com/apapamarkou/appimage-integrator/archive/refs/tags/v1.0.3.tar.gz
tar -xzf v1.0.3.tar.gz
cd appimage-integrator-1.0.3
./install
```
Custom options:
```bash
./install [-user|-system] [-systemd|-autostart] [--version <tag>]
```
### Uninstallation
```bash
./uninstall [--keep-config]
```

### New options

- `./install --version <tag>`: clone that release tag when installing without a local `src` directory. Released `install` scripts have their tag stamped in; an unstamped one warns and uses `main`.
- `./uninstall --keep-config`: keep the config file. The installer uses it when upgrading, so your settings survive.

### Behavior changes

- **AppImages are no longer renamed or moved.** The menu entry points at the file as it is, including names with spaces.
- **New naming.** Each AppImage gets `~/.local/share/applications/<App_Id>.desktop` and an icon `~/.local/share/icons/<App_Id>-<icon file name>`. `App_Id` is the file name without the final `.AppImage`, with characters outside `A-Za-z0-9._-` replaced by `_`. Different versions and different apps no longer overwrite each other.
- **Source marker.** Each entry contains `X-AppImage-Integrator-Source=<AppImage path>`. Removal deletes entries by this exact path, never by name prefix. An icon is deleted only if it is under `~/.local/share/icons` and no other entry uses it.
- **No execution for metadata.** With `unsquashfs` (`squashfs-tools`) installed, the desktop file and icon are read without running the AppImage. Otherwise the AppImage is run with `--appimage-extract` and a warning is logged.
- **Exec rewriting.** Only the program token of `Exec=` is replaced. Arguments, field codes, `TryExec` and other groups are kept.
- **Config** is loaded once per process (see `CONFIGURATION.md`). **Logging** uses `<N>` journal priority prefixes under systemd and `warn` equals `warning` (see `LOGGING.md`).
- **Downloads** prompts use `zenity` or `yad`, move into the configured `watch_directory`, and add a numeric suffix instead of overwriting.

### Upgrade note

Entries created by earlier releases have no source marker. They are still found: an entry without a marker matches an AppImage when its `Exec` program is that AppImage's path. Re-integrating the AppImage replaces the old entry (found by path, under a different name) with a new-style one. AppImages that earlier releases renamed (spaces removed) keep their renamed file names, and their entries still match by `Exec`. Your config file is preserved when you run `./install` again.

---

## v1.0.2

### Installation

```bash
wget https://github.com/apapamarkou/appimage-integrator/archive/refs/tags/v1.0.2.tar.gz
tar -xzf v1.0.2.tar.gz
cd appimage-integrator-1.0.2
./install
```

Custom options:

```bash
./install [-user|-system] [-systemd|-autostart]
```

- `-user` (default): Install to `~/.local/share/appimage-integrator`
- `-system`: Install to `/opt/appimage-integrator` (requires sudo)
- `-systemd` (default): Run as systemd user service
- `-autostart`: Run via XDG autostart

### Uninstallation

```bash
./uninstall
```

### Bug Fixes

- **Fix stray `~/tmp` parent directory left in `$HOME` after integration** (#5)
  `appimage-integrator-extract` cleaned up `$HOME/tmp/<appname>/` on exit but
  never removed the parent `$HOME/tmp/` directory, leaving it empty in the
  user's home folder after every run. The `cleanup` trap now also calls
  `rmdir $HOME/tmp` after removing the working directory, which silently no-ops
  if the directory is non-empty (e.g. another instance is running concurrently).

- **Apply `wait_for_file_copy` infinite-loop fix to `appimage-integrator-extract`** (#4)
  The same spinning-loop bug fixed in `appimage-integrator-downloaded` in v1.0.1
  was also present in `appimage-integrator-extract`. The function now returns
  early if the file disappears during polling, and the call site exits cleanly
  instead of proceeding with integration.

### Tests

- Extended `tests/test_extract.bats` cleanup test to assert `$HOME/tmp` parent
  directory is also removed after a successful run.
- Added tests for `wait_for_file_copy` fix in `appimage-integrator-extract`:
  file disappears mid-poll and file never exists.

---

## v1.0.1

### Installation

```bash
wget https://github.com/apapamarkou/appimage-integrator/archive/refs/tags/v1.0.1.tar.gz
tar -xzf v1.0.1.tar.gz
cd appimage-integrator-1.0.1
./install
```

Custom options:

```bash
./install [-user|-system] [-systemd|-autostart]
```

- `-user` (default): Install to `~/.local/share/appimage-integrator`
- `-system`: Install to `/opt/appimage-integrator` (requires sudo)
- `-systemd` (default): Run as systemd user service
- `-autostart`: Run via XDG autostart

### Uninstallation

```bash
./uninstall
```

### Bug Fixes

- **Fix infinite loop in `wait_for_file_copy` when file disappears** (#4)
  The polling loop in `appimage-integrator-downloaded` would spin forever if the
  target file was removed, renamed, or moved while waiting for the download to
  stabilise. Both `stat` variants would silently fail, leaving `current_size`
  empty and the stability counter never reaching its threshold. The function now
  exits immediately when the file is no longer present, and the call site logs a
  warning and exits cleanly instead of proceeding to notify.

- **Fix stray `tmp` folder left in `$HOME` after integration** (#3)
  `appimage-integrator-extract` created a working directory under `$HOME/tmp/`
  but only cleaned it up at the end of the happy path. Any early exit caused by
  `set -euo pipefail` (failed extraction, missing `.desktop` or icon file, etc.)
  left the directory behind. A `trap … EXIT` now guarantees cleanup on every
  exit path.

### Tests

- Added `tests/test_downloaded.bats` covering the `wait_for_file_copy` fix:
  file disappears mid-poll, file never exists, and normal stable-file path.

---

## v1.0.0

Initial stable release.

### Features

- Automatic integration of AppImages dropped into `~/Applications` — extracts
  icon and `.desktop` file and installs them into the correct XDG locations.
- Automatic removal of desktop entries when an AppImage is deleted or moved out
  of `~/Applications`.
- Downloads folder monitoring: detects new AppImages in `~/Downloads`, waits for
  the download to complete, then offers a one-click "Integrate" notification
  action.
- Interactive notifications: launch a newly integrated app directly from the
  integration notification.
- Runs as a systemd user service (or XDG autostart) — starts on login,
  no manual intervention required.
- Supports user-mode install (`~/.local/share/appimage-integrator`) and
  system-wide install (`/opt/appimage-integrator`).
- Automatic dependency detection with guided install for Arch, Debian, Fedora,
  and openSUSE.
- Single-instance protection via `flock` lockfile.
- Configurable log levels and multi-language message support.
