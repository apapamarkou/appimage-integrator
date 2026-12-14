#!/usr/bin/env bats
load "$BATS_TEST_DIRNAME/helpers/test_helper.sh"

setup() {
	common_setup
	LIB="$HOME/.local/share/appimage-integrator"
	FX="$HOME/fx"
	mkdir -p "$FX"
	unset JOURNAL_STREAM
}

teardown() {
	common_teardown
}

# Runs bash code with integration.sh sourced (no shell state leaks between calls)
ilib() {
	bash -c 'source "$1/integration.sh"; shift; eval "$1"' _ "$LIB" "$1"
}

# poke <file> <offset> <decimal byte>...
poke() {
	local f="$1" off="$2" b
	shift 2
	for b in "$@"; do
		printf "\\$(printf '%03o' "$b")" | dd of="$f" bs=1 seek="$off" conv=notrunc status=none
		off=$((off + 1))
	done
}

mk_elf() { # <file> <class 1|2> <size>
	head -c "$3" /dev/zero >"$1"
	poke "$1" 0 127 69 76 70 "$2" 1 1
}

# ---------- make_app_id (Req 2.1) ----------

@test "make_app_id strips only the final .AppImage, case-insensitively" {
	run ilib 'make_app_id "/a/b/My App-1.2.AppImage"'
	[ "$output" = "My_App-1.2" ]
	run ilib 'make_app_id "/a/b/tool.appimage"'
	[ "$output" = "tool" ]
	run ilib 'make_app_id "/a/b/x.AppImage.AppImage"'
	[ "$output" = "x.AppImage" ]
	run ilib 'make_app_id "/a/b/no-ext"'
	[ "$output" = "no-ext" ]
}

@test "make_app_id replaces unsafe characters with underscore" {
	run ilib 'make_app_id "/a/we|ird&n\$a\"me é.AppImage"'
	[ "$output" = "we_ird_n_a_me___" ]
}

@test "make_app_id gives different ids for different versions" {
	run ilib 'a=$(make_app_id /x/App-1.AppImage); b=$(make_app_id /x/App-2.AppImage); [ "$a" != "$b" ]'
	[ "$status" -eq 0 ]
}

# ---------- elf_squashfs_offset (Req 5.1) ----------

@test "offset: ELF64 computes e_shoff + e_shentsize * e_shnum" {
	mk_elf "$FX/e64" 2 400
	poke "$FX/e64" 40 64 0 0 0 0 0 0 0 # e_shoff=64
	poke "$FX/e64" 58 64 0             # e_shentsize=64
	poke "$FX/e64" 60 2 0              # e_shnum=2
	poke "$FX/e64" 192 104 115 113 115
	run ilib "elf_squashfs_offset '$FX/e64'"
	[ "$status" -eq 0 ]
	[ "$output" = "192" ]
}

@test "offset: ELF32 reads 32-bit header fields" {
	mk_elf "$FX/e32" 1 300
	poke "$FX/e32" 32 52 0 0 0 # e_shoff=52
	poke "$FX/e32" 46 40 0     # e_shentsize=40
	poke "$FX/e32" 48 3 0      # e_shnum=3
	poke "$FX/e32" 172 104 115 113 115
	run ilib "elf_squashfs_offset '$FX/e32'"
	[ "$status" -eq 0 ]
	[ "$output" = "172" ]
}

@test "offset: non-ELF file returns 1" {
	echo "#!/bin/sh" >"$FX/script"
	run ilib "elf_squashfs_offset '$FX/script'"
	[ "$status" -eq 1 ]
	[ -z "$output" ]
}

@test "offset: missing file returns 1" {
	run ilib "elf_squashfs_offset '$FX/nope'"
	[ "$status" -eq 1 ]
}

