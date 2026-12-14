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

_messages_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

get_translated() {
	local key="$1"
	local lang="${LANG:-en_US}"
	lang="${lang%%.*}"
	local file line
	for file in "$_messages_dir/messages.$lang" "$_messages_dir/messages.en_US"; do
		if [ -f "$file" ]; then
			line=$(grep -m1 -F -- "$key=" "$file" 2>/dev/null | grep -m1 -- "^$key=")
			if [ -n "$line" ]; then
				echo "${line#*=}"
				return
			fi
		fi
	done
	echo "$key"
}
