#!/bin/bash
# Build the up-pkgs pacman repository for one architecture.
# Uses a rootless podman container so the host is not installed into.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ARCH="${1:-x86_64}"
case "$ARCH" in
	x86_64|aarch64) ;;
	*) echo "architecture must be x86_64 or aarch64" >&2; exit 1 ;;
esac

OUT="$ROOT/repo/$ARCH"
rm -rf "$OUT"
mkdir -p "$OUT"

podman run --rm --network=host \
	-v "$ROOT:/work:Z" \
	-e "UP_ARCH=$ARCH" \
	docker.io/archlinux/archlinux:base-devel \
	bash -lc '
set -euo pipefail
pacman -Syu --noconfirm --needed base-devel sudo
useradd -m builder
echo "builder ALL=(ALL) NOPASSWD: ALL" > /etc/sudoers.d/builder
chmod 440 /etc/sudoers.d/builder
cp -a /work/pkgbuilds /home/builder/pkgbuilds
chown -R builder:builder /home/builder/pkgbuilds
mkdir -p /home/builder/out
chown builder:builder /home/builder/out
su - builder -s /bin/bash -c "
set -euo pipefail
cd /home/builder
for d in pkgbuilds/*; do
  name=\$(basename \"\$d\")
  echo \"==> \$name\"
  (cd \"\$d\" && makepkg -sfC --noconfirm)
  cp \"\$d\"/*.pkg.tar.zst /home/builder/out/
done
"
find /home/builder/out -name "*.pkg.tar.zst" ! -name "*-debug-*" -exec cp {} /work/repo/'"$ARCH"'/ \;
repo-add /work/repo/'"$ARCH"'/up-pkgs.db.tar.gz /work/repo/'"$ARCH"'/*.pkg.tar.zst
'

# GitHub release assets are files, not the symlinks repo-add leaves behind.
rm -f "$OUT/up-pkgs.db" "$OUT/up-pkgs.files"
cp "$OUT/up-pkgs.db.tar.gz" "$OUT/up-pkgs.db"
cp "$OUT/up-pkgs.files.tar.gz" "$OUT/up-pkgs.files"
echo "repository: $OUT"
ls -lh "$OUT"
