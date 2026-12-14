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

# Notification helper function for appimage-integrator
# Usage: notify TITLE MESSAGE [BUTTON_TEXT COMMAND [ARGS...]]
# Respects silent setting from config file
# shellcheck source=src/config.sh
source "$(dirname "${BASH_SOURCE[0]}")/config.sh"
notify() {
	local title="$1"
	local message="$2"
	local button_text="${3:-}"
	local -a action_cmd=()
	if [[ $# -ge 4 ]]; then
		action_cmd=("${@:4}")
	fi
	load_config
	if [[ "$silent" != "true" ]] && command -v notify-send &>/dev/null; then
		if [[ -n "$button_text" && ${#action_cmd[@]} -gt 0 && -n "${action_cmd[0]}" ]]; then
			(notify-send "$title" "$message" --expire-time=0 --action="action:$button_text" 2>/dev/null | while read -r response; do
				if [[ "$response" = "action" ]]; then
					"${action_cmd[@]}" &
				fi
			done) &
		else
			notify-send "$title" "$message" &
		fi
	fi
}