@test "offset: ELF64 with non-squashfs payload (DwarFS-like) returns 1" {
	mk_elf "$FX/dwarfs" 2 200
	poke "$FX/dwarfs" 40 64
	poke "$FX/dwarfs" 64 68 87 65 82 70 83 # DWARFS
	run ilib "elf_squashfs_offset '$FX/dwarfs'"
	[ "$status" -eq 1 ]
}

@test "offset: big-endian ELF returns 1" {
	mk_elf "$FX/be" 2 200
	poke "$FX/be" 5 2
	poke "$FX/be" 40 64
	poke "$FX/be" 64 104 115 113 115
	run ilib "elf_squashfs_offset '$FX/be'"
	[ "$status" -eq 1 ]
}

@test "offset: offset past end of file returns 1" {
	mk_elf "$FX/short" 2 100
	poke "$FX/short" 40 200 0
	run ilib "elf_squashfs_offset '$FX/short'"
	[ "$status" -eq 1 ]
}

@test "offset and metadata read work on a real squashfs fixture without executing it" {
	run bash "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$FX/real.AppImage" "Real App" squashfs
	[ "$status" -eq 77 ] && skip "mksquashfs/unsquashfs not available"
	[ "$status" -eq 0 ]
	run ilib "elf_squashfs_offset '$FX/real.AppImage'"
	[ "$status" -eq 0 ]
	[ "$output" = "64" ]
	run ilib "read_metadata_squashfs '$FX/real.AppImage' '$FX/out'"
	[ "$status" -eq 0 ]
	[ -f "$FX/out/squashfs-root/real-app.desktop" ]
	[ -f "$FX/out/squashfs-root/real-app.png" ]
}

# ---------- write_desktop_entry (Req 6.1-6.5) ----------

wde() { # <appimage>
	bash -c 'source "$1/integration.sh"; write_desktop_entry "$2" "$3" "$4" "$5"' _ "$LIB" "$FX/src.desktop" "$FX/dst.desktop" "$1" /icons/app.png
}

@test "desktop: keeps args and field codes, sets Icon, TryExec and marker" {
	cat >"$FX/src.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=App
Exec=placeholder --no-sandbox --flag=value %U
TryExec=placeholder
Icon=placeholder
Categories=Utility;
EOF
	run wde "/home/u/Applications/App.AppImage"
	[ "$status" -eq 0 ]
	grep -qxF 'Exec=/home/u/Applications/App.AppImage --no-sandbox --flag=value %U' "$FX/dst.desktop"
	grep -qxF 'TryExec=/home/u/Applications/App.AppImage' "$FX/dst.desktop"
	grep -qxF 'Icon=/icons/app.png' "$FX/dst.desktop"
	grep -qxF 'Categories=Utility;' "$FX/dst.desktop"
	[ "$(grep -c '^X-AppImage-Integrator-Source=' "$FX/dst.desktop")" -eq 1 ]
	grep -qxF 'X-AppImage-Integrator-Source=/home/u/Applications/App.AppImage' "$FX/dst.desktop"
	[ "$(stat -c %a "$FX/dst.desktop")" = "644" ]
}

@test "desktop: rewrites Exec in every group, marker only in Desktop Entry" {
	cat >"$FX/src.desktop" <<'EOF'
[Desktop Entry]
Name=App
Exec=app %F
Icon=app
Actions=New;

[Desktop Action New]
Name=New
Exec=/opt/app/bin/app --new-window
Icon=other
EOF
	run wde "/x/App.AppImage"
	[ "$status" -eq 0 ]
	grep -qxF 'Exec=/x/App.AppImage %F' "$FX/dst.desktop"
	grep -qxF 'Exec=/x/App.AppImage --new-window' "$FX/dst.desktop"
	# Icon in the action group is untouched
	grep -qxF 'Icon=other' "$FX/dst.desktop"
	[ "$(grep -c '^X-AppImage-Integrator-Source=' "$FX/dst.desktop")" -eq 1 ]
	# marker sits before the action group
	run awk '/^\[Desktop Action/{g=1} g && /^X-AppImage/{exit 1}' "$FX/dst.desktop"
	[ "$status" -eq 0 ]
}

