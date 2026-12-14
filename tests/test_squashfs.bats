#!/usr/bin/env bats
# Extractor tests against real squashfs fixtures. The fixtures start with a
# zero-filled ELF header, so executing them fails: a successful integration
# without the fallback warning proves the AppImage was not executed.

load "$BATS_TEST_DIRNAME/helpers/test_helper.sh"

setup() {
	command -v mksquashfs >/dev/null 2>&1 || skip "mksquashfs not available"
	command -v unsquashfs >/dev/null 2>&1 || skip "unsquashfs not available"
	common_setup
	LIB="$HOME/.local/share/appimage-integrator"
	cp "$BATS_TEST_DIRNAME/../src/appimage-integrator-extract" "$LIB/"
	chmod +x "$LIB/appimage-integrator-extract"
	APPS="$HOME/Applications"
	ICONS="$HOME/.local/share/icons"
	ENTRIES="$HOME/.local/share/applications"
	TREE="$HOME/tree"
	mkdir -p "$TREE"
	unset JOURNAL_STREAM
	WARN_TEXT="$(grep '^EXECUTING_APPIMAGE=' "$BATS_TEST_DIRNAME/../src/messages.en_US")"
	WARN_TEXT="${WARN_TEXT#*=}"
}

teardown() {
	[ -n "${HOME:-}" ] && common_teardown
}

# desktop <name> <icon>: writes <name>.desktop into the tree
desktop() {
	printf '[Desktop Entry]\nType=Application\nName=%s\nExec=app --flag %%U\nIcon=%s\n' "$1" "$2" >"$TREE/$1.desktop"
}

# build <out>: wraps $TREE in an ELF64 header (payload offset 64) + squashfs
build() {
	local out="$1" hdr="$HOME/elf.hdr"
	head -c 64 /dev/zero >"$hdr"
	printf '\177ELF\002\001\001' | dd of="$hdr" bs=1 conv=notrunc status=none
	for off in 40 52 58; do
		printf '\100' | dd of="$hdr" bs=1 seek="$off" conv=notrunc status=none
	done
	mkdir -p "$(dirname "$out")"
	mksquashfs "$TREE" "$HOME/payload.sqfs" -noappend -quiet -no-progress -no-xattrs >/dev/null
	cat "$hdr" "$HOME/payload.sqfs" >"$out"
	chmod +x "$out"
}

run_extract() {
	run timeout 30 appimage-integrator-extract "$1"
}

installed_icon_content() {
	cat "$ICONS"/"$1"-*
}

@test "squashfs: integrates without executing the AppImage" {
	desktop App app
	echo png-top >"$TREE/app.png"
	build "$APPS/App.AppImage"

	run_extract "$APPS/App.AppImage"

	[ "$status" -eq 0 ]
	[[ $output != *"$WARN_TEXT"* ]]
	[ -f "$ENTRIES/App.desktop" ]
	grep -qxF "Exec=$APPS/App.AppImage --flag %U" "$ENTRIES/App.desktop"
	[ "$(installed_icon_content App)" = "png-top" ]
}

