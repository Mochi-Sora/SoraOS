#!/usr/bin/env bash
# Print the packages needed to build and test SoraOS, and report what is
# already present. This script does not install anything.
set -euo pipefail

packages=(archiso qemu-desktop edk2-ovmf librsvg base-devel devtools gnupg rust nodejs npm python-build python-installer python-wheel python-setuptools webkit2gtk-4.1 gtk3 cmake ninja extra-cmake-modules kcoreaddons kpmcore libpwquality qt6-declarative qt6-svg qt6-tools qt6-translations yaml-cpp layer-shell-qt kwindowsystem qt6-websockets python polkit hicolor-icon-theme)
echo "Install the build/test toolchain with:"
echo
echo "  sudo pacman -S --needed ${packages[*]}"
echo

check() {
    local label="$1" path="$2"
    if [[ -e "$path" ]]; then
        printf '  ok      %-24s %s\n' "$label" "$path"
    else
        printf '  missing %-24s %s\n' "$label" "$path"
    fi
}

check mkarchiso "$(command -v mkarchiso || echo /usr/bin/mkarchiso)"
check run_archiso "$(command -v run_archiso || echo /usr/bin/run_archiso)"
check makechrootpkg "$(command -v makechrootpkg || echo /usr/bin/makechrootpkg)"
check mkarchroot "$(command -v mkarchroot || echo /usr/bin/mkarchroot)"
check qemu "$(command -v qemu-system-x86_64 || echo /usr/bin/qemu-system-x86_64)"
check rsvg-convert "$(command -v rsvg-convert || echo /usr/bin/rsvg-convert)"
check makepkg "$(command -v makepkg || echo /usr/bin/makepkg)"
check repo-add "$(command -v repo-add || echo /usr/bin/repo-add)"
check gpg "$(command -v gpg || echo /usr/bin/gpg)"
check cargo "$(command -v cargo || echo /usr/bin/cargo)"
check npm "$(command -v npm || echo /usr/bin/npm)"
check cmake "$(command -v cmake || echo /usr/bin/cmake)"
check ninja "$(command -v ninja || echo /usr/bin/ninja)"

for module in yaml-cpp pwquality; do
    if pkg-config --exists "$module" 2>/dev/null; then
        printf '  ok      %-24s %s\n' "pkg-config $module" "$(pkg-config --modversion "$module")"
    else
        case "$module" in
            pwquality) pkg=libpwquality ;;
            *) pkg=$module ;;
        esac
        printf '  missing %-24s %s\n' "pkg-config $module" "install the $pkg package"
    fi
done

ovmf_code=""
for candidate in \
    /usr/share/edk2/x64/OVMF_CODE.4m.fd \
    /usr/share/edk2/x64/OVMF.4m.fd \
    /usr/share/OVMF/OVMF_CODE.fd; do
    if [[ -f "$candidate" ]]; then
        ovmf_code="$candidate"
        break
    fi
done
check ovmf-code "${ovmf_code:-/usr/share/edk2/x64/OVMF_CODE.4m.fd}"

echo
echo "Note: archiso 92+ can run mkarchiso as a normal user through user"
echo "namespaces. No sudo is needed for 'make iso' once archiso is installed."
echo "M2b builds SoraDesk from source with rust/nodejs/npm, and builds the"
echo "Python packages with python-build and python-installer. M3 builds the"
echo "Calamares framework from source with cmake/ninja, Qt 6, KF 6, KPMcore,"
echo "yaml-cpp, and libpwquality."
echo
echo "Package builds: 'make repo' falls back to a host build, which is fine for"
echo "iteration but not publishable. A publishable repository needs devtools and"
echo "root, because every package is built in a clean chroot:"
echo
echo "  sudo make repo-chroot"
