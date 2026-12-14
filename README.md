# Appimage Integrator

[![Release](https://img.shields.io/github/v/release/apapamarkou/appimage-integrator?style=for-the-badge)](https://github.com/apapamarkou/appimage-integrator/releases)
[![License](https://img.shields.io/github/license/apapamarkou/appimage-integrator?style=for-the-badge)](LICENSE)
[![Buy Me a Coffee](https://img.shields.io/badge/Buy%20me%20a%20coffee-FFDD00?style=for-the-badge&logo=buy-me-a-coffee&logoColor=black)](https://buymeacoffee.com/andrianos)

Appimage Integrator provides a simple and intuitive way to manage your AppImage applications, similar to how applications are integrated on macOS. With this tool, you can easily add or remove AppImage applications from your system's application menus and launchers.

![Peek 2024-09-15 22-08](https://github.com/user-attachments/assets/b8b1ce47-7f40-450d-bac4-73024ea5ae7c)

## Features

- **Automatic Integration**: Drag and drop an AppImage file into your Applications folder, and it will be automatically integrated into your application menus and launchers with their original application name, icon, desciption and category.
- **Automatic Removal**: Drag out or delete an AppImage file from your Applications folder, and it will automatically disappear from your application menus and launchers.
- **Downloads Monitoring**: Detects AppImages in ~/Downloads and offers one-click integration via notification action.
- **Interactive Notifications**: Run newly integrated apps directly from notifications.

## How It Works

Appimage Integrator runs as a systemd user service that continuously monitors the Applications folder for any changes. When an AppImage is added or removed, the service takes action, ensuring your application menus and launchers are always up-to-date.

No more manual editing of `.desktop` files or searching for icons. Appimage Integrator handles everything for you!

## Installation/Update

   Default installation (user mode with systemd):

   ```bash
   tmp=$(mktemp) && wget -qO "$tmp" https://github.com/apapamarkou/appimage-integrator/releases/latest/download/install && bash "$tmp"; rm -f "$tmp"
   ```

   Optional checksum check (download `install` and `SHA256SUMS` from the same release, then verify):

   ```bash
   base=https://github.com/apapamarkou/appimage-integrator/releases/latest/download
   wget -q "$base/install" "$base/SHA256SUMS"
   sha256sum -c --ignore-missing SHA256SUMS && bash install
   ```

   Custom installation options:

   ```bash
   ./install [-user|-system] [-systemd|-autostart] [--version <tag>]
   ```

- `--version <tag>`: Install that release tag instead of the one stamped in the script (without a stamped tag or `--version`, `main` is used with a warning)

- `-user` (default): Install to `~/.local/share/appimage-integrator`
- `-system`: Install to `/opt/appimage-integrator` (requires sudo)
- `-systemd` (default): Run as systemd user service
- `-autostart`: Run via XDG autostart

## Uninstallation

   ```bash
   tmp=$(mktemp) && wget -qO "$tmp" https://github.com/apapamarkou/appimage-integrator/releases/latest/download/uninstall && bash "$tmp"; rm -f "$tmp"
   ```

   Use `./uninstall --keep-config` to keep your config file.
## Usage

Once installed, Appimage Integrator runs as a systemd user service. Check status with:

```bash
systemctl --user status appimage-integrator.service
```

### Downloads Folder Integration

The service also monitors your `~/Downloads` folder. When an AppImage is downloaded:

1. Once its size stops changing, a confirmation dialog asks whether to integrate it
2. On confirm, the AppImage is moved to the configured Applications (watch) folder and integrated; an existing file of the same name is kept and the new one gets a numeric suffix
3. The dialog uses `zenity`, or `yad` if `zenity` is missing. If neither is installed, a warning is logged and you are notified to move the AppImage to `~/Applications` manually

### Naming, upgrades and extraction

- **App_Id**: derived from the file name by removing the final `.AppImage` (case-insensitive) and replacing characters outside `A-Za-z0-9._-` with `_`.
- **Per-file entries**: each AppImage gets its own `.desktop` file and icon (`<App_Id>-<icon name>`), so different files never overwrite each other. Entries carry an `X-AppImage-Integrator-Source` key with the AppImage path, which cleanup uses to find them.
- **Upgrades**: re-running the installer keeps your existing config file.
- **Non-executing extraction**: with `squashfs-tools` installed, only the `.desktop` file and icons are read with `unsquashfs` without running the AppImage. If that is not possible (no `unsquashfs`, DwarFS/ISO images), it falls back to `--appimage-extract`, which executes the AppImage, and logs a warning.

## Have Fun

Enjoy! If you encounter any issues or have suggestions for improvements, feel free to open an issue or contribute to the project.

## A More "Technical" Description

This project consists of a set of Bash scripts, with the main script serving as an observer that leverages `inotifywait` to monitor changes in the `~/Applications` and `~/Downloads` directories. When a new AppImage file appears in the `~/Applications` folder, the observer triggers the integration script. This script extracts relevant contents from the AppImage, such as the icon and `.desktop` file, copying them to the appropriate locations: icons are moved to `~/.local/share/icons`, and the `.desktop` file is placed in `~/.local/share/applications`.

When an AppImage appears in `~/Downloads`, the observer waits for the download to complete, then shows a notification with an "Integrate" action button that moves the file to Applications and triggers integration.

If an AppImage is removed from the `~/Applications` directory, the observer calls a cleanup script, which deletes the corresponding icon and `.desktop` file.

During installation, the scripts are copied to `~/.local/share/appimage-integrator` (or `/opt/appimage-integrator` for system-wide installation), and a systemd user service is created and enabled. The service starts automatically on login and monitors the Applications folder. The uninstaller detects the installation mode and removes all files accordingly.

All file operations are contained within the user's `$HOME` directory, and no `sudo` privileges are required. The observer runs with single-threaded protection.

Dependencies (`git`, `inotify-tools`, `libnotify`) are automatically detected and can be installed during the installation process for supported distributions (Arch, Debian, Fedora, openSUSE).

## License

This project is licensed under the GNU License.

---

Happy integrating!

<a href="https://buymeacoffee.com/andrianos" target="_blank">
  <img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png"
       alt="Buy Me A Coffee"
       style="height: 60px !important;width: 217px !important;" >
</a>
