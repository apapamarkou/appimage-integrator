#!/usr/bin/env bats

load "$BATS_TEST_DIRNAME/helpers/test_helper.sh"

setup() {
    common_setup
    cp "$BATS_TEST_DIRNAME/../src/appimage-integrator-cleanup" "$HOME/.local/share/appimage-integrator/"
    chmod +x "$HOME/.local/share/appimage-integrator/appimage-integrator-cleanup"
    APPS="$HOME/.local/share/applications"
    ICONS="$HOME/.local/share/icons"
}

teardown() {
    common_teardown
}

# make_entry <desktop_file> <icon> <source_marker|""> <exec_line>
make_entry() {
    {
        echo "[Desktop Entry]"
        echo "Type=Application"
        echo "Name=App"
        echo "Exec=$4"
        echo "Icon=$2"
        [ -n "$3" ] && echo "X-AppImage-Integrator-Source=$3"
        return 0
    } >"$1"
}

@test "removes the entry and icon of the matching AppImage" {
    local ai="$HOME/Applications/TestApp.AppImage"
    touch "$ICONS/TestApp-icon.png"
    make_entry "$APPS/TestApp.desktop" "$ICONS/TestApp-icon.png" "$ai" "$ai"

    run appimage-integrator-cleanup "$ai"

    [ "$status" -eq 0 ]
    [ ! -e "$APPS/TestApp.desktop" ]
    [ ! -e "$ICONS/TestApp-icon.png" ]
}

@test "shared name prefix: removing one app keeps the other's entry and icon" {
    local a="$HOME/Applications/My.AppImage"
    local b="$HOME/Applications/My-Complex.AppImage"
    touch "$ICONS/My-icon.png" "$ICONS/My-Complex-icon.png"
    make_entry "$APPS/My.desktop" "$ICONS/My-icon.png" "$a" "$a"
    make_entry "$APPS/My-Complex.desktop" "$ICONS/My-Complex-icon.png" "$b" "$b"

    run appimage-integrator-cleanup "$a"

    [ "$status" -eq 0 ]
    [ ! -e "$APPS/My.desktop" ]
    [ ! -e "$ICONS/My-icon.png" ]
    [ -f "$APPS/My-Complex.desktop" ]
    [ -f "$ICONS/My-Complex-icon.png" ]
}

@test "two versions of one app: only the given path is removed" {
    local v1="$HOME/Applications/App-1.0.AppImage"
    local v2="$HOME/Applications/App-2.0.AppImage"
    touch "$ICONS/App-1.0-icon.png" "$ICONS/App-2.0-icon.png"
    make_entry "$APPS/App-1.0.desktop" "$ICONS/App-1.0-icon.png" "$v1" "$v1"
    make_entry "$APPS/App-2.0.desktop" "$ICONS/App-2.0-icon.png" "$v2" "$v2"

    run appimage-integrator-cleanup "$v1"

    [ "$status" -eq 0 ]
    [ ! -e "$APPS/App-1.0.desktop" ]
    [ ! -e "$ICONS/App-1.0-icon.png" ]
    [ -f "$APPS/App-2.0.desktop" ]
    [ -f "$ICONS/App-2.0-icon.png" ]
}

@test "legacy entry without Source_Marker is matched by Exec program token" {
    local ai="$HOME/Applications/Legacy.AppImage"
    local other="$HOME/Applications/Other.AppImage"
    touch "$ICONS/Legacy.png" "$ICONS/Other.png"
    make_entry "$APPS/Legacy.desktop" "$ICONS/Legacy.png" "" "$ai --flag %U"
    make_entry "$APPS/Other.desktop" "$ICONS/Other.png" "" "$other"

    run appimage-integrator-cleanup "$ai"

    [ "$status" -eq 0 ]
    [ ! -e "$APPS/Legacy.desktop" ]
    [ ! -e "$ICONS/Legacy.png" ]
    [ -f "$APPS/Other.desktop" ]
    [ -f "$ICONS/Other.png" ]
}

@test "legacy entry with quoted Exec path containing spaces is matched" {
    local ai="$HOME/Applications/My App.AppImage"
    touch "$ICONS/MyApp.png"
    make_entry "$APPS/MyApp.desktop" "$ICONS/MyApp.png" "" "\"$ai\" %U"

    run appimage-integrator-cleanup "$ai"

    [ "$status" -eq 0 ]
    [ ! -e "$APPS/MyApp.desktop" ]
    [ ! -e "$ICONS/MyApp.png" ]
}

@test "shared icon is kept until the last referencing entry is removed" {
    local a="$HOME/Applications/A.AppImage"
    local b="$HOME/Applications/B.AppImage"
    touch "$ICONS/shared.png"
    make_entry "$APPS/A.desktop" "$ICONS/shared.png" "$a" "$a"
    make_entry "$APPS/B.desktop" "$ICONS/shared.png" "$b" "$b"

    run appimage-integrator-cleanup "$a"
    [ "$status" -eq 0 ]
    [ ! -e "$APPS/A.desktop" ]
    [ -f "$APPS/B.desktop" ]
    [ -f "$ICONS/shared.png" ]

    run appimage-integrator-cleanup "$b"
    [ "$status" -eq 0 ]
    [ ! -e "$APPS/B.desktop" ]
    [ ! -e "$ICONS/shared.png" ]
}

@test "icon outside the icons directory is never deleted" {
    local ai="$HOME/Applications/Out.AppImage"
    touch "$HOME/outside.png"
    make_entry "$APPS/Out.desktop" "$HOME/outside.png" "$ai" "$ai"

    run appimage-integrator-cleanup "$ai"

    [ "$status" -eq 0 ]
    [ ! -e "$APPS/Out.desktop" ]
    [ -f "$HOME/outside.png" ]
}

@test "unmatched path exits 0 and deletes nothing" {
    local ai="$HOME/Applications/Present.AppImage"
    touch "$ICONS/Present.png"
    make_entry "$APPS/Present.desktop" "$ICONS/Present.png" "$ai" "$ai"

    run appimage-integrator-cleanup "$HOME/Applications/NonExistent.AppImage"

    [ "$status" -eq 0 ]
    [ -f "$APPS/Present.desktop" ]
    [ -f "$ICONS/Present.png" ]
}

@test "handles missing applications directory gracefully" {
    rm -rf "$APPS"

    run appimage-integrator-cleanup "$HOME/Applications/NonExistent.AppImage"

    [ "$status" -eq 0 ]
}
