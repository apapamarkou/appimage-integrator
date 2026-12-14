#!/usr/bin/env bats
# Mirrors the release workflow: stamp install, write SHA256SUMS, verify.

setup() {
	ROOT="$BATS_TEST_DIRNAME/.."
	DIST="$BATS_TEST_TMPDIR/dist"
	mkdir -p "$DIST"
	GITHUB_REF_NAME="v1.2.3"
	sed "s/__VERSION__/$GITHUB_REF_NAME/" "$ROOT/install" >"$DIST/install"
	cp "$ROOT/uninstall" "$DIST/uninstall"
}

@test "stamped install carries the tag and no placeholder assignment" {
	grep -q '^INSTALLER_VERSION="v1.2.3"' "$DIST/install"
	bash -n "$DIST/install"
}

@test "SHA256SUMS lists every other asset and verifies" {
	cd "$DIST"
	sha256sum install uninstall >SHA256SUMS
	run sha256sum -c SHA256SUMS
	[ "$status" -eq 0 ]
	[ "$(wc -l <SHA256SUMS)" -eq 2 ]
}

@test "sha256sum -c fails when a stamped asset is modified" {
	cd "$DIST"
	sha256sum install uninstall >SHA256SUMS
	echo "# tampered" >>install
	run sha256sum -c SHA256SUMS
	[ "$status" -ne 0 ]
}
