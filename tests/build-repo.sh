#!/bin/bash
# An aarch64 repository build has to run inside an aarch64 container.
# The x86_64 build keeps the Arch Linux image.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail=0
ok() { printf 'OK  %s\n' "$1"; }
bad() { printf 'FAIL %s\n' "$1"; fail=1; }

# build-repo.sh deletes repo/<arch> before the container starts. Run it on a copy.
mkdir -p "$tmp/repo-root/bin" "$tmp/repo-root/pkgbuilds" "$tmp/bin"
cp "$ROOT/bin/build-repo.sh" "$tmp/repo-root/bin/build-repo.sh"
cp -a "$ROOT/pkgbuilds/." "$tmp/repo-root/pkgbuilds/"
ROOT="$tmp/repo-root"
cat >"$tmp/bin/podman" <<'EOF'
#!/bin/bash
printf '%s\n' "$@" >"${PODMAN_LOG:?}"
exit 1
EOF
chmod +x "$tmp/bin/podman"

run_build() {
	local arch="$1"
	local log="$tmp/$arch.log"
	: >"$log"
	if PATH="$tmp/bin:$PATH" PODMAN_LOG="$log" bash "$ROOT/bin/build-repo.sh" "$arch" >"$tmp/$arch.out" 2>&1; then
		return 0
	fi
	return 1
}

# The fake podman stops the build after it records the container command.
run_build aarch64 || true
if grep -qx 'linux/arm64' "$tmp/aarch64.log" && grep -q 'archlinuxarm' "$tmp/aarch64.log"; then
	ok "aarch64 build runs an Arch Linux ARM container"
else
	bad "aarch64 build did not select an aarch64 container: $(tr '\n' ' ' <"$tmp/aarch64.log")"
fi

run_build x86_64 || true
if grep -q 'docker.io/archlinux/archlinux:base-devel' "$tmp/x86_64.log" \
	&& ! grep -qx 'linux/arm64' "$tmp/x86_64.log"; then
	ok "x86_64 build keeps the Arch Linux container"
else
	bad "x86_64 build container changed: $(tr '\n' ' ' <"$tmp/x86_64.log")"
fi

if grep -q "arch=('x86_64' 'aarch64')" "$ROOT/pkgbuilds/upquick/PKGBUILD" \
	&& grep -q "arch=('x86_64' 'aarch64')" "$ROOT/pkgbuilds/xautolock/PKGBUILD"; then
	ok "upquick and xautolock build for aarch64"
else
	bad "upquick or xautolock is still marked x86_64 only"
fi

if [ "$fail" -ne 0 ]; then
	echo "build-repo: FAIL"
	exit 1
fi
echo "build-repo: OK"
