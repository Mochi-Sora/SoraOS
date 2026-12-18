#!/usr/bin/env bash
# Regenerate the committed PNG branding assets from their SVG sources.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

command -v rsvg-convert >/dev/null 2>&1 || {
    echo "error: rsvg-convert not found; install librsvg" >&2
    exit 1
}

wall_dir="packages/soraos-branding/files/usr/share/wallpapers/SoraOS/contents/images"
icon_dir="packages/soraos-branding/files/usr/share/icons/hicolor/scalable/apps"
pixmap_dir="packages/soraos-branding/files/usr/share/pixmaps"
face_dir="packages/soraos-branding/files/etc/skel"
installer_dir="packages/soraos-installer/files/usr/share/calamares/branding/soraos"

install -d "$wall_dir" "$icon_dir" "$pixmap_dir" "$face_dir" \
    "$installer_dir" iso/syslinux
install -Dm644 branding/sora-mark.svg "$icon_dir/soraos.svg"
install -Dm644 branding/sora-mark.svg "$pixmap_dir/soraos.svg"
install -Dm644 branding/soraos-moon.svg "$icon_dir/soraos-moon.svg"
install -Dm644 branding/soraos-moon.svg "$pixmap_dir/soraos-moon.svg"

rsvg-convert -w 3840 -h 2160 branding/wallpaper.svg -o "$wall_dir/3840x2160.png"
rsvg-convert -w 1920 -h 1080 branding/wallpaper.svg -o "$wall_dir/1920x1080.png"
rsvg-convert -w 640  -h 480  branding/splash.svg    -o iso/syslinux/splash.png
rsvg-convert -w 256  -h 256  branding/sora-mark.svg -o "$face_dir/.face.icon"

# Calamares branding. The installer uses the same mark, palette, and wallpaper
# as the live desktop.
rsvg-convert -w 256 -h 256 branding/sora-mark.svg -o "$installer_dir/logo.png"
rsvg-convert -w 320 -h 320 branding/sora-mark.svg -o "$installer_dir/welcome.png"
rsvg-convert -w 900 -h 600 branding/wallpaper.svg -o "$installer_dir/background.png"

echo "Regenerated:"
find "$wall_dir" "$face_dir/.face.icon" iso/syslinux/splash.png \
    "$installer_dir/logo.png" "$installer_dir/welcome.png" \
    "$installer_dir/background.png" -type f -printf '  %p\n'
