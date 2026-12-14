#!/bin/bash
#
# Shared helpers for the Extractor and the Cleaner.
# Meant to be sourced. Callers provide `log` and `get_translated`.

# Awk helpers shared by write_desktop_entry and find_entries_for.
# split_exec(value) sets TOK (unquoted program token) and REST (remaining text).
# quote_path(path) returns the path as an Exec program token.
_AI_AWK_LIB='
function split_exec(v,   i, n, c, tok) {
	while (substr(v, 1, 1) == " " || substr(v, 1, 1) == "\t") v = substr(v, 2)
	n = length(v)
	tok = ""
	i = 1
	if (substr(v, 1, 1) == "\"") {
		i = 2
		while (i <= n) {
			c = substr(v, i, 1)
			if (c == "\\" && i < n) { tok = tok substr(v, i + 1, 1); i += 2; continue }
			if (c == "\"") { i++; break }
			tok = tok c
			i++
		}
	} else {
		while (i <= n) {
			c = substr(v, i, 1)
			if (c == " " || c == "\t") break
			tok = tok c
			i++
		}
	}
	TOK = tok
	REST = substr(v, i)
}
function quote_path(p,   out, i, c, q, n) {
	q = (p ~ /[ "`$\\]/)
	out = ""
	n = length(p)
	for (i = 1; i <= n; i++) {
		c = substr(p, i, 1)
		if (c == "%") { out = out "%%"; continue }
		if (q && (c == "\"" || c == "`" || c == "$" || c == "\\")) out = out "\\"
		out = out c
	}
	return q ? "\"" out "\"" : out
}
'

# make_app_id <appimage_path>
make_app_id() {
	local LC_ALL=C
	local id
	id="${1##*/}"
	id="${id%.[Aa][Pp][Pp][Ii][Mm][Aa][Gg][Ee]}"
	printf '%s\n' "${id//[^A-Za-z0-9._-]/_}"
}

# _elf_le_value <file> <offset> <size>: prints a little-endian unsigned integer
_elf_le_value() {
	local -a b
	local i val=0
	read -ra b < <(od -An -v -tu1 -j "$2" -N "$3" -- "$1" 2>/dev/null)
	[[ ${#b[@]} -eq $3 ]] || return 1
	for ((i = $3 - 1; i >= 0; i--)); do
		val=$((val * 256 + b[i]))
	done
	((val >= 0)) || return 1
	printf '%s\n' "$val"
}

# elf_squashfs_offset <file>: prints the squashfs offset or returns 1
elf_squashfs_offset() {
	local file="$1"
	local -a h
	local shoff shentsize shnum offset size magic

	[[ -f $file ]] || return 1
	read -ra h < <(od -An -v -tx1 -N 6 -- "$file" 2>/dev/null)
	[[ ${#h[@]} -eq 6 && ${h[0]}${h[1]}${h[2]}${h[3]} == 7f454c46 ]] || return 1
	[[ ${h[5]} == 01 ]] || return 1
	case "${h[4]}" in
	02)
		shoff=$(_elf_le_value "$file" 40 8) || return 1
		shentsize=$(_elf_le_value "$file" 58 2) || return 1
		shnum=$(_elf_le_value "$file" 60 2) || return 1
		;;
	01)
		shoff=$(_elf_le_value "$file" 32 4) || return 1
		shentsize=$(_elf_le_value "$file" 46 2) || return 1
		shnum=$(_elf_le_value "$file" 48 2) || return 1
		;;
	*) return 1 ;;
	esac
	offset=$((shoff + shentsize * shnum))
	size=$(stat -c %s -- "$file") || return 1
	((offset > 0 && offset + 4 <= size)) || return 1
	magic=$(od -An -v -tx1 -j "$offset" -N 4 -- "$file" 2>/dev/null)
	[[ ${magic// /} == 68737173 ]] || return 1
	printf '%s\n' "$offset"
}

# read_metadata_squashfs <file> <dest>: extracts only metadata into <dest>/squashfs-root
read_metadata_squashfs() {
	local file="$1" dest="$2"
	local offset root target
	command -v unsquashfs >/dev/null 2>&1 || return 1
	offset=$(elf_squashfs_offset "$file") || return 1
	root="$dest/squashfs-root"
	mkdir -p -- "$dest" || return 1
	unsquashfs -n -no-xattrs -f -o "$offset" -d "$root" "$file" \
		'*.desktop' '*.png' '*.svg' '.DirIcon' 'usr/share/icons/*' >/dev/null 2>&1 || return 1
	# A symlinked .DirIcon needs its target as well
	if [[ -L $root/.DirIcon ]]; then
		target=$(readlink -- "$root/.DirIcon")
		target="${target#/}"
		target="${target#./}"
		if [[ -n $target && $target != .. && $target != ../* && $target != */../* && ! -e $root/$target ]]; then
			unsquashfs -n -no-xattrs -f -o "$offset" -d "$root" "$file" "$target" >/dev/null 2>&1 || true
		fi
	fi
	return 0
}

# read_metadata_runtime <file> <dest>: executes the AppImage (fallback)
read_metadata_runtime() {
	local file="$1" dest="$2"
	if declare -F log >/dev/null 2>&1 && declare -F get_translated >/dev/null 2>&1; then
		log warning "$(get_translated EXECUTING_APPIMAGE)"
	fi
	mkdir -p -- "$dest" || return 1
	(cd -- "$dest" && "$file" --appimage-extract >/dev/null 2>&1)
}

# _icon_ok <root> <file>: regular file that resolves inside root
_icon_ok() {
	local r
	[[ -f $2 ]] || return 1
	r=$(realpath -e -- "$2" 2>/dev/null) || return 1
	[[ $r == "$1"/* ]]
}

# pick_icon <root> <icon_name>: prints icon path or returns 1
pick_icon() {
	local root name="$2" f ext best="" score best_score=-1 rel base
	root=$(realpath -e -- "$1" 2>/dev/null) || return 1

	# 1. top-level file named by Icon=
	if [[ -n $name && $name != */* ]]; then
		for ext in png svg; do
			f="$root/$name.$ext"
			if _icon_ok "$root" "$f"; then
				printf '%s\n' "$f"
				return 0
			fi
		done
		case "$name" in
		*.png | *.svg)
			if _icon_ok "$root" "$root/$name"; then
				printf '%s\n' "$root/$name"
				return 0
			fi
			;;
		esac
	fi

	# 2. any top-level png or svg
	for f in "$root"/*.png "$root"/*.svg; do
		if _icon_ok "$root" "$f"; then
			printf '%s\n' "$f"
			return 0
		fi
	done

	# 3. resolved .DirIcon
	f=$(realpath -e -- "$root/.DirIcon" 2>/dev/null) || f=""
	if [[ -n $f ]] && _icon_ok "$root" "$f"; then
		printf '%s\n' "$f"
		return 0
	fi

	# 4. best icon under usr/share/icons: matching name, scalable svg, largest size
	[[ -d $root/usr/share/icons ]] || return 1
	while IFS= read -r -d '' f; do
		_icon_ok "$root" "$f" || continue
		rel="${f#"$root"/usr/share/icons/}"
		base="${f##*/}"
		base="${base%.*}"
		score=0
		if [[ /$rel =~ /scalable/ && $f == *.svg ]]; then
			score=1000000
		elif [[ /$rel =~ /([0-9]+)x[0-9]+/ ]]; then
			score=$((10#${BASH_REMATCH[1]}))
		fi
		[[ -n $name && $base == "$name" ]] && score=$((score + 100000000))
		if ((score > best_score)); then
			best_score=$score
			best="$f"
		fi
	done < <(find "$root/usr/share/icons" \( -type f -o -type l \) \( -name '*.png' -o -name '*.svg' \) -print0 2>/dev/null | sort -z)
	[[ -n $best ]] || return 1
	printf '%s\n' "$best"
}

# write_desktop_entry <src> <dst> <appimage> <icon_path>
write_desktop_entry() {
	local src="$1" dst="$2" appimage="$3" icon="$4" tmp
	[[ $appimage != *$'\n'* && $icon != *$'\n'* ]] || return 1
	tmp="$dst.tmp.$$"
	(
		umask 022
		LC_ALL=C APPIMAGE="$appimage" ICON="$icon" \
			SRC_MARK="X-AppImage-Integrator-Source=$appimage" \
			awk "$_AI_AWK_LIB"'
BEGIN {
	app = ENVIRON["APPIMAGE"]; icon = ENVIRON["ICON"]; mark = ENVIRON["SRC_MARK"]
	qapp = quote_path(app)
	grp = ""; pend = ""; seen_icon = 0; de_done = 0
}
function close_de() {
	if (grp == "Desktop Entry" && !de_done) {
		if (!seen_icon) print "Icon=" icon
		print mark
		printf "%s", pend
		pend = ""
		de_done = 1
	}
}
/^\[.*\][ \t]*$/ {
	close_de()
	grp = $0
	sub(/^\[/, "", grp)
	sub(/\][ \t]*$/, "", grp)
	print
	next
}
{
	ide = (grp == "Desktop Entry" && !de_done)
	if (ide) {
		if ($0 ~ /^[ \t]*$/) { pend = pend $0 "\n"; next }
		printf "%s", pend; pend = ""
		if ($0 ~ /^Icon=/) { print "Icon=" icon; seen_icon = 1; next }
		if ($0 ~ /^TryExec=/) { print "TryExec=" qapp; next }
		if ($0 ~ /^X-AppImage-Integrator-Source=/) next
	}
	if ($0 ~ /^Exec=/) {
		split_exec(substr($0, 6))
		print "Exec=" qapp REST
		next
	}
	print
}
END { close_de() }
' "$src" >"$tmp"
	) || {
		rm -f -- "$tmp"
		return 1
	}
	if ! grep -qxF -- "X-AppImage-Integrator-Source=$appimage" "$tmp"; then
		rm -f -- "$tmp"
		return 1
	fi
	if ! { chmod 644 -- "$tmp" && mv -f -- "$tmp" "$dst"; }; then
		rm -f -- "$tmp"
		return 1
	fi
}

# find_entries_for <appimage_path>: prints matching desktop entry paths, one per line
find_entries_for() {
	local target="$1" dir="$HOME/.local/share/applications" f
	[[ -n $target && -d $dir ]] || return 0
	for f in "$dir"/*.desktop; do
		[[ -f $f ]] || continue
		if LC_ALL=C TARGET="$target" awk "$_AI_AWK_LIB"'
BEGIN { t = ENVIRON["TARGET"]; pfx = "X-AppImage-Integrator-Source="; grp = ""; marker = 0; hit = 0; seen = 0; tok = "" }
/^\[.*\][ \t]*$/ { grp = $0; sub(/^\[/, "", grp); sub(/\][ \t]*$/, "", grp); next }
grp == "Desktop Entry" && index($0, pfx) == 1 {
	marker = 1
	if (substr($0, length(pfx) + 1) == t) hit = 1
	next
}
grp == "Desktop Entry" && /^Exec=/ && !seen { seen = 1; split_exec(substr($0, 6)); tok = TOK }
END {
	if (marker) exit (hit ? 0 : 1)
	exit ((seen && tok == t) ? 0 : 1)
}
' "$f"; then
			printf '%s\n' "$f"
		fi
	done
	return 0
}