@test "desktop: adds Icon when missing, no TryExec added, old marker replaced" {
	cat >"$FX/src.desktop" <<'EOF'
[Desktop Entry]
Name=App
Exec=app
X-AppImage-Integrator-Source=/old/path.AppImage
EOF
	run wde "/x/App.AppImage"
	[ "$status" -eq 0 ]
	grep -qxF 'Icon=/icons/app.png' "$FX/dst.desktop"
	! grep -q '^TryExec=' "$FX/dst.desktop"
	! grep -qF '/old/path.AppImage' "$FX/dst.desktop"
	grep -qxF 'X-AppImage-Integrator-Source=/x/App.AppImage' "$FX/dst.desktop"
}

@test "desktop: quoted original Exec program token is replaced" {
	cat >"$FX/src.desktop" <<'EOF'
[Desktop Entry]
Name=App
Exec="/opt/my app/run" --x %u
Icon=a
EOF
	run wde "/x/App.AppImage"
	grep -qxF 'Exec=/x/App.AppImage --x %u' "$FX/dst.desktop"
}

@test "desktop: path with space is quoted" {
	printf '[Desktop Entry]\nName=A\nExec=a %%U\nIcon=a\n' >"$FX/src.desktop"
	run wde "/x/My App.AppImage"
	grep -qxF 'Exec="/x/My App.AppImage" %U' "$FX/dst.desktop"
	grep -qxF 'X-AppImage-Integrator-Source=/x/My App.AppImage' "$FX/dst.desktop"
}

@test "desktop: path with | and & stays bare and unchanged" {
	printf '[Desktop Entry]\nName=A\nExec=a\nIcon=a\n' >"$FX/src.desktop"
	run wde '/x/a|b&c.AppImage'
	grep -qxF 'Exec=/x/a|b&c.AppImage' "$FX/dst.desktop"
	grep -qxF 'X-AppImage-Integrator-Source=/x/a|b&c.AppImage' "$FX/dst.desktop"
}

@test "desktop: backslash, double quote and dollar are escaped in a quoted token" {
	printf '[Desktop Entry]\nName=A\nExec=a --f\nIcon=a\nTryExec=a\n' >"$FX/src.desktop"
	run wde '/x/a\b"c$d.AppImage'
	[ "$status" -eq 0 ]
	grep -qxF 'Exec="/x/a\\b\"c\$d.AppImage" --f' "$FX/dst.desktop"
	grep -qxF 'TryExec="/x/a\\b\"c\$d.AppImage"' "$FX/dst.desktop"
	# marker holds the raw path
	grep -qxF 'X-AppImage-Integrator-Source=/x/a\b"c$d.AppImage' "$FX/dst.desktop"
}

@test "desktop: all special characters together keep the marker raw and round-trip via find_entries_for" {
	printf '[Desktop Entry]\nName=A\nExec=a\nIcon=a\n' >"$FX/src.desktop"
	local p='/x/sp ace|a&b\c"d$e.AppImage'
	run wde "$p"
	[ "$status" -eq 0 ]
	cp "$FX/dst.desktop" "$HOME/.local/share/applications/special.desktop"
	run bash -c 'source "$1/integration.sh"; find_entries_for "$2"' _ "$LIB" "$p"
	[ "$output" = "$HOME/.local/share/applications/special.desktop" ]
}

@test "desktop: percent in path is doubled" {
	printf '[Desktop Entry]\nName=A\nExec=a\nIcon=a\n' >"$FX/src.desktop"
	run wde '/x/50%off.AppImage'
	grep -qxF 'Exec=/x/50%%off.AppImage' "$FX/dst.desktop"
}

