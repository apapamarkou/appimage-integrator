#!/bin/bash

#     _               ___
#    / \   _ __  _ __|_ _|_ __ ___   __ _  __ _  ___
#   / _ \ | '_ \| '_ \| || '_ ` _ \ / _` |/ _` |/ _ \
#  / ___ \| |_) | |_) | || | | | | | (_| | (_| |  __/
# /_/   \_\ .__/| .__/___|_| |_| |_|\__,_|\__, |\___|
#         |_|   |_|                       |___/
#  ___       _                       _
# |_ _|_ __ | |_ ___  __ _ _ __ __ _| |_ ___  _ __
#  | || '_ \| __/ _ \/ _` | '__/ _` | __/ _ \| '__|
#  | || | | | ||  __/ (_| | | | (_| | || (_) | |
# |___|_| |_|\__\___|\__, |_|  \__,_|\__\___/|_|
#                    |___/
#
# Author Andrianos Papamarkou
# Email: apapamarkou@yahoo.com
#

# Logging helper function for appimage-integrator
# Writes to stderr; uses <N> priority prefixes when run under systemd (JOURNAL_STREAM set)
# shellcheck source=src/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
log() {
	local level="$1"
	shift
	[[ "$level" == "warn" ]] && level="warning"
	load_config
	case "$log_level" in
	0) return 0 ;;
	1) [[ "$level" != "err" ]] && return 0 ;;
	2) [[ "$level" != "err" && "$level" != "warning" ]] && return 0 ;;
	esac
	if [[ -n "${JOURNAL_STREAM:-}" ]]; then
		local prio
		case "$level" in
		err) prio=3 ;;
		warning) prio=4 ;;
		debug) prio=7 ;;
		*) prio=6 ;;
		esac
		echo "<$prio>$*" >&2
	else
		echo "[$level] $*" >&2
	fi
}
