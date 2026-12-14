# Configuration System Documentation

## Overview

AppImage Integrator now supports configurable logging and notifications through `appimage-integrator.conf`.

## Configuration File

Location:

- User mode: `~/.local/share/appimage-integrator` (scripts)
- User mode config: `~/.config/appimage-integrator/appimage-integrator.conf`
- System mode: `/etc/appimage-integrator/appimage-integrator.conf`

## Loading

`src/config.sh` provides `load_config`, which `logging.sh` and `notify.sh` call. It reads the config file once per process (guarded by `AI_CONFIG_LOADED`).

Search order (the first file found is used, the others are ignored):

1. `~/.config/appimage-integrator/appimage-integrator.conf`
2. `/etc/appimage-integrator/appimage-integrator.conf`
3. Built-in defaults: `appimage_integrator_root=~/.local/share/appimage-integrator`, `watch_directory=~/Applications`, `log_level=3`, `silent=false`

The file is shell syntax and is sourced, so only you should be able to write to it. `watch_directory` is also where the Downloader moves confirmed AppImages.

## Install and uninstall options

- `./install --version <tag>`: when no local `src` directory exists, clone this tag instead of the tag stamped into the released `install` script. An unstamped `install` without `--version` warns and uses `main`.
- `./uninstall --keep-config`: remove the program but keep the config file. `./install` passes this flag when it replaces an existing installation, and only copies the default config if none exists. Without the flag, `uninstall` removes the config directory.

## Settings

### Log Level (`log_level`)

Controls which log messages are shown:

```bash
log_level=0  # No logs
log_level=1  # Only errors
log_level=2  # Errors and warnings
log_level=3  # All logs (info, warnings, errors, debug)
```

**Default:** `3` (all logs)

### Silent Mode (`silent`)

Controls desktop notifications:

```bash
silent=false  # Show notifications (default)
silent=true   # Hide notifications
```

**Default:** `false` (notifications enabled)

## Implementation

### Notification Helper (`src/notify.sh`)

```bash
notify() {
    local title="$1"
    local message="$2"
    # Respects silent setting from config
}
```

**Features:**

- Reads config file to check `silent` setting
- Only shows notifications when `silent=false`
- Falls back gracefully if notify-send unavailable

### Updated Logging (`src/logging.sh`)

**Features:**

- Reads config file to check `log_level` setting
- Filters logs based on level
- Maintains backward compatibility

## Usage Examples

### Disable Notifications

```bash
# Edit config file
silent=true

# Restart service
systemctl --user restart appimage-integrator.service
```

### Show Only Errors

```bash
# Edit config file
sed -i 's/log_level=.*/log_level=1/' ~/.config/appimage-integrator/appimage-integrator.conf

# Restart service
systemctl --user restart appimage-integrator.service
```

### Disable All Logging

```bash
# Edit config file
sed -i 's/log_level=.*/log_level=0/' ~/.config/appimage-integrator/appimage-integrator.conf

# Restart service
systemctl --user restart appimage-integrator.service
```

## Scripts Updated

1. **appimage-integrator-observer**
   - Sources notify.sh
   - Uses `notify()` instead of `notify-send`

2. **appimage-integrator-extract**
   - Sources notify.sh
   - Uses `notify()` for setup and completion messages

3. **appimage-integrator-cleanup**
   - Sources notify.sh
   - Uses `notify()` for removal messages

4. **logging.sh**
   - Reads log_level from config
   - Filters messages accordingly

## Testing

All 59 tests pass with the new configuration system:

- Config file created in test environment
- Default settings used for tests
- No functionality broken

## Benefits

1. **User Control** - Users can customize behavior
2. **Silent Operation** - Can run without notifications
3. **Reduced Noise** - Can filter log verbosity
4. **Backward Compatible** - Defaults maintain original behavior
5. **Easy Configuration** - Simple text file editing