@test "desktop: newline in path is rejected" {
	printf '[Desktop Entry]\nName=A\nExec=a\nIcon=a\n' >"$FX/src.desktop"
	run wde $'/x/a\nb.AppImage'
	[ "$status" -ne 0 ]
	[ ! -e "$FX/dst.desktop" ]
}

# ---------- find_entries_for (Req 3.1, 3.2, 3.4) ----------

@test "find_entries_for matches by marker only" {
	local d="$HOME/.local/share/applications"
	printf '[Desktop Entry]\nExec=/o/other\nX-AppImage-Integrator-Source=/Apps/A.AppImage\n' >"$d/a.desktop"
	printf '[Desktop Entry]\nExec=/Apps/A.AppImage\nX-AppImage-Integrator-Source=/Apps/B.AppImage\n' >"$d/b.desktop"
	run bash -c 'source "$1/integration.sh"; find_entries_for /Apps/A.AppImage' _ "$LIB"
	[ "$output" = "$d/a.desktop" ]
}

@test "find_entries_for matches legacy entry by Exec program token" {
	local d="$HOME/.local/share/applications"
	printf '[Desktop Entry]\nExec=/Apps/A.AppImage --x %%U\n' >"$d/legacy.desktop"
	printf '[Desktop Entry]\nExec="/Apps/My A.AppImage" %%U\n' >"$d/legacy2.desktop"
	run bash -c 'source "$1/integration.sh"; find_entries_for /Apps/A.AppImage; find_entries_for "/Apps/My A.AppImage"' _ "$LIB"
	[ "${lines[0]}" = "$d/legacy.desktop" ]
	[ "${lines[1]}" = "$d/legacy2.desktop" ]
}

@test "find_entries_for does not match by name prefix or glob" {
	local d="$HOME/.local/share/applications"
	printf '[Desktop Entry]\nExec=/Apps/App2.AppImage\n' >"$d/App2.desktop"
	printf '[Desktop Entry]\nExec=/Apps/AppLonger.AppImage\nX-AppImage-Integrator-Source=/Apps/AppLonger.AppImage\n' >"$d/AppLonger.desktop"
	run bash -c 'source "$1/integration.sh"; find_entries_for /Apps/App.AppImage; find_entries_for "/Apps/*"' _ "$LIB"
	[ -z "$output" ]
}

@test "find_entries_for ignores Exec in non-main groups and prints nothing when no match" {
	local d="$HOME/.local/share/applications"
	printf '[Desktop Entry]\nExec=other\n[Desktop Action X]\nExec=/Apps/A.AppImage\n' >"$d/x.desktop"
	run bash -c 'source "$1/integration.sh"; find_entries_for /Apps/A.AppImage' _ "$LIB"
	[ "$status" -eq 0 ]
	[ -z "$output" ]
}

# ---------- pick_icon (Req 4.3) ----------

@test "pick_icon prefers file named by Icon= over other top-level icons" {
	local r="$FX/root"
	mkdir -p "$r"
	echo a >"$r/aaa.png"
	echo b >"$r/app.svg"
	run bash -c 'source "$1/integration.sh"; pick_icon "$2" app' _ "$LIB" "$r"
	[ "$output" = "$r/app.svg" ]
}

@test "pick_icon falls back to any top-level icon before .DirIcon" {
	local r="$FX/root"
	mkdir -p "$r"
	echo a >"$r/zzz.png"
	echo d >"$r/.DirIcon"
	run bash -c 'source "$1/integration.sh"; pick_icon "$2" missing' _ "$LIB" "$r"
	[ "$output" = "$r/zzz.png" ]
}

@test "pick_icon uses resolved .DirIcon before usr/share/icons" {
	local r="$FX/root"
	mkdir -p "$r/usr/share/icons/hicolor/256x256/apps"
	echo big >"$r/usr/share/icons/hicolor/256x256/apps/app.png"
	echo real >"$r/real-icon-file"
	ln -s real-icon-file "$r/.DirIcon"
	run bash -c 'source "$1/integration.sh"; pick_icon "$2" app' _ "$LIB" "$r"
	[ "$output" = "$r/real-icon-file" ]
}

