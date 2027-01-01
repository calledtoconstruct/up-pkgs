#!/bin/bash
# Build the up-pkgs pacman repository for one architecture.
# Uses a rootless podman container so the host is not installed into.
# Packages and the database are signed with the Up packages key.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ARCH="${1:-x86_64}"
case "$ARCH" in
	x86_64|aarch64) ;;
	*) echo "architecture must be x86_64 or aarch64" >&2; exit 1 ;;
esac

GNUPGHOME="${UP_PKGS_GNUPGHOME:-${XDG_DATA_HOME:-$HOME/.local/share}/up-pkgs/gnupg}"
export GNUPGHOME
if [ ! -d "$GNUPGHOME" ]; then
	echo "signing key home is missing: $GNUPGHOME" >&2
	exit 1
fi
KEY_ID=$(gpg --list-secret-keys --with-colons | awk -F: '/^fpr:/ { print $10; exit }')
if [ -z "$KEY_ID" ]; then
	echo "no up-pkgs signing key in $GNUPGHOME" >&2
	exit 1
fi

OUT="$ROOT/repo/$ARCH"
rm -rf "$OUT"
mkdir -p "$OUT"

IMAGE=docker.io/archlinux/archlinux:base-devel
PLATFORM=linux/amd64
if [ "$ARCH" = aarch64 ]; then
	# The official Arch image is x86_64. This one is Arch Linux ARM.
	IMAGE=docker.io/menci/archlinuxarm:latest
	PLATFORM=linux/arm64
fi

podman run --rm --network=host \
	--platform "$PLATFORM" \
	-v "$ROOT:/work:Z" \
	-e "UP_ARCH=$ARCH" \
	"$IMAGE" \
	bash -lc '
set -euo pipefail
# qemu-user does not provide Landlock, and pacman 7 refuses to sync without it.
if [ "$UP_ARCH" = aarch64 ]; then
  sed -i "s/^#DisableSandboxFilesystem/DisableSandboxFilesystem/; s/^#DisableSandboxSyscalls/DisableSandboxSyscalls/" /etc/pacman.conf
  # Arch Linux ARM still defaults to .pkg.tar.xz. The repository publishes .pkg.tar.zst.
  sed -i "s/^PKGEXT=.*/PKGEXT='.pkg.tar.zst'/" /etc/makepkg.conf
fi
pacman -Syu --noconfirm --needed base-devel sudo
useradd -m builder
echo "builder ALL=(ALL) NOPASSWD: ALL" > /etc/sudoers.d/builder
chmod 440 /etc/sudoers.d/builder
cp -a /work/pkgbuilds /home/builder/pkgbuilds
chown -R builder:builder /home/builder/pkgbuilds
mkdir -p /home/builder/out
chown builder:builder /home/builder/out
# qemu-user does not honor the sudo setuid bit, so root installs the build deps.
MAKEPKG_FLAGS=-sfC
if [ "$UP_ARCH" = aarch64 ]; then
  MAKEPKG_FLAGS=-fC
  for d in /home/builder/pkgbuilds/*; do
    deps=$(
      set +u
      depends=()
      makedepends=()
      depends_aarch64=()
      makedepends_aarch64=()
      # shellcheck disable=SC1091
      source "$d/PKGBUILD"
      printf "%s\n" "${depends[@]}" "${makedepends[@]}" "${depends_aarch64[@]}" "${makedepends_aarch64[@]}"
    )
    deps=$(printf "%s\n" "$deps" | sed "/^$/d")
    if [ -n "$deps" ]; then
      # shellcheck disable=SC2086
      pacman -S --noconfirm --needed --asdeps $deps
    fi
  done
fi
su - builder -s /bin/bash -c "
set -euo pipefail
cd /home/builder
for d in pkgbuilds/*; do
  name=\$(basename \"\$d\")
  echo \"==> \$name\"
  (cd \"\$d\" && makepkg $MAKEPKG_FLAGS --noconfirm)
  cp \"\$d\"/*.pkg.tar.zst /home/builder/out/
done
"
find /home/builder/out -name "*.pkg.tar.zst" ! -name "*-debug-*" -exec cp {} /work/repo/'"$ARCH"'/ \;
'

# Sign on the host so the private key never enters the build container.
shopt -s nullglob
for pkg in "$OUT"/*.pkg.tar.zst; do
	gpg --batch --yes --detach-sign --output "$pkg.sig" "$pkg"
done
shopt -u nullglob

repo-add --sign --key "$KEY_ID" "$OUT/up-pkgs.db.tar.gz" "$OUT"/*.pkg.tar.zst

# GitHub release assets are files, not the symlinks repo-add leaves behind.
rm -f "$OUT/up-pkgs.db" "$OUT/up-pkgs.files" "$OUT/up-pkgs.db.sig" "$OUT/up-pkgs.files.sig"
cp "$OUT/up-pkgs.db.tar.gz" "$OUT/up-pkgs.db"
cp "$OUT/up-pkgs.files.tar.gz" "$OUT/up-pkgs.files"
if [ -f "$OUT/up-pkgs.db.tar.gz.sig" ]; then
	cp "$OUT/up-pkgs.db.tar.gz.sig" "$OUT/up-pkgs.db.sig"
fi
if [ -f "$OUT/up-pkgs.files.tar.gz.sig" ]; then
	cp "$OUT/up-pkgs.files.tar.gz.sig" "$OUT/up-pkgs.files.sig"
fi
echo "repository: $OUT"
ls -lh "$OUT"
