#!/usr/bin/env bats

load "$BATS_TEST_DIRNAME/helpers/test_helper.sh"

setup() {
	common_setup
	mkdir -p "$HOME/Downloads"
	cp "$BATS_TEST_DIRNAME/../src/appimage-integrator-downloaded" "$HOME/.local/share/appimage-integrator/"
	chmod +x "$HOME/.local/share/appimage-integrator/appimage-integrator-downloaded"
}

teardown() {
	common_teardown
}

@test "wait_for_file_copy exits cleanly when file disappears before stability check" {
	local appimage="$HOME/Downloads/TestApp.AppImage"
	touch "$appimage"

	# Delete the file after 1 second while the script is polling
	( sleep 1; rm -f "$appimage" ) &

	run appimage-integrator-downloaded "$appimage"

	[ "$status" -eq 0 ]
}

@test "wait_for_file_copy exits cleanly when file never exists" {
	run appimage-integrator-downloaded "$HOME/Downloads/Ghost.AppImage"

	[ "$status" -eq 0 ]
}

@test "wait_for_file_copy completes and notifies when file is stable" {
	local appimage="$HOME/Downloads/StableApp.AppImage"
	# Write a file with stable size from the start
	dd if=/dev/zero bs=1024 count=10 2>/dev/null > "$appimage"

	run appimage-integrator-downloaded "$appimage"

	[ "$status" -eq 0 ]
}

make_dialog_stub() {
	local tool="$1" rc="$2"
	printf '#!/bin/bash\nprintf "%%s\\n" "$@" >"$HOME/%s.args"\nexit %s\n' "$tool" "$rc" \
		>"$HOME/.local/share/appimage-integrator/$tool"
	chmod +x "$HOME/.local/share/appimage-integrator/$tool"
}

make_notify_stub() {
	printf '#!/bin/bash\nprintf "%%s\\n" "$*" >>"$HOME/notify.log"\nexit 0\n' \
		>"$HOME/.local/share/appimage-integrator/notify-send"
	chmod +x "$HOME/.local/share/appimage-integrator/notify-send"
}

make_appimage() {
	local f="$HOME/Downloads/$1"
	dd if=/dev/zero bs=1024 count=10 2>/dev/null >"$f"
	printf '%s' "$f"
}

make_minbin() {
	MINBIN="$HOME/minbin"
	mkdir -p "$MINBIN"
	local t
	for t in dirname stat sleep mkdir mv; do
		ln -s "$(command -v "$t")" "$MINBIN/$t"
	done
}

@test "confirm moves the file into watch_directory" {
	make_dialog_stub zenity 0
	local f
	f=$(make_appimage "Confirm.AppImage")

	run appimage-integrator-downloaded "$f"

	[ "$status" -eq 0 ]
	[ -f "$HOME/Applications/Confirm.AppImage" ]
	[ ! -e "$f" ]
}

@test "cancel leaves the file in place" {
	make_dialog_stub zenity 1
	local f
	f=$(make_appimage "Cancel.AppImage")

	run appimage-integrator-downloaded "$f"

	[ "$status" -eq 0 ]
	[ -f "$f" ]
	[ ! -e "$HOME/Applications/Cancel.AppImage" ]
}

@test "yad is used when zenity is missing" {
	rm -f "$HOME/.local/share/appimage-integrator/zenity"
	make_dialog_stub yad 0
	local f
	f=$(make_appimage "Yad.AppImage")
	make_minbin
	ln -s "$HOME/.local/share/appimage-integrator/yad" "$MINBIN/yad"

	run /usr/bin/env PATH="$MINBIN" "$HOME/.local/share/appimage-integrator/appimage-integrator-downloaded" "$f"

	[ "$status" -eq 0 ]
	[ -f "$HOME/yad.args" ]
	[ -f "$HOME/Applications/Yad.AppImage" ]
}

@test "no dialog tool logs, notifies and keeps the file" {
	make_notify_stub
	local f
	f=$(make_appimage "NoDialog.AppImage")
	make_minbin
	ln -s "$HOME/.local/share/appimage-integrator/notify-send" "$MINBIN/notify-send"

	run /usr/bin/env PATH="$MINBIN" "$HOME/.local/share/appimage-integrator/appimage-integrator-downloaded" "$f"
	sleep 0.5

	[ "$status" -eq 0 ]
	[[ "$output" == *"Neither zenity nor yad"* ]]
	grep -q "Install zenity or yad" "$HOME/notify.log"
	[ -f "$f" ]
	[ ! -e "$HOME/Applications/NoDialog.AppImage" ]
}

@test "custom watch_directory is created and used" {
	make_dialog_stub zenity 0
	sed -i 's|^watch_directory=.*|watch_directory="$HOME/Custom/Apps"|' "$HOME/.config/appimage-integrator/appimage-integrator.conf"
	local f
	f=$(make_appimage "Custom.AppImage")

	run appimage-integrator-downloaded "$f"

	[ "$status" -eq 0 ]
	[ -f "$HOME/Custom/Apps/Custom.AppImage" ]
	[ ! -e "$HOME/Applications/Custom.AppImage" ]
}

@test "name collision keeps existing files and adds a numeric suffix" {
	make_dialog_stub zenity 0
	echo original >"$HOME/Applications/Dup.AppImage"
	echo original >"$HOME/Applications/Dup-1.AppImage"
	local f
	f=$(make_appimage "Dup.AppImage")

	run appimage-integrator-downloaded "$f"

	[ "$status" -eq 0 ]
	[ "$(cat "$HOME/Applications/Dup.AppImage")" = "original" ]
	[ "$(cat "$HOME/Applications/Dup-1.AppImage")" = "original" ]
	[ "$(stat -c%s "$HOME/Applications/Dup-2.AppImage")" -eq 10240 ]
	[ ! -e "$f" ]
}

@test "markup characters in the name are escaped in the dialog text" {
	make_dialog_stub zenity 1
	local f
	f=$(make_appimage 'A&B<i>.AppImage')

	run appimage-integrator-downloaded "$f"

	[ "$status" -eq 0 ]
	grep -qxF -- '--text=Integrate A&amp;B&lt;i&gt;?' "$HOME/zenity.args"
}

@test "failing mv logs, notifies and exits 1" {
	make_dialog_stub zenity 0
	make_notify_stub
	printf '#!/bin/bash\nexit 1\n' >"$HOME/.local/share/appimage-integrator/mv"
	chmod +x "$HOME/.local/share/appimage-integrator/mv"
	local f
	f=$(make_appimage "Fail.AppImage")

	run appimage-integrator-downloaded "$f"
	sleep 0.5

	[ "$status" -eq 1 ]
	[[ "$output" == *"Failed to move"* ]]
	grep -q "Failed to move Fail" "$HOME/notify.log"
	[ -f "$f" ]
}
