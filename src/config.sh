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

# Idempotent configuration loader for appimage-integrator
load_config() {
	[[ "${AI_CONFIG_LOADED:-}" == "1" ]] && return 0
	appimage_integrator_root="$HOME/.local/share/appimage-integrator"
	watch_directory="$HOME/Applications"
	log_level=3
	silent=false
	local config_user="$HOME/.config/appimage-integrator/appimage-integrator.conf"
	local config_system="/etc/appimage-integrator/appimage-integrator.conf"
	if [[ -f "$config_user" ]]; then
		# shellcheck source=src/appimage-integrator.conf
		source "$config_user"
	elif [[ -f "$config_system" ]]; then
		# shellcheck source=src/appimage-integrator.conf
		source "$config_system"
	fi
	AI_CONFIG_LOADED=1
}
