#!/bin/bash
set -euo pipefail

APPIMAGE_PATH="$1"
APP_NAME="$2"
MODE="${3:-normal}"

WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT

mkdir -p "$WORKDIR/squashfs-root"

# MODE is a comma-separated list. Modes: normal, no-desktop, no-icon, tryexec,
# dir-icon, usr-icons, exec-args, actions, special-name, squashfs.
# "squashfs" writes an ELF64 header + real squashfs image (exit 77 if tools missing).
has_mode() { [[ ",$MODE," == *",$1,"* ]]; }

ROOT="$WORKDIR/squashfs-root"
BASE="${APP_NAME,,}"
BASE="${BASE//[^a-z0-9]/-}"
EXEC_LINE="Exec=placeholder"
if has_mode exec-args; then
	EXEC_LINE="Exec=placeholder --no-sandbox --flag=value %U"
fi

if ! has_mode no-desktop; then
	{
		echo "[Desktop Entry]"
		echo "Type=Application"
		echo "Name=$APP_NAME"
		echo "$EXEC_LINE"
		if has_mode tryexec; then echo "TryExec=placeholder"; fi
		echo "Icon=placeholder"
		echo "Categories=Utility;"
		if has_mode actions; then
			echo "Actions=NewWindow;Private;"
			echo
			echo "[Desktop Action NewWindow]"
			echo "Name=New Window"
			echo "Exec=placeholder --new-window"
			echo
			echo "[Desktop Action Private]"
			echo "Name=Private"
			echo "Exec=placeholder --private %f"
		fi
	} >"$ROOT/$BASE.desktop"
fi

if ! has_mode no-icon; then
	if has_mode dir-icon || has_mode usr-icons; then
		if has_mode dir-icon; then
			echo "fake dir icon data" >"$ROOT/.DirIcon"
		fi
		if has_mode usr-icons; then
			for size in 48x48 256x256; do
				mkdir -p "$ROOT/usr/share/icons/hicolor/$size/apps"
				echo "fake png data $size" >"$ROOT/usr/share/icons/hicolor/$size/apps/$BASE.png"
			done
		fi
	else
		echo "fake png data" >"$ROOT/$BASE.png"
	fi
fi

if has_mode squashfs; then
	if ! command -v mksquashfs >/dev/null 2>&1 || ! command -v unsquashfs >/dev/null 2>&1; then
		echo "mksquashfs/unsquashfs not available" >&2
		exit 77
	fi
	mkdir -p "$(dirname "$APPIMAGE_PATH")"
	# ELF64 LE header: e_shoff=64 (0x28), e_ehsize=64 (0x34), e_shentsize=64 (0x3A), e_shnum=0 -> payload at 64
	head -c 64 /dev/zero >"$WORKDIR/elf.hdr"
	printf '\177ELF\002\001\001' | dd of="$WORKDIR/elf.hdr" bs=1 conv=notrunc status=none
	for off in 40 52 58; do
		printf '\100' | dd of="$WORKDIR/elf.hdr" bs=1 seek="$off" conv=notrunc status=none
	done
	mksquashfs "$ROOT" "$WORKDIR/payload.squashfs" -noappend -quiet -no-progress -no-xattrs >/dev/null
	cat "$WORKDIR/elf.hdr" "$WORKDIR/payload.squashfs" >"$APPIMAGE_PATH"
	chmod +x "$APPIMAGE_PATH"
	exit 0
fi

cat >"$WORKDIR/fake_appimage.sh" <<'SCRIPT'
#!/bin/bash
if [ "$1" = "--appimage-extract" ]; then
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    cp -r "$SCRIPT_DIR/squashfs-root" .
    exit 0
fi
echo "Fake AppImage"
SCRIPT

chmod +x "$WORKDIR/fake_appimage.sh"

mkdir -p "$(dirname "$APPIMAGE_PATH")"

cat >"$APPIMAGE_PATH" <<'WRAPPER'
#!/bin/bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMP_EXTRACT="$(mktemp -d)"
trap 'rm -rf "$TEMP_EXTRACT"' EXIT

cd "$TEMP_EXTRACT"
WRAPPER

cat >>"$APPIMAGE_PATH" <<EOF
cat > squashfs-root.tar.gz.b64 <<'ARCHIVE'
$(cd "$WORKDIR" && tar czf - squashfs-root | base64)
ARCHIVE

base64 -d squashfs-root.tar.gz.b64 | tar xzf -

if [ "\$1" = "--appimage-extract" ]; then
    cp -r squashfs-root "\$OLDPWD/"
    exit 0
fi

echo "Fake AppImage"
EOF

chmod +x "$APPIMAGE_PATH"