@test "squashfs: wildcards extract only metadata, not the whole image" {
	desktop App app
	echo png >"$TREE/app.png"
	echo svg >"$TREE/app2.svg"
	mkdir -p "$TREE/usr/bin" "$TREE/usr/share/applications" "$TREE/usr/share/icons/hicolor/64x64/apps" "$TREE/lib" "$TREE/opt"
	echo bin >"$TREE/usr/bin/app"
	echo nested >"$TREE/usr/share/applications/nested.desktop"
	echo nestedpng >"$TREE/usr/share/nested.png"
	echo lib >"$TREE/lib/other.png"
	echo deep >"$TREE/usr/share/icons/hicolor/64x64/apps/app.png"
	echo notes >"$TREE/README.txt"
	ln -s opt/real.png "$TREE/.DirIcon"
	echo real >"$TREE/opt/real.png"
	build "$APPS/App.AppImage"

	run bash -c 'source "$1/integration.sh"; read_metadata_squashfs "$2" "$3"' _ "$LIB" "$APPS/App.AppImage" "$HOME/out"

	[ "$status" -eq 0 ]
	r="$HOME/out/squashfs-root"
	# '*' does not cross '/': top-level matches only
	[ -f "$r/App.desktop" ]
	[ -f "$r/app.png" ]
	[ -f "$r/app2.svg" ]
	[ -L "$r/.DirIcon" ]
	[ -f "$r/usr/share/icons/hicolor/64x64/apps/app.png" ]
	# the symlinked .DirIcon target is fetched by the second call
	[ -f "$r/opt/real.png" ]
	# everything else stays in the image
	[ ! -e "$r/usr/bin/app" ]
	[ ! -e "$r/usr/share/applications/nested.desktop" ]
	[ ! -e "$r/usr/share/nested.png" ]
	[ ! -e "$r/lib/other.png" ]
	[ ! -e "$r/README.txt" ]
}

@test "squashfs: a non-squashfs payload logs the fallback warning and runs the AppImage" {
	local appimage="$APPS/Fake.AppImage"
	"$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$appimage" "Fake"

	run_extract "$appimage"

	[ "$status" -eq 0 ]
	[[ $output == *"$WARN_TEXT"* ]]
	[ -f "$ENTRIES/Fake.desktop" ]
}

@test "squashfs: unsquashfs failure falls back, and a failed fallback cleans the work directory" {
	desktop App app
	echo png >"$TREE/app.png"
	build "$APPS/Broken.AppImage"
	# keep the header and magic, corrupt the rest of the payload
	head -c 100 "$APPS/Broken.AppImage" >"$HOME/broken"
	mv "$HOME/broken" "$APPS/Broken.AppImage"
	chmod +x "$APPS/Broken.AppImage"

	run_extract "$APPS/Broken.AppImage"

	[ "$status" -eq 1 ]
	[[ $output == *"$WARN_TEXT"* ]]
	[[ $output == *"Failed to extract the AppImage"* ]]
	[ -z "$(ls -A "$HOME/.cache/appimage-integrator")" ]
	[ -z "$(ls -A "$ENTRIES")" ]
}

@test "squashfs: missing desktop file fails, notifies and cleans up" {
	echo png >"$TREE/app.png"
	build "$APPS/NoDesktop.AppImage"

	run_extract "$APPS/NoDesktop.AppImage"

	[ "$status" -eq 1 ]
	[[ $output == *"No .desktop file found in the AppImage"* ]]
	[[ $output != *"$WARN_TEXT"* ]]
	[ -z "$(ls -A "$HOME/.cache/appimage-integrator")" ]
	[ -z "$(ls -A "$ENTRIES")" ]
}

@test "squashfs: missing icon fails, logs and cleans up" {
	desktop App app
	build "$APPS/NoIcon.AppImage"

	run_extract "$APPS/NoIcon.AppImage"

	[ "$status" -eq 1 ]
	[[ $output == *"No icon file found in the AppImage"* ]]
	[ -z "$(ls -A "$HOME/.cache/appimage-integrator")" ]
	[ -z "$(ls -A "$ENTRIES")" ]
	[ -z "$(ls -A "$ICONS")" ]
}

@test "icon order: top-level file named by Icon= wins over other top-level files" {
	desktop App wanted
	echo wanted >"$TREE/wanted.png"
	echo aaa >"$TREE/aaa.png"
	echo dir >"$TREE/dirtarget.png"
	ln -s dirtarget.png "$TREE/.DirIcon"
	build "$APPS/App.AppImage"

	run_extract "$APPS/App.AppImage"

	[ "$status" -eq 0 ]
	[ "$(installed_icon_content App)" = "wanted" ]
	[ -f "$ICONS/App-wanted.png" ]
}

