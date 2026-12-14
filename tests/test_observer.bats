#!/usr/bin/env bats

load "$BATS_TEST_DIRNAME/helpers/test_helper.sh"

# Observer tests use a stub inotifywait that prints $EVENTS_FILE, then lingers
# briefly so background handlers can start before the pipeline closes.

setup() {
    common_setup
    export XDG_RUNTIME_DIR="$HOME/run"
    mkdir -p "$XDG_RUNTIME_DIR" "$HOME/Downloads"
    ROOT="$HOME/.local/share/appimage-integrator"
    cp "$BATS_TEST_DIRNAME/../src/appimage-integrator-observer" "$ROOT/"
    chmod +x "$ROOT/appimage-integrator-observer"
    EVENTS_FILE="$BATS_TEST_TMPDIR/events"
    CALLS="$BATS_TEST_TMPDIR/calls"
    : >"$EVENTS_FILE"
    : >"$CALLS"
    export EVENTS_FILE CALLS
    make_stubs
}

teardown() {
    common_teardown
}

make_stubs() {
    mkdir -p "$BATS_TEST_TMPDIR/stubbin"
    cat >"$BATS_TEST_TMPDIR/stubbin/inotifywait" <<'EOF'
#!/bin/bash
cat "$EVENTS_FILE"
sleep "${STUB_LINGER:-1}"
EOF
    chmod +x "$BATS_TEST_TMPDIR/stubbin/inotifywait"
    for h in appimage-integrator-extract appimage-integrator-cleanup appimage-integrator-downloaded; do
        cat >"$ROOT/$h" <<'EOF'
#!/bin/bash
name=$(basename "$0")
echo "start $name $1" >>"$CALLS"
sleep "${HANDLER_SLEEP:-0}"
echo "end $name $1" >>"$CALLS"
exit "${HANDLER_RC:-0}"
EOF
        chmod +x "$ROOT/$h"
    done
    export PATH="$BATS_TEST_TMPDIR/stubbin:$PATH"
}

wait_for_lines() {
    local n="$1"
    for _ in $(seq 1 100); do
        [ "$(wc -l <"$CALLS")" -ge "$n" ] && return 0
        sleep 0.1
    done
    return 1
}

@test "failing handler is logged and observer keeps processing events" {
    printf 'CREATE|%s\nCREATE|%s\n' "$HOME/Applications/A.AppImage" "$HOME/Applications/B.AppImage" >"$EVENTS_FILE"
    HANDLER_RC=1 run "$ROOT/appimage-integrator-observer"
    wait_for_lines 4
    [[ "$output" == *"Handler appimage-integrator-extract failed for $HOME/Applications/A.AppImage"* ]]
    [[ "$output" == *"Handler appimage-integrator-extract failed for $HOME/Applications/B.AppImage"* ]]
    grep -q "end appimage-integrator-extract $HOME/Applications/B.AppImage" "$CALLS"
}

@test "paths with spaces in HOME are dispatched intact" {
    local newhome="$HOME/my home dir"
    mkdir -p "$newhome"
    cp -a "$HOME/.local" "$HOME/.config" "$HOME/Applications" "$newhome/"
    mkdir -p "$newhome/Downloads"
    export HOME="$newhome"
    export XDG_RUNTIME_DIR="$HOME/run"
    mkdir -p "$XDG_RUNTIME_DIR"
    ROOT="$HOME/.local/share/appimage-integrator"
    make_stubs
    printf 'CREATE|%s\nDELETE|%s\n' "$HOME/Applications/My App.AppImage" "$HOME/Applications/Old App.AppImage" >"$EVENTS_FILE"
    run "$ROOT/appimage-integrator-observer"
    wait_for_lines 4
    grep -qxF "start appimage-integrator-extract $HOME/Applications/My App.AppImage" "$CALLS"
    grep -qxF "start appimage-integrator-cleanup $HOME/Applications/Old App.AppImage" "$CALLS"
}

@test "events for the same path are serialized" {
    printf 'CREATE|%s\nDELETE|%s\n' "$HOME/Applications/S.AppImage" "$HOME/Applications/S.AppImage" >"$EVENTS_FILE"
    HANDLER_SLEEP=0.5 STUB_LINGER=2 run "$ROOT/appimage-integrator-observer"
    wait_for_lines 4
    [ "$(sed -n 1p "$CALLS")" = "start appimage-integrator-extract $HOME/Applications/S.AppImage" ]
    [ "$(sed -n 2p "$CALLS")" = "end appimage-integrator-extract $HOME/Applications/S.AppImage" ]
    [ "$(sed -n 3p "$CALLS")" = "start appimage-integrator-cleanup $HOME/Applications/S.AppImage" ]
    [ "$(sed -n 4p "$CALLS")" = "end appimage-integrator-cleanup $HOME/Applications/S.AppImage" ]
}

@test "Downloads handler is skipped when the path lock is held" {
    local path="$HOME/Downloads/D.AppImage" key
    key=$(printf '%s' "$path" | sha1sum | cut -d' ' -f1)
    mkdir -p "$XDG_RUNTIME_DIR/appimage-integrator"
    flock "$XDG_RUNTIME_DIR/appimage-integrator/$key.lock" sleep 3 &
    local holder=$!
    sleep 0.3
    printf 'CREATE|%s\n' "$path" >"$EVENTS_FILE"
    run "$ROOT/appimage-integrator-observer"
    sleep 0.5
    kill "$holder" 2>/dev/null || true
    [[ "$output" == *"Already handling: $path"* ]]
    [ ! -s "$CALLS" ]
}

@test "Applications handler waits for a held path lock" {
    local path="$HOME/Applications/W.AppImage" key
    key=$(printf '%s' "$path" | sha1sum | cut -d' ' -f1)
    mkdir -p "$XDG_RUNTIME_DIR/appimage-integrator"
    flock "$XDG_RUNTIME_DIR/appimage-integrator/$key.lock" sleep 1 &
    sleep 0.3
    printf 'CREATE|%s\n' "$path" >"$EVENTS_FILE"
    STUB_LINGER=0 "$ROOT/appimage-integrator-observer" >/dev/null 2>&1 &
    sleep 0.3
    [ ! -s "$CALLS" ]
    wait_for_lines 2
    grep -qxF "start appimage-integrator-extract $path" "$CALLS"
}