@test "pick_icon refuses a .DirIcon symlink that escapes the root" {
	local r="$FX/root"
	mkdir -p "$r"
	echo secret >"$FX/outside.png"
	ln -s ../outside.png "$r/.DirIcon"
	run bash -c 'source "$1/integration.sh"; pick_icon "$2" app' _ "$LIB" "$r"
	[ "$status" -eq 1 ]
}

@test "pick_icon under usr/share/icons prefers scalable svg, then largest size" {
	local r="$FX/root"
	mkdir -p "$r/usr/share/icons/hicolor/48x48/apps" "$r/usr/share/icons/hicolor/256x256/apps"
	echo a >"$r/usr/share/icons/hicolor/48x48/apps/x.png"
	echo b >"$r/usr/share/icons/hicolor/256x256/apps/x.png"
	run bash -c 'source "$1/integration.sh"; pick_icon "$2" x' _ "$LIB" "$r"
	[ "$output" = "$r/usr/share/icons/hicolor/256x256/apps/x.png" ]
	mkdir -p "$r/usr/share/icons/hicolor/scalable/apps"
	echo c >"$r/usr/share/icons/hicolor/scalable/apps/x.svg"
	run bash -c 'source "$1/integration.sh"; pick_icon "$2" x' _ "$LIB" "$r"
	[ "$output" = "$r/usr/share/icons/hicolor/scalable/apps/x.svg" ]
}

@test "pick_icon returns 1 when there is no icon" {
	mkdir -p "$FX/root"
	run bash -c 'source "$1/integration.sh"; pick_icon "$2" x' _ "$LIB" "$FX/root"
	[ "$status" -eq 1 ]
}

# ---------- Logger (Req 9.1-9.3) ----------

set_conf() { # <log_level>
	cat >"$HOME/.config/appimage-integrator/appimage-integrator.conf" <<EOF
log_level=$1
silent=true
EOF
}

logrun() { # <env assignments...> -- <log args...>
	bash -c 'source "$1/logging.sh"; shift; log "$@"' _ "$LIB" "$@"
}

@test "log: warn and warning are the same severity at log_level=2" {
	set_conf 2
	run logrun warn "w1"
	[ "$output" = "[warning] w1" ]
	run logrun warning "w2"
	[ "$output" = "[warning] w2" ]
	run logrun info "i"
	[ -z "$output" ]
	run logrun err "e"
	[ "$output" = "[err] e" ]
}

@test "log: levels 0 and 1 filter correctly" {
	set_conf 1
	run logrun warn "w"
	[ -z "$output" ]
	run logrun err "e"
	[ "$output" = "[err] e" ]
	set_conf 0
	run logrun err "e"
	[ -z "$output" ]
}

@test "log: JOURNAL_STREAM selects priority prefixes" {
	set_conf 4
	export JOURNAL_STREAM="8:1"
	run logrun err "m"
	[ "$output" = "<3>m" ]
	run logrun warn "m"
	[ "$output" = "<4>m" ]
	run logrun warning "m"
	[ "$output" = "<4>m" ]
	run logrun info "m"
	[ "$output" = "<6>m" ]
	run logrun debug "m"
	[ "$output" = "<7>m" ]
}

@test "log: without JOURNAL_STREAM uses [level] prefix" {
	set_conf 4
	unset JOURNAL_STREAM
	run logrun info "hello"
	[ "$output" = "[info] hello" ]
}

@test "log: does not start systemd-cat when JOURNAL_STREAM is set" {
	set_conf 4
	cat >"$LIB/systemd-cat" <<EOF
#!/bin/bash
touch "$HOME/systemd-cat-called"
EOF
	chmod +x "$LIB/systemd-cat"
	JOURNAL_STREAM="8:1" run logrun err "m"
	[ ! -e "$HOME/systemd-cat-called" ]
}

