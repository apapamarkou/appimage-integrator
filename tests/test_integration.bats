#!/usr/bin/env bats

load "$BATS_TEST_DIRNAME/helpers/test_helper.sh"

setup() {
    common_setup
    cp "$BATS_TEST_DIRNAME/../src/appimage-integrator-extract" "$HOME/.local/share/appimage-integrator/"
    cp "$BATS_TEST_DIRNAME/../src/appimage-integrator-cleanup" "$HOME/.local/share/appimage-integrator/"
    chmod +x "$HOME/.local/share/appimage-integrator/appimage-integrator-extract"
    chmod +x "$HOME/.local/share/appimage-integrator/appimage-integrator-cleanup"
}

teardown() {
    common_teardown
}

@test "adding AppImage creates .desktop file" {
    local appimage="$HOME/Applications/TestApp.AppImage"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$appimage" "TestApp"
    
    appimage-integrator-extract "$appimage"
    
    [ -f "$HOME/.local/share/applications/TestApp.desktop" ]
    [ -f "$HOME/.local/share/icons/testapp.png" ]
}

@test "removing AppImage removes .desktop file" {
    local appimage="$HOME/Applications/TestApp.AppImage"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$appimage" "TestApp"
    
    appimage-integrator-extract "$appimage"
    run appimage-integrator-cleanup "$appimage"
    
    [ "$status" -eq 0 ]
    [ ! -f "$HOME/.local/share/applications/TestApp.desktop" ]
}

@test "re-running extract does not create duplicate entries" {
    local appimage="$HOME/Applications/TestApp.AppImage"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$appimage" "TestApp"
    
    appimage-integrator-extract "$appimage"
    appimage-integrator-extract "$appimage"
    
    local count=$(find "$HOME/.local/share/applications" -name "TestApp*.desktop" -type f | wc -l | tr -d ' ')
    [ "$count" -eq 1 ]
}

@test "non-executable file is ignored" {
    local file="$HOME/Applications/NotExecutable.AppImage"
    echo "fake content" > "$file"
    
    run appimage-integrator-extract "$file"
    
    [ "$status" -eq 1 ]
    [ ! -f "$HOME/.local/share/applications/NotExecutable.desktop" ]
}

@test "non-AppImage file is handled correctly" {
    local file="$HOME/Applications/regular.txt"
    echo "text file" > "$file"
    
    run appimage-integrator-extract "$file"
    
    [ "$status" -eq 1 ]
}

@test "multiple AppImages can coexist" {
    local app1="$HOME/Applications/App1.AppImage"
    local app2="$HOME/Applications/App2.AppImage"
    
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$app1" "App1"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$app2" "App2"
    
    appimage-integrator-extract "$app1"
    appimage-integrator-extract "$app2"
    
    [ -f "$HOME/.local/share/applications/App1.desktop" ]
    [ -f "$HOME/.local/share/applications/App2.desktop" ]
}

@test "removing one AppImage does not affect others" {
    local app1="$HOME/Applications/App1.AppImage"
    local app2="$HOME/Applications/App2.AppImage"
    
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$app1" "App1"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$app2" "App2"
    
    appimage-integrator-extract "$app1"
    appimage-integrator-extract "$app2"
    run appimage-integrator-cleanup "$app1"
    
    [ "$status" -eq 0 ]
    [ ! -f "$HOME/.local/share/applications/App1.desktop" ]
    [ -f "$HOME/.local/share/applications/App2.desktop" ]
}

@test "observer drop, upgrade and remove cycle with real inotifywait" {
    command -v inotifywait >/dev/null || skip "inotifywait not installed"
    export XDG_RUNTIME_DIR="$HOME/run"
    mkdir -p "$XDG_RUNTIME_DIR" "$HOME/Downloads"
    cp "$BATS_TEST_DIRNAME/../src/appimage-integrator-observer" "$HOME/.local/share/appimage-integrator/"
    chmod +x "$HOME/.local/share/appimage-integrator/appimage-integrator-observer"
    "$HOME/.local/share/appimage-integrator/appimage-integrator-observer" >"$HOME/observer.log" 2>&1 &
    local pid=$!
    sleep 1

    local desktop="$HOME/.local/share/applications/CycleApp.desktop"
    local staged="$HOME/tmp/CycleApp.AppImage" target="$HOME/Applications/CycleApp.AppImage" i

    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$staged" "CycleApp"
    mv "$staged" "$target"
    for i in $(seq 1 100); do [ -f "$desktop" ] && break; sleep 0.1; done
    [ -f "$desktop" ]

    rm -f "$desktop"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$staged" "CycleApp"
    mv "$staged" "$target"
    for i in $(seq 1 100); do [ -f "$desktop" ] && break; sleep 0.1; done
    [ -f "$desktop" ]

    rm -f "$target"
    for i in $(seq 1 100); do [ ! -f "$desktop" ] && break; sleep 0.1; done
    local gone=0
    [ ! -f "$desktop" ] || gone=1

    pkill -P "$pid" 2>/dev/null || true
    kill "$pid" 2>/dev/null || true
    [ "$gone" -eq 0 ]
}

@test "integration handles AppImage with spaces in name" {
    local appimage="$HOME/Applications/My Test App.AppImage"
    local renamed="$HOME/Applications/My_Test_App.AppImage"
    "$BATS_TEST_DIRNAME/helpers/create_fake_appimage.sh" "$appimage" "My Test App"

    appimage-integrator-extract "$appimage"

    [ -f "$HOME/.local/share/applications/My_Test_App.desktop" ]

    run appimage-integrator-cleanup "$renamed"

    [ "$status" -eq 0 ]
    [ ! -f "$HOME/.local/share/applications/My_Test_App.desktop" ]
}
