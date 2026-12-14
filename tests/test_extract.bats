#!/usr/bin/env bats

load "$BATS_TEST_DIRNAME/helpers/test_helper.sh"

setup() {
    common_setup
    cp "$BATS_TEST_DIRNAME/../src/appimage-integrator-extract" "$HOME/.local/share/appimage-integrator/"
    chmod +x "$HOME/.local/share/appimage-integrator/appimage-integrator-extract"
}

teardown() {
    common_teardown
}

@test "extract script creates .desktop file for valid AppImage" {
    local appimage="$HOME/Applications/TestApp.AppImage"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$appimage" "TestApp"

    run appimage-integrator-extract "$appimage"

    [ "$status" -eq 0 ]
    [ -f "$HOME/.local/share/applications/TestApp.desktop" ]
}

@test "extract script installs icon prefixed with the app id" {
    local appimage="$HOME/Applications/MyApp.AppImage"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$appimage" "MyApp"

    run appimage-integrator-extract "$appimage"

    [ "$status" -eq 0 ]
    [ -f "$HOME/.local/share/icons/MyApp-myapp.png" ]
}

@test "extract script updates Exec path in .desktop file" {
    local appimage="$HOME/Applications/ExecTest.AppImage"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$appimage" "ExecTest"

    appimage-integrator-extract "$appimage"

    grep -qF "Exec=$appimage" "$HOME/.local/share/applications/ExecTest.desktop"
}

@test "extract script updates Icon path in .desktop file" {
    local appimage="$HOME/Applications/IconTest.AppImage"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$appimage" "IconTest"

    appimage-integrator-extract "$appimage"

    grep -qxF "Icon=$HOME/.local/share/icons/IconTest-icontest.png" "$HOME/.local/share/applications/IconTest.desktop"
}

@test "extract script writes the source marker" {
    local appimage="$HOME/Applications/Marker.AppImage"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$appimage" "Marker"

    appimage-integrator-extract "$appimage"

    grep -qxF "X-AppImage-Integrator-Source=$appimage" "$HOME/.local/share/applications/Marker.desktop"
}

@test "extract script exits cleanly when file disappears during stability check" {
    local appimage="$HOME/Applications/Vanishing.AppImage"
    touch "$appimage"

    ( sleep 1; rm -f "$appimage" ) &

    run timeout 10 appimage-integrator-extract "$appimage"

    [ "$status" -eq 0 ]
}

@test "extract script exits cleanly when file never exists" {
    run timeout 5 appimage-integrator-extract "$HOME/Applications/Ghost.AppImage"

    [ "$status" -eq 0 ]
}

@test "extract script fails when no .desktop file in AppImage" {
    local appimage="$HOME/Applications/NoDesktop.AppImage"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$appimage" "NoDesktop" "no-desktop"

    run timeout 10 appimage-integrator-extract "$appimage"

    [ "$status" -ne 0 ]
}

@test "extract script fails when no icon file in AppImage" {
    local appimage="$HOME/Applications/NoIcon.AppImage"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$appimage" "NoIcon" "no-icon"

    run timeout 10 appimage-integrator-extract "$appimage"

    [ "$status" -ne 0 ]
}

@test "extract script cleans up its work directory after success" {
    local appimage="$HOME/Applications/CleanupTest.AppImage"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$appimage" "CleanupTest"

    appimage-integrator-extract "$appimage"

    [ -z "$(ls -A "$HOME/.cache/appimage-integrator")" ]
}

@test "extract script keeps all dots except the final extension in the app id" {
    local appimage="$HOME/Applications/My.App.v1.2.AppImage"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$appimage" "My"

    run appimage-integrator-extract "$appimage"

    [ "$status" -eq 0 ]
    [ -f "$HOME/.local/share/applications/My.App.v1.2.desktop" ]
}

@test "extract script does not rename AppImages with spaces" {
    local appimage="$HOME/Applications/My App.AppImage"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$appimage" "My App"

    run appimage-integrator-extract "$appimage"

    [ "$status" -eq 0 ]
    [ -f "$appimage" ]
    [ ! -e "$HOME/Applications/My_App.AppImage" ]
    [ -f "$HOME/.local/share/applications/My_App.desktop" ]
    grep -qxF "Exec=\"$appimage\"" "$HOME/.local/share/applications/My_App.desktop"
}

@test "extract script quotes spaces in Exec field" {
    local appimage="$HOME/Applications/Space App.AppImage"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$appimage" "Space App"

    appimage-integrator-extract "$appimage"

    grep -qxF "Exec=\"$appimage\"" "$HOME/.local/share/applications/Space_App.desktop"
}

@test "extract script quotes spaces in TryExec field" {
    local appimage="$HOME/Applications/Space App.AppImage"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$appimage" "Space App" "tryexec"

    appimage-integrator-extract "$appimage"

    grep -qxF "TryExec=\"$appimage\"" "$HOME/.local/share/applications/Space_App.desktop"
}

@test "extract script handles AppImage names with special characters" {
    local appimage="$HOME/Applications/My-App_v2.0.AppImage"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$appimage" "My-App_v2"

    run appimage-integrator-extract "$appimage"

    [ "$status" -eq 0 ]
    [ -f "$HOME/.local/share/applications/My-App_v2.0.desktop" ]
}

@test "extract script handles AppImage names with capital letters" {
    local appimage="$HOME/Applications/MyAPP.AppImage"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$appimage" "MyAPP"

    run appimage-integrator-extract "$appimage"

    [ "$status" -eq 0 ]
    [ -f "$HOME/.local/share/applications/MyAPP.desktop" ]
}

@test "extract script creates separate entries and icons for different file names" {
    local a="$HOME/Applications/Same-1.0.AppImage" b="$HOME/Applications/Same-2.0.AppImage"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$a" "Same"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$b" "Same"

    appimage-integrator-extract "$a"
    appimage-integrator-extract "$b"

    [ -f "$HOME/.local/share/applications/Same-1.0.desktop" ]
    [ -f "$HOME/.local/share/applications/Same-2.0.desktop" ]
    [ -f "$HOME/.local/share/icons/Same-1.0-same.png" ]
    [ -f "$HOME/.local/share/icons/Same-2.0-same.png" ]
}

@test "extract script removes an older entry for the same path under another name" {
    local appimage="$HOME/Applications/Old.AppImage"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$appimage" "Old"
    printf '[Desktop Entry]\nType=Application\nName=Old\nExec=%s\n' "$appimage" >"$HOME/.local/share/applications/legacy-old.desktop"

    appimage-integrator-extract "$appimage"

    [ ! -e "$HOME/.local/share/applications/legacy-old.desktop" ]
    [ -f "$HOME/.local/share/applications/Old.desktop" ]
}