@test "icon order: any top-level png or svg wins over .DirIcon and usr/share/icons" {
	desktop App missing
	echo top >"$TREE/other.png"
	mkdir -p "$TREE/opt" "$TREE/usr/share/icons/hicolor/512x512/apps"
	echo real >"$TREE/opt/real.png"
	ln -s opt/real.png "$TREE/.DirIcon"
	echo big >"$TREE/usr/share/icons/hicolor/512x512/apps/app.png"
	build "$APPS/App.AppImage"

	run_extract "$APPS/App.AppImage"

	[ "$status" -eq 0 ]
	[ "$(installed_icon_content App)" = "top" ]
}

@test "icon order: resolved .DirIcon wins over usr/share/icons" {
	desktop App missing
	mkdir -p "$TREE/opt" "$TREE/usr/share/icons/hicolor/512x512/apps"
	echo real >"$TREE/opt/real.png"
	ln -s opt/real.png "$TREE/.DirIcon"
	echo big >"$TREE/usr/share/icons/hicolor/512x512/apps/app.png"
	build "$APPS/App.AppImage"

	run_extract "$APPS/App.AppImage"

	[ "$status" -eq 0 ]
	[ "$(installed_icon_content App)" = "real" ]
	[ -f "$ICONS/App-real.png" ]
}

@test "icon order: usr/share/icons picks the largest size" {
	desktop App missing
	for s in 48x48 256x256 64x64; do
		mkdir -p "$TREE/usr/share/icons/hicolor/$s/apps"
		echo "size-$s" >"$TREE/usr/share/icons/hicolor/$s/apps/app.png"
	done
	build "$APPS/App.AppImage"

	run_extract "$APPS/App.AppImage"

	[ "$status" -eq 0 ]
	[ "$(installed_icon_content App)" = "size-256x256" ]
}

@test "icon order: usr/share/icons prefers scalable svg" {
	desktop App missing
	mkdir -p "$TREE/usr/share/icons/hicolor/256x256/apps" "$TREE/usr/share/icons/hicolor/scalable/apps"
	echo png256 >"$TREE/usr/share/icons/hicolor/256x256/apps/app.png"
	echo scalable >"$TREE/usr/share/icons/hicolor/scalable/apps/app.svg"
	build "$APPS/App.AppImage"

	run_extract "$APPS/App.AppImage"

	[ "$status" -eq 0 ]
	[ "$(installed_icon_content App)" = "scalable" ]
}

@test "special characters: path with quote, dollar, backslash, pipe, ampersand and spaces" {
	desktop App app
	echo png >"$TREE/app.png"
	local dir="$APPS/we ird"
	local appimage="$dir/a\"b \$x&y|z\\w \`t\`.AppImage"
	build "$appimage"

	run_extract "$appimage"

	[ "$status" -eq 0 ]
	[ -f "$appimage" ]
	local id='a_b__x_y_z_w__t_'
	local entry="$ENTRIES/$id.desktop"
	[ -f "$entry" ]
	local esc="$appimage"
	esc="${esc//\\/\\\\}"
	esc="${esc//\"/\\\"}"
	esc="${esc//\$/\\\$}"
	esc="${esc//\`/\\\`}"
	grep -qxF "Exec=\"$esc\" --flag %U" "$entry"
	grep -qxF "X-AppImage-Integrator-Source=$appimage" "$entry"
	[ -f "$ICONS/$id-app.png" ]
}

@test "special characters: percent signs are doubled and unquoted pipes stay unchanged" {
	desktop App app
	echo png >"$TREE/app.png"
	local appimage="$APPS/p%q&r|s.AppImage"
	build "$appimage"

	run_extract "$appimage"

	[ "$status" -eq 0 ]
	grep -qxF 'Exec='"$APPS"'/p%%q&r|s.AppImage --flag %U' "$ENTRIES/p_q_r_s.desktop"
	grep -qxF "X-AppImage-Integrator-Source=$appimage" "$ENTRIES/p_q_r_s.desktop"
}