# ---------- config loaded once (Req 9.1) ----------

@test "load_config sources the config file once per process" {
	cat >"$HOME/.config/appimage-integrator/appimage-integrator.conf" <<EOF
echo x >>"$HOME/count"
log_level=3
silent=true
EOF
	run bash -c 'source "$1/logging.sh"; source "$1/notify.sh"; log info a; log info b; notify t m; load_config' _ "$LIB"
	[ "$status" -eq 0 ]
	[ "$(wc -l <"$HOME/count")" -eq 1 ]
}

@test "load_config keeps the first values on later calls" {
	set_conf 2
	run bash -c 'source "$1/config.sh"; load_config; first=$log_level; echo "log_level=0" >"$HOME/.config/appimage-integrator/appimage-integrator.conf"; load_config; echo "$first $log_level"' _ "$LIB"
	[ "$output" = "2 2" ]
}

@test "load_config applies defaults when no config file exists" {
	rm -f "$HOME/.config/appimage-integrator/appimage-integrator.conf"
	run bash -c 'source "$1/config.sh"; load_config; echo "$log_level $silent $watch_directory"' _ "$LIB"
	[ "$output" = "3 false $HOME/Applications" ]
}

# ---------- Notifier (Req 9.4) ----------

@test "notify runs the action command as an argument vector without eval" {
	cat >"$LIB/notify-send" <<'EOF'
#!/bin/bash
echo action
EOF
	chmod +x "$LIB/notify-send"
	echo 'silent=false' >"$HOME/.config/appimage-integrator/appimage-integrator.conf"
	local marker="$HOME/marker file"
	cd "$HOME"
	run bash -c 'source "$1/notify.sh"; notify T M Open bash -c "printf %s \"\$1\" >\"\$2\"" _ "$2" "$3"; sleep 1' _ "$LIB" '$(touch injected)' "$marker"
	[ "$(cat "$marker")" = '$(touch injected)' ]
	[ ! -e "$HOME/injected" ]
}

# ---------- Translator (Req 8.1-8.3) ----------

mk_msgs() {
	MD="$HOME/msgs"
	mkdir -p "$MD"
	cp "$LIB/messages.sh" "$MD/"
	printf 'HELLO=Hello\nONLY_EN=Only english\n' >"$MD/messages.en_US"
	printf 'HELLO=Ciao\n' >"$MD/messages.it_IT"
}

tr_key() { # <key>
	bash -c 'source "$1/messages.sh"; get_translated "$2"' _ "$MD" "$1"
}

@test "translator: LANG unset uses en_US" {
	mk_msgs
	unset LANG
	run tr_key HELLO
	[ "$status" -eq 0 ]
	[ "$output" = "Hello" ]
}

@test "translator: empty or unknown LANG uses en_US" {
	mk_msgs
	LANG="" run tr_key HELLO
	[ "$output" = "Hello" ]
	LANG="xx_XX.UTF-8" run tr_key HELLO
	[ "$output" = "Hello" ]
}

@test "translator: locale catalog is used and encoding suffix is stripped" {
	mk_msgs
	LANG="it_IT.UTF-8" run tr_key HELLO
	[ "$output" = "Ciao" ]
}

@test "translator: key missing in locale falls back to en_US" {
	mk_msgs
	LANG="it_IT.UTF-8" run tr_key ONLY_EN
	[ "$output" = "Only english" ]
}

@test "translator: unknown key returns the key" {
	mk_msgs
	LANG="it_IT.UTF-8" run tr_key NOPE_KEY
	[ "$status" -eq 0 ]
	[ "$output" = "NOPE_KEY" ]
}

@test "translator: key is matched exactly, not as a prefix or substring" {
	mk_msgs
	run tr_key HELL
	[ "$output" = "HELL" ]
	run tr_key ELLO
	[ "$output" = "ELLO" ]
}
