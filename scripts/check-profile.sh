#!/usr/bin/env bash
# Static validation of the SoraOS archiso profile. Catches the mistakes that
# otherwise only show up 10 minutes into an ISO build.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

fail=0
note() { printf '  ok      %s\n' "$*"; }
bad()  { printf '  FAIL    %s\n' "$*"; fail=1; }

echo "== profile =="
# mkarchiso declares this associative array before sourcing the profile, so a
# plain `file_permissions=(...)` assignment in profiledef.sh updates it.
declare -A file_permissions=()
# shellcheck disable=SC1091
source iso/profiledef.sh
for var in iso_name iso_label iso_publisher iso_application iso_version \
           install_dir arch bootmodes pacman_conf airootfs_image_type; do
    if [[ -n "${!var:-}" ]]; then
        note "$var=${!var}"
    else
        bad "$var is empty or unset"
    fi
done
if [[ "$install_dir" =~ ^[a-z0-9]+$ && ${#install_dir} -le 30 ]]; then
    note "install_dir is valid"
else
    bad "install_dir must be lowercase alphanumeric, at most 30 chars"
fi

for mode in "${bootmodes[@]}"; do
    case "$mode" in
        bios.syslinux|uefi.systemd-boot|uefi.grub) note "bootmode $mode" ;;
        *) bad "unknown bootmode $mode" ;;
    esac
done

echo "== package list =="
local_pkgs=(soraos-keyring soraos-mirrorlist soraos-defaults soraos-release soraos-branding soraos-island soraos-desktop-meta python-questionary sora-agent sora-desk sora-desk-bridge calamares soraos-installer)
if command -v pacman >/dev/null 2>&1; then
    mapfile -t pkgs < <(sed '/^\s*#/d;/^\s*$/d' iso/packages.x86_64)
    missing=()
    for pkg in "${pkgs[@]}"; do
        if grep -qx "$pkg" < <(printf '%s\n' "${local_pkgs[@]}"); then
            [[ -f "packages/$pkg/PKGBUILD" ]] || missing+=("$pkg (missing local PKGBUILD)")
        else
            pacman -Si "$pkg" >/dev/null 2>&1 || missing+=("$pkg")
        fi
    done
    if ((${#missing[@]})); then
        bad "packages not found: ${missing[*]}"
    else
        note "${#pkgs[@]} packages resolve (including local soraos-*)"
    fi
    for required in linux-lts mkinitcpio mkinitcpio-archiso plasma-meta plasma-login-manager syslinux soraos-desktop-meta sora-agent sora-desk sora-desk-bridge calamares soraos-installer arch-install-scripts; do
        if grep -qx "$required" < <(printf '%s\n' "${pkgs[@]}"); then
            note "required package $required"
        else
            bad "missing required package $required"
        fi
    done
else
    echo "  skip    pacman not available"
fi

echo "== kernel wiring =="
mkinitcpio_conf="iso/airootfs/etc/mkinitcpio.conf.d/archiso.conf"
if [[ -f "$mkinitcpio_conf" ]] && grep -q 'HOOKS=.*\barchiso\b' "$mkinitcpio_conf"; then
    note "initramfs includes the archiso hook"
else
    bad "missing $mkinitcpio_conf or its archiso HOOKS entry (ISO will not find its root)"
fi
if grep -REq 'vmlinuz-linux([^-]|$)' iso/efiboot iso/syslinux; then
    bad "boot config references vmlinuz-linux (non-LTS)"
else
    note "boot configs do not reference the non-LTS kernel"
fi
if grep -Rq 'vmlinuz-linux-lts' iso/efiboot iso/syslinux; then
    note "boot configs reference vmlinuz-linux-lts"
else
    bad "boot configs do not reference vmlinuz-linux-lts"
fi
if grep -Rq 'initramfs-linux-lts.img' iso/efiboot iso/syslinux; then
    note "boot configs reference the LTS initramfs"
else
    bad "boot configs do not reference the LTS initramfs"
fi

default_entry="$(awk '/^default /{print $2; exit}' iso/efiboot/loader/loader.conf)"
if [[ -f "iso/efiboot/loader/entries/$default_entry" ]]; then
    note "loader default $default_entry exists"
else
    bad "loader default $default_entry is missing"
fi

for f in iso/efiboot/loader/entries/*.conf iso/syslinux/*.cfg; do
    if grep -q '%KERNEL_PARAMS%' "$f"; then
        note "$f applies kernel params"
    else
        bad "$f does not reference %KERNEL_PARAMS%"
    fi
done

echo "== initramfs =="
# Installed systems can have a LUKS root. That layout only boots when the
# initramfs carries the `encrypt` hook ahead of `filesystems`, because
# mkinitcpio executes hooks in array order and Calamares writes
# "cryptdevice=... root=/dev/mapper/..." onto the kernel command line.
#
# This is checked behaviourally by sourcing the drop-in with realistic HOOKS.
# A grep for the word "encrypt" cannot catch an ordering mistake, which is the
# actual failure mode.
mkinitcpio_dropin="packages/soraos-defaults/files/etc/mkinitcpio.conf.d/10-soraos.conf"
if [[ -f "$mkinitcpio_dropin" ]]; then
    note "$mkinitcpio_dropin exists"
else
    bad "missing $mkinitcpio_dropin (an encrypted install will not boot)"
fi

encrypt_hook_order_ok() {
    local base="$1"
    local -a hooks
    read -r -a hooks <<<"$base"
    (
        HOOKS=("${hooks[@]}")
        # shellcheck disable=SC1090
        source "$mkinitcpio_dropin"
        local hook seen=0
        for hook in "${HOOKS[@]}"; do
            [[ "$hook" == encrypt ]] && seen=1
            [[ "$hook" == filesystems && "$seen" -eq 0 ]] && exit 1
        done
        [[ "$seen" -eq 1 ]] || exit 1
    )
}

if [[ -f "$mkinitcpio_dropin" ]]; then
    for base in \
        "base udev autodetect microcode modconf kms keyboard keymap consolefont block filesystems fsck" \
        "base udev autodetect modconf block filesystems" \
        "base udev block filesystems"; do
        if encrypt_hook_order_ok "$base"; then
            note "encrypt precedes filesystems for: $base"
        else
            bad "drop-in does not place encrypt before filesystems for: $base"
        fi
    done

    if (
        HOOKS=(base udev encrypt block filesystems fsck)
        before="${HOOKS[*]}"
        # shellcheck disable=SC1090
        source "$mkinitcpio_dropin"
        [[ "${HOOKS[*]}" == "$before" ]]
    ); then
        note "drop-in leaves an existing encrypt hook where the admin put it"
    else
        bad "drop-in duplicates or relocates an existing encrypt hook"
    fi

    if (
        HOOKS=(base udev microcode modconf memdisk archiso archiso_loop_mnt block filesystems keyboard)
        before="${HOOKS[*]}"
        # shellcheck disable=SC1090
        source "$mkinitcpio_dropin"
        [[ "${HOOKS[*]}" == "$before" ]]
    ); then
        note "drop-in leaves the live archiso HOOKS untouched"
    else
        bad "drop-in modifies the archiso live HOOKS; the ISO would stop finding its root"
    fi
fi

if grep -q "'soraos-defaults'" packages/soraos-desktop-meta/PKGBUILD; then
    note "desktop meta installs soraos-defaults"
else
    bad "soraos-desktop-meta must depend on soraos-defaults or installed systems lose the initramfs hook"
fi

echo "== live boot behavior =="
# mkarchiso writes /etc/machine-id as "uninitialized", which makes
# systemd-firstboot prompt on the console and can block the graphical target.
kparams_var="kernel_params_$arch"
if [[ -n "${!kparams_var:-}" ]] && grep -qw 'systemd.firstboot=no' <<<"${!kparams_var}"; then
    note "$kparams_var disables systemd-firstboot"
else
    bad "$kparams_var must contain systemd.firstboot=no"
fi
firstboot_mask="iso/airootfs/etc/systemd/system/systemd-firstboot.service"
if [[ "$(readlink -- "$firstboot_mask" 2>/dev/null)" == "/dev/null" ]]; then
    note "systemd-firstboot.service is masked"
else
    bad "$firstboot_mask must be a symlink to /dev/null"
fi

echo "== pacman config =="
if grep -q '^\[core\]' iso/pacman.conf; then
    note "core repo enabled"
else
    bad "core repo missing"
fi
if grep -q '^\[extra\]' iso/pacman.conf; then
    note "extra repo enabled"
else
    bad "extra repo missing"
fi
if grep -q '\[soraos\]' scripts/build.sh \
    && grep -q 'SigLevel = Never' scripts/build.sh; then
    note "build config adds the local soraos repo"
else
    bad "scripts/build.sh does not add the local soraos repo"
fi
if grep -q 'pacman-key --populate soraos' iso/airootfs/etc/systemd/system/pacman-init.service; then
    note "pacman-init trusts the soraos keyring"
else
    bad "pacman-init does not populate the soraos keyring"
fi
if grep -q '/usr/lib/soraos/write-release' iso/airootfs/usr/local/bin/soraos-airootfs-setup \
    && grep -q '/usr/lib/soraos/add-repo' iso/airootfs/usr/local/bin/soraos-airootfs-setup; then
    note "live setup applies the package-owned release/repo helpers"
else
    bad "live setup does not apply the release/repo helpers (pacstrap -N skips .install)"
fi

echo "== local repo =="
for pkg in "${local_pkgs[@]}"; do
    if [[ -f "packages/$pkg/PKGBUILD" ]]; then
        note "package source $pkg"
    else
        bad "missing packages/$pkg/PKGBUILD"
    fi
done
for script in scripts/build-repo.sh scripts/gen-test-key.sh scripts/publish-mirror.sh; do
    if [[ -x "$script" ]]; then
        note "$script is executable"
    else
        bad "$script is missing or not executable"
    fi
done
keyring_file="packages/soraos-keyring/files/usr/share/pacman/keyrings/soraos.gpg"
if [[ -s "$keyring_file" ]]; then
    note "public repo keyring is present"
else
    bad "missing $keyring_file (run scripts/gen-test-key.sh)"
fi
mirrorlist="packages/soraos-mirrorlist/files/etc/pacman.d/soraos-mirrorlist"
if [[ -f "$mirrorlist" ]] && grep -q '^Server = ' "$mirrorlist"; then
    note "soraos mirrorlist has a server entry"
else
    bad "missing or empty $mirrorlist"
fi
if grep -Fq "Server = https://mochi-sora.github.io/SoraOfficialWebsite/repo/\$arch" "$mirrorlist" \
    && grep -Fq "Server = file:///opt/soraos/repo/\$arch" "$mirrorlist"; then
    note "soraos mirrorlist has the hosted and local servers"
else
    bad "$mirrorlist must list the hosted mirror and the on-medium fallback"
fi
for path in \
    packages/soraos-release/files/usr/lib/soraos/write-release \
    packages/soraos-release/files/usr/lib/soraos/add-repo \
    packages/soraos-release/files/usr/share/libalpm/hooks/soraos-release.hook \
    packages/soraos-release/files/usr/share/libalpm/hooks/soraos-repo.hook \
    packages/soraos-release/soraos-release.install \
    packages/sora-desk/files/SoraDesk.desktop \
    packages/sora-desk/sora-desk.install; do
    if [[ -f "$path" ]]; then
        note "$path"
    else
        bad "missing $path"
    fi
done
for product in sora-agent sora-desk sora-desk-bridge; do
    if grep -q "'$product'" packages/soraos-desktop-meta/PKGBUILD; then
        note "desktop meta includes $product"
    else
        bad "packages/soraos-desktop-meta/PKGBUILD does not depend on $product"
    fi
done
if grep -q 'build --no-bundle' packages/sora-desk/PKGBUILD; then
    note "SoraDesk uses the Tauri production build"
else
    bad "SoraDesk must build with 'tauri build --no-bundle', not bare cargo"
fi
if grep -q 'websockets>=15,<18' packages/sora-desk-bridge/PKGBUILD; then
    note "bridge websockets guard is the tested Arch version"
else
    bad "bridge websockets guard is missing; verify the v2 smoke suite before changing it"
fi
if grep -qx 'soraos-desktop-meta' iso/packages.x86_64 \
    && grep -qx 'sora-agent' iso/packages.x86_64 \
    && grep -qx 'sora-desk' iso/packages.x86_64 \
    && grep -qx 'sora-desk-bridge' iso/packages.x86_64; then
    note "live image installs the SoraOS product packages"
else
    bad "iso/packages.x86_64 does not install SoraAgent/SoraDesk"
fi

if grep -qx 'calamares' iso/packages.x86_64 \
    && grep -qx 'soraos-installer' iso/packages.x86_64; then
    note "live image installs the M3 installer"
else
    bad "iso/packages.x86_64 does not install calamares/soraos-installer"
fi
if grep -qx 'os-prober' iso/packages.x86_64; then
    note "live image installs os-prober for alongside/replace detection"
else
    bad "iso/packages.x86_64 must install os-prober or alongside/replace are hidden"
fi

echo "== installer =="
for path in \
    packages/soraos-installer/files/etc/calamares/settings.conf \
    packages/soraos-installer/files/etc/calamares/modules/welcome.conf \
    packages/soraos-installer/files/etc/calamares/modules/partition.conf \
    packages/soraos-installer/files/etc/calamares/modules/users.conf \
    packages/soraos-installer/files/etc/calamares/modules/bootloader.conf \
    packages/soraos-installer/files/etc/calamares/modules/services-systemd.conf \
    packages/soraos-installer/files/etc/calamares/modules/initcpio.conf \
    packages/soraos-installer/files/etc/calamares/modules/pacstrap.conf \
    packages/soraos-installer/files/etc/calamares/modules/soraos-notes.conf \
    packages/soraos-installer/files/etc/calamares/modules/profile.conf \
    packages/soraos-installer/files/etc/calamares/modules/flatpaks.conf \
    packages/soraos-installer/files/etc/calamares/modules/profile-post.conf \
    packages/soraos-installer/files/usr/lib/soraos/installer/pacstrap \
    packages/soraos-installer/files/usr/lib/soraos/installer/detect-hardware \
    packages/soraos-installer/files/usr/lib/soraos/installer/profile-post \
    packages/soraos-installer/files/usr/lib/soraos/installer/bin/xdg-open \
    packages/soraos-installer/files/usr/lib/soraos/installer/flatpak-catalog.tsv \
    packages/soraos-installer/files/usr/lib/soraos/installer/profiles/gaming/rootfs/etc/sysctl.d/99-soraos-gaming.conf \
    packages/soraos-installer/files/usr/lib/soraos/installer/profiles/gaming/rootfs/etc/MangoHud.conf \
    packages/soraos-installer/files/usr/lib/soraos/installer/profiles/gaming/rootfs/etc/gamemode.ini \
    packages/soraos-installer/files/usr/lib/soraos/installer/profiles/gaming/rootfs/etc/systemd/zram-generator.conf \
    packages/soraos-installer/files/usr/lib/soraos/installer/profiles/productivity/rootfs/etc/skel/Documents/Notes/Welcome.md \
    packages/soraos-installer/files/usr/lib/soraos/installer/profiles/productivity-dev/rootfs/etc/skel/.config/zed/settings.json \
    packages/soraos-installer/files/usr/bin/soraos-installer \
    packages/soraos-installer/files/usr/share/applications/soraos-installer.desktop \
    packages/soraos-installer/files/usr/share/calamares/branding/soraos/branding.desc \
    packages/soraos-installer/files/usr/share/calamares/branding/soraos/stylesheet.qss \
    packages/soraos-installer/files/usr/share/calamares/branding/soraos/show.qml \
    packages/soraos-installer/files/usr/share/calamares/branding/soraos/soraos-notes.qml \
    packages/soraos-installer/files/usr/share/calamares/branding/soraos/logo.png \
    packages/soraos-installer/files/usr/share/calamares/branding/soraos/welcome.png \
    packages/soraos-installer/files/usr/share/calamares/branding/soraos/background.png \
    packages/soraos-release/files/etc/sudoers.d/05-soraos \
    packages/soraos-release/files/usr/share/licenses/soraos-release/LICENSE; do
    if [[ -e "$path" ]]; then
        note "$path"
    else
        bad "missing $path"
    fi
done
if [[ -x packages/soraos-installer/files/usr/lib/soraos/installer/pacstrap \
    && -x packages/soraos-installer/files/usr/lib/soraos/installer/detect-hardware \
    && -x packages/soraos-installer/files/usr/lib/soraos/installer/profile-post \
    && -x packages/soraos-installer/files/usr/lib/soraos/installer/bin/xdg-open \
    && -x packages/soraos-installer/files/usr/bin/soraos-installer ]]; then
    note "installer scripts are executable"
else
    bad "installer scripts must be executable"
fi
if grep -q 'installer_bin=/usr/lib/soraos/installer/bin' packages/soraos-installer/files/usr/bin/soraos-installer \
    && grep -q 'SORAOS_INSTALLER_USER=' packages/soraos-installer/files/usr/bin/soraos-installer \
    && grep -q 'runuser -u' packages/soraos-installer/files/usr/lib/soraos/installer/bin/xdg-open; then
    note "installer hands links and documents to the desktop session user"
else
    bad "installer must open links as the session user (root browsers refuse to start)"
fi
if grep -q '^branding: soraos$' packages/soraos-installer/files/etc/calamares/settings.conf \
    && grep -q 'shellprocess@pacstrap' packages/soraos-installer/files/etc/calamares/settings.conf; then
    note "Calamares settings select SoraOS branding and the pacstrap job"
else
    bad "Calamares settings do not select SoraOS branding or shellprocess@pacstrap"
fi
if grep -q '^kernel: linux-lts$' packages/soraos-installer/files/etc/calamares/modules/initcpio.conf; then
    note "Calamares rebuilds the linux-lts initramfs"
else
    bad "Calamares initcpio module is not pinned to linux-lts"
fi
if grep -q 'pacstrap -C' packages/soraos-installer/files/usr/lib/soraos/installer/pacstrap \
    && grep -q 'soraos-desktop-meta' packages/soraos-installer/files/usr/lib/soraos/installer/pacstrap \
    && grep -q 'systemctl set-default graphical.target' packages/soraos-installer/files/usr/lib/soraos/installer/pacstrap; then
    note "installer pacstraps the SoraOS meta package set"
else
    bad "installer pacstrap job is missing the SoraOS meta package or graphical target"
fi
if grep -Fq "Server = file:///opt/soraos/repo/\$arch" packages/soraos-installer/files/usr/lib/soraos/installer/pacstrap \
    && grep -Fq "Server = https://mochi-sora.github.io/SoraOfficialWebsite/repo/\$arch" packages/soraos-installer/files/usr/lib/soraos/installer/pacstrap; then
    note "installer prefers the on-medium SoraOS repository"
else
    bad "installer must prefer file:///opt/soraos/repo/\$arch over the hosted mirror"
fi
if grep -q '^    inetutils$' packages/soraos-installer/files/usr/lib/soraos/installer/pacstrap; then
    note "installer includes inetutils (hostname)"
else
    bad "installer package set does not include inetutils"
fi
if grep -q 'soraos-installer.desktop' iso/airootfs/usr/local/bin/soraos-airootfs-setup; then
    note "live desktop gets the installer launcher"
else
    bad "live setup does not install the installer launcher on the desktop"
fi
if grep -Fq 'install -Dm440 "$startdir/files/etc/sudoers.d/05-soraos"' packages/soraos-release/PKGBUILD; then
    note "sudoers drop-in is installed with mode 0440"
else
    bad "soraos-release PKGBUILD must install the sudoers drop-in with mode 0440"
fi

if grep -q "'calamares'" packages/soraos-installer/PKGBUILD; then
    note "soraos-installer depends on the Calamares framework"
else
    bad "soraos-installer PKGBUILD does not depend on calamares"
fi

if grep -q 'INSTALL_CONFIG=ON' packages/calamares/PKGBUILD \
    && grep -q "'python'" packages/calamares/PKGBUILD; then
    note "Calamares is built with its default configs and Python modules"
else
    bad "Calamares PKGBUILD must install default configs and depend on python"
fi
if grep -qE '^[[:space:]]+packagechooser$' packages/calamares/PKGBUILD; then
    bad "Calamares PKGBUILD still skips the packagechooser module"
else
    note "Calamares builds the packagechooser view module"
fi

settings="packages/soraos-installer/files/etc/calamares/settings.conf"
if grep -q 'notesqml@soraos-notes' "$settings" \
    && grep -q 'packagechooser@profile' "$settings" \
    && grep -q 'packagechooser@flatpaks' "$settings" \
    && grep -q 'shellprocess@profile-post' "$settings"; then
    note "Calamares sequence includes notes, profile, optional apps, and profile-post"
else
    bad "Calamares settings.conf is missing the notes/profile/optional-app steps"
fi
if grep -q 'AGPL-3.0-only' packages/soraos-installer/files/usr/share/calamares/branding/soraos/soraos-notes.qml \
    && grep -q 'discord.gg/s8W6JfBSMH' packages/soraos-installer/files/usr/share/calamares/branding/soraos/soraos-notes.qml \
    && grep -q 'x.com/mochi_sora' packages/soraos-installer/files/usr/share/calamares/branding/soraos/soraos-notes.qml \
    && grep -q 'reddit.com/user/Mochi-Sora' packages/soraos-installer/files/usr/share/calamares/branding/soraos/soraos-notes.qml; then
    note "installer notes page carries the license and contact links"
else
    bad "installer notes page is missing license or contact links"
fi
profile_conf="packages/soraos-installer/files/etc/calamares/modules/profile.conf"
if grep -q '^mode: required$' "$profile_conf" && grep -q '^method: legacy$' "$profile_conf"; then
    for profile in gaming productivity productivity-dev productivity-creative plain-arch; do
        if grep -q "id: $profile$" "$profile_conf"; then
            note "installer profile $profile is present"
        else
            bad "installer profile $profile is missing from profile.conf"
        fi
    done
else
    bad "profile.conf must be a required single-selection legacy packagechooser"
fi
flatpaks_conf="packages/soraos-installer/files/etc/calamares/modules/flatpaks.conf"
catalog="packages/soraos-installer/files/usr/lib/soraos/installer/flatpak-catalog.tsv"
flatpaks_ok=1
while IFS=$'\t' read -r id category app; do
    [[ -n "$id" && "$id" != \#* ]] || continue
    if ! grep -q "id: $id$" "$flatpaks_conf"; then
        bad "optional Flatpak id $id is missing from flatpaks.conf"
        flatpaks_ok=0
    fi
done < "$catalog"
if ((flatpaks_ok)); then
    note "optional Flatpak catalog and page are in sync"
fi
if grep -q '/usr/lib/soraos/installer/detect-hardware' packages/soraos-installer/files/usr/lib/soraos/installer/pacstrap \
    && grep -q 'FLATPAK_SYSTEM_DIR' packages/soraos-installer/files/usr/lib/soraos/installer/pacstrap \
    && grep -q 'install-profile' packages/soraos-installer/files/usr/lib/soraos/installer/pacstrap \
    && grep -q '\[multilib\]' packages/soraos-installer/files/usr/lib/soraos/installer/pacstrap; then
    note "installer pacstrap handles hardware, profiles, multilib, and Flathub"
else
    bad "installer pacstrap is missing hardware/profile/multilib/Flatpak handling"
fi
if grep -q 'nvidia-open-lts' packages/soraos-installer/files/usr/lib/soraos/installer/detect-hardware \
    && grep -q 'intel-ucode' packages/soraos-installer/files/usr/lib/soraos/installer/detect-hardware \
    && grep -q 'amd-ucode' packages/soraos-installer/files/usr/lib/soraos/installer/detect-hardware \
    && grep -q 'fwupd' packages/soraos-installer/files/usr/lib/soraos/installer/detect-hardware; then
    note "installer hardware detection covers GPU, CPU, microcode, and firmware tools"
else
    bad "installer hardware detection is missing GPU/CPU/firmware packages"
fi
if cmp -s LICENSE packages/soraos-release/files/usr/share/licenses/soraos-release/LICENSE; then
    note "soraos-release ships the current SoraOS license"
else
    bad "packages/soraos-release/files/usr/share/licenses/soraos-release/LICENSE is stale"
fi
if grep -qF 'install -Dm644 "$startdir/files/usr/share/licenses/soraos-release/LICENSE"' packages/soraos-release/PKGBUILD; then
    note "soraos-release PKGBUILD installs the license file"
else
    bad "soraos-release PKGBUILD must install the license file"
fi

echo "== dock and island =="
layout="packages/soraos-branding/files/usr/share/plasma/look-and-feel/org.soraos.desktop/contents/layouts/org.kde.plasma.desktop-layout.js"
if [[ -f "$layout" ]] \
    && grep -q 'org.kde.plasma.kicker' "$layout" \
    && ! grep -q 'org.kde.plasma.kickoff' "$layout" \
    && grep -q 'org.kde.plasma.icontasks' "$layout" \
    && grep -q 'lengthMode = "fit"' "$layout" \
    && grep -q 'applications:firefox.desktop' "$layout" \
    && grep -q 'applications:org.kde.dolphin.desktop' "$layout" \
    && grep -q 'applications:systemsettings.desktop' "$layout" \
    && grep -q 'applications:org.kde.konsole.desktop' "$layout" \
    && grep -q 'writeConfig("icon", "soraos-moon")' "$layout"; then
    note "SoraOS look-and-feel defines the centered dock with the Application Menu (Kicker), default pinned apps, and Moon launcher icon"
else
    bad "SoraOS dock layout is missing or not configured"
fi
if grep -q 'org.kde.plasma.systemtray' "$layout" 2>/dev/null; then
    bad "dock layout must not include the system tray"
else
    note "dock layout drops the system tray (notifications live in the island)"
fi
if cmp -s branding/soraos-moon.svg packages/soraos-branding/files/usr/share/icons/hicolor/scalable/apps/soraos-moon.svg \
    && cmp -s branding/soraos-moon.svg packages/soraos-branding/files/usr/share/pixmaps/soraos-moon.svg; then
    note "Moon launcher icon is installed from the branding source"
else
    bad "branding/soraos-moon.svg is missing or not installed in the icon paths"
fi
if [[ -f branding/sora-face.svg ]] \
    && grep -q 'branding/sora-face.svg -o "$face_dir/.face.icon"' scripts/build-branding.sh \
    && [[ -s packages/soraos-branding/files/etc/skel/.face.icon ]]; then
    note "full-bleed SoraOS avatar source renders .face.icon without transparent margins"
else
    bad "branding/sora-face.svg must render .face.icon as a full-bleed avatar"
fi
glass_theme="packages/soraos-branding/files/usr/share/plasma/desktoptheme/soraos-glass"
if [[ -f "$glass_theme/metadata.json" ]] \
    && grep -q '^FallbackTheme=default$' "$glass_theme/plasmarc" \
    && grep -q 'opacity:0.42' "$glass_theme/translucent/widgets/panel-background.svg" \
    && ! grep -q 'opacity:0.85' "$glass_theme/translucent/widgets/panel-background.svg" \
    && grep -q '^name=soraos-glass$' packages/soraos-branding/files/etc/xdg/plasmarc \
    && grep -q '^name=soraos-glass$' packages/soraos-branding/files/etc/skel/.config/plasmarc \
    && grep -q '^name=soraos-glass$' packages/soraos-branding/files/usr/share/plasma/look-and-feel/org.soraos.desktop/contents/defaults; then
    note "soraos-glass Plasma theme provides the translucent frozen-glass dock background"
else
    bad "soraos-glass Plasma theme is missing or not selected as the default theme"
fi
kwinrc="packages/soraos-branding/files/etc/xdg/kwinrc"
if [[ -f "$kwinrc" ]] \
    && grep -q '^blurEnabled=true$' "$kwinrc" \
    && grep -q '^magiclampEnabled=true$' "$kwinrc" \
    && grep -q '^wobblywindowsEnabled=true$' "$kwinrc" \
    && grep -q '^Settings=Custom$' "$kwinrc" \
    && grep -q '^Stiffness=9$' "$kwinrc" \
    && grep -q '^StopVelocity=0.0005$' "$kwinrc" \
    && grep -q '^StopAcceleration=0.0005$' "$kwinrc"; then
    note "KWin defaults enable frozen-glass blur, Magic Lamp, and jelly Wobbly Windows with low stop thresholds"
else
    bad "SoraOS kwinrc must enable blur, magic lamp, and smoothly settling wobbly windows"
fi
if grep -q 'wobblywindowsEnabled=true' packages/soraos-branding/files/usr/share/plasma/look-and-feel/org.soraos.desktop/contents/defaults \
    && grep -q 'StopVelocity=0.0005' packages/soraos-branding/files/usr/share/plasma/look-and-feel/org.soraos.desktop/contents/defaults \
    && grep -q 'AnimationDurationFactor=1' packages/soraos-branding/files/etc/skel/.config/kdeglobals; then
    note "SoraOS look-and-feel carries the animation and wobbly-window defaults"
else
    bad "SoraOS look-and-feel defaults are missing the animation or wobbly-window settings"
fi

for path in \
    packages/soraos-island/PKGBUILD \
    packages/soraos-island/app/CMakeLists.txt \
    packages/soraos-island/app/main.cpp \
    packages/soraos-island/app/qml/Main.qml \
    packages/soraos-island/files/etc/xdg/autostart/soraos-island.desktop \
    packages/soraos-island/files/usr/share/applications/soraos-island.desktop \
    packages/soraos-island/files/usr/lib/soraos/island/thunderbird-calendar; do
    if [[ -e "$path" ]]; then
        note "$path"
    else
        bad "missing $path"
    fi
done
if [[ -x packages/soraos-island/files/usr/lib/soraos/island/thunderbird-calendar ]]; then
    note "Thunderbird calendar helper is executable"
else
    bad "Thunderbird calendar helper must be executable"
fi
if grep -q 'layer-shell-qt' packages/soraos-island/PKGBUILD \
    && grep -q 'qt6-websockets' packages/soraos-island/PKGBUILD \
    && grep -q 'qt6-declarative' packages/soraos-island/PKGBUILD \
    && grep -q 'kwindowsystem' packages/soraos-island/PKGBUILD \
    && grep -q 'KF6WindowSystem' packages/soraos-island/app/CMakeLists.txt \
    && grep -q 'enableBlurBehind' packages/soraos-island/app/main.cpp \
    && grep -q '#8C182233' packages/soraos-island/app/qml/IslandPanel.qml \
    && grep -q '\bLayerShellQt' packages/soraos-island/app/CMakeLists.txt; then
    note "soraos-island builds as a Qt6 LayerShellQt app with frozen-glass blur and translucent panel"
else
    bad "soraos-island PKGBUILD/CMakeLists is missing the Qt6 LayerShellQt or glass setup"
fi
if grep -q 'soraos-island' packages/soraos-desktop-meta/PKGBUILD \
    && grep -qx 'soraos-island' iso/packages.x86_64; then
    note "soraos-island is installed by the desktop meta package and the live image"
else
    bad "soraos-island is not wired into soraos-desktop-meta and iso/packages.x86_64"
fi
for pkg in discord thunderbird openssh firewalld ddcutil i2c-tools wl-clipboard; do
    if grep -q "^[[:space:]]*$pkg$" packages/soraos-installer/files/usr/lib/soraos/installer/pacstrap; then
        note "all profiles install $pkg"
    else
        bad "base profile package list is missing $pkg"
    fi
done
if grep -q 'firewalld.service' packages/soraos-installer/files/etc/calamares/modules/services-systemd.conf \
    || grep -q 'firewalld.service' packages/soraos-installer/files/usr/lib/soraos/installer/pacstrap; then
    bad "firewalld must stay disabled by default"
else
    note "firewalld stays disabled by default (status-only in the island)"
fi

echo "== live image =="
for path in \
    packages/soraos-branding/files/etc/plasmalogin.conf \
    iso/airootfs/etc/sudoers.d/10-sora-live \
    iso/airootfs/etc/pacman.d/hooks/90-soraos-setup.hook \
    iso/airootfs/usr/local/bin/soraos-airootfs-setup \
    iso/airootfs/etc/systemd/system/pacman-init.service \
    iso/airootfs/etc/systemd/system/systemd-firstboot.service \
    iso/airootfs/etc/systemd/system/etc-pacman.d-gnupg.mount \
    iso/airootfs/etc/systemd/system/livecd-talk.service \
    iso/airootfs/usr/local/bin/livecd-sound \
    packages/soraos-branding/files/usr/share/wallpapers/SoraOS/metadata.json \
    packages/soraos-branding/files/usr/share/wallpapers/SoraOS/contents/images/3840x2160.png \
    packages/soraos-branding/files/usr/share/color-schemes/SoraOS.colors \
    packages/soraos-branding/files/usr/share/plasma/look-and-feel/org.soraos.desktop/metadata.json \
    iso/syslinux/splash.png; do
    if [[ -e "$path" ]]; then
        note "$path"
    else
        bad "missing $path"
    fi
done

if grep -q '^User=sora$' iso/airootfs/usr/local/bin/soraos-airootfs-setup; then
    note "live Plasma Login Manager autologins sora"
else
    bad "live setup does not write the plasmalogin autologin"
fi
if grep -q '^Session=plasma.desktop$' iso/airootfs/usr/local/bin/soraos-airootfs-setup; then
    note "live Plasma session selected"
else
    bad "live setup does not select plasma.desktop"
fi

plm_image="$(sed -n 's|^Image=file://||p' packages/soraos-branding/files/etc/plasmalogin.conf | head -1)"
if [[ -n "$plm_image" && -f "packages/soraos-branding/files$plm_image" ]] \
    && grep -Fq "Image=file://$plm_image" iso/airootfs/usr/local/bin/soraos-airootfs-setup; then
    note "greeter wallpaper is shared by the package and the live setup: $plm_image"
else
    bad "greeter wallpaper missing from soraos-branding or the live setup: ${plm_image:-unset}"
fi
if ! grep -q '^\[Autologin\]' packages/soraos-branding/files/etc/plasmalogin.conf; then
    note "installed greeter does not autologin"
else
    bad "soraos-branding must not autologin an installed system"
fi

laf_id="$(sed -n 's/.*"Id": "\([^"]*\)".*/\1/p' \
    packages/soraos-branding/files/usr/share/plasma/look-and-feel/org.soraos.desktop/metadata.json | head -1)"
if [[ -n "$laf_id" ]] && grep -q "LookAndFeelPackage=$laf_id" packages/soraos-branding/files/etc/skel/.config/kdeglobals; then
    note "skel selects look-and-feel $laf_id"
else
    bad "skel look-and-feel does not match the installed package (${laf_id:-unset})"
fi

color_scheme="packages/soraos-branding/files/usr/share/color-schemes/SoraOS.colors"
if grep -q '^ColorScheme=SoraOS$' "$color_scheme" \
    && grep -q '^ColorScheme=SoraOS$' packages/soraos-branding/files/etc/skel/.config/kdeglobals \
    && grep -q '^ColorScheme=SoraOS$' packages/soraos-branding/files/usr/share/plasma/look-and-feel/org.soraos.desktop/contents/defaults; then
    note "skel and look-and-feel select the SoraOS color scheme"
else
    bad "SoraOS color scheme is not selected in skel and look-and-feel"
fi
if grep -q '^AccentColor=122,162,247$' packages/soraos-branding/files/etc/skel/.config/kdeglobals \
    && grep -q '^AccentColor=122,162,247$' packages/soraos-branding/files/usr/share/plasma/look-and-feel/org.soraos.desktop/contents/defaults; then
    note "accent color is the SoraPlatform blue"
else
    bad "accent color is not 122,162,247 in skel and look-and-feel"
fi

if grep -q 'NOPASSWD' iso/airootfs/etc/sudoers.d/10-sora-live; then
    note "live sudo is passwordless"
else
    bad "live sudoers entry is missing NOPASSWD"
fi

if grep -q -- '-s /bin/bash sora' iso/airootfs/usr/local/bin/soraos-airootfs-setup; then
    note "live user creation hook present"
else
    bad "live user creation hook missing"
fi

echo "== branding =="
if cmp -s branding/sora-mark.svg packages/soraos-branding/files/usr/share/icons/hicolor/scalable/apps/soraos.svg \
    && cmp -s branding/sora-mark.svg packages/soraos-branding/files/usr/share/pixmaps/soraos.svg; then
    note "installed icons match branding/sora-mark.svg"
else
    bad "installed icons are stale; run scripts/build-branding.sh"
fi
if grep -q 'C 690 245' branding/sora-mark.svg; then
    note "SoraPlatform S mark in use"
else
    bad "branding/sora-mark.svg is not the SoraPlatform S mark"
fi
if grep -RqI 'M11 17h11v13h20V17h11v30H42V39H22v8H11V17Z' branding packages iso/airootfs; then
    bad "website placeholder H mark is still present"
else
    note "placeholder H mark is gone"
fi
if grep -RqI '#e789a0' branding packages iso/airootfs iso/syslinux README.md; then
    bad "old pink palette (#e789a0) is still present"
else
    note "branding uses the SoraPlatform palette"
fi
if grep -q 'ANSI_COLOR="38;2;122;162;247"' packages/soraos-release/files/usr/share/soraos/os-release; then
    note "os-release accent is platform blue"
else
    bad "os-release ANSI_COLOR is not the platform blue"
fi
if [[ -f packages/soraos-branding/files/etc/motd ]] \
    && ! grep -q 'Live session' packages/soraos-branding/files/etc/motd; then
    note "installed motd is not live-session specific"
else
    bad "packages/soraos-branding/files/etc/motd must not contain live-session text"
fi
if grep -q 'Live session' iso/airootfs/usr/local/bin/soraos-airootfs-setup \
    && grep -q 'passwordless sudo' iso/airootfs/usr/local/bin/soraos-airootfs-setup; then
    note "live setup writes the live-session motd"
else
    bad "live setup does not write the live-session motd"
fi

echo "== file_permissions =="
for path in "${!file_permissions[@]}"; do
    if [[ -e "iso/airootfs$path" ]]; then
        note "$path"
    else
        bad "file_permissions entry has no file: $path"
    fi
done
# mkarchiso uses --no-preserve=mode when copying airootfs, so anything executed
# directly by systemd or the shell needs an explicit mode here.
for path in /usr/local/bin/livecd-sound /usr/local/bin/soraos-airootfs-setup; do
    if [[ "${file_permissions[$path]:-}" == *:755 ]]; then
        note "$path is executable in the image"
    else
        bad "$path must be listed as 0:0:755 in file_permissions"
    fi
done
# mkarchiso sources the profile inside a function. Verify the array survives
# that scope instead of being shadowed by a `declare -A` in profiledef.sh.
if (
    declare -A file_permissions=()
    _load_profiledef() { . iso/profiledef.sh; }
    _load_profiledef
    ((${#file_permissions[@]} > 0))
); then
    note "file_permissions survives function-scoped sourcing"
else
    bad "file_permissions is function-local; use a plain assignment in profiledef.sh"
fi

echo "== build integrity =="
if [[ -f packaging/makepkg.conf ]]; then
    note "packaging/makepkg.conf pins the build toolchain"
else
    bad "missing packaging/makepkg.conf; packages would inherit the build host's flags"
fi
if grep -q "^PKGEXT='.pkg.tar.zst'" packaging/makepkg.conf 2>/dev/null; then
    note "pinned PKGEXT is .pkg.tar.zst"
else
    bad "packaging/makepkg.conf must pin PKGEXT to .pkg.tar.zst"
fi
if grep -q '^DLAGENTS=' packaging/makepkg.conf \
    && grep -q 'https::' packaging/makepkg.conf; then
    note "makepkg config declares the https download agent"
else
    bad "packaging/makepkg.conf must define DLAGENTS with https support"
fi
if grep -q '^VCSCLIENTS=' packaging/makepkg.conf; then
    note "makepkg config declares VCS clients"
else
    bad "packaging/makepkg.conf must define VCSCLIENTS"
fi
if grep -q 'makechrootpkg' scripts/build-repo.sh \
    && grep -q 'SORAOS_BUILD_ENGINE' scripts/build-repo.sh \
    && grep -q 'packaging/makepkg.conf' scripts/build-repo.sh; then
    note "build-repo.sh can build in a clean chroot with the pinned config"
else
    bad "build-repo.sh must build in a devtools chroot using packaging/makepkg.conf"
fi
if grep -q 'install_chroot_packages' scripts/build-repo.sh \
    && grep -q '/root/.soraos-pkg' scripts/build-repo.sh; then
    note "chroot packages are staged outside the bind-mounted package cache"
else
    bad "build-repo.sh must stage chroot packages outside /var/cache/pacman/pkg"
fi
if grep -q 'sanitize_chroot_pacman_conf' scripts/build-repo.sh; then
    note "build chroot pacman config is kept parseable by arch-nspawn"
else
    bad "build-repo.sh must remove the chroot-only [soraos] include after installs"
fi
if grep -q '/etc/locale.conf' scripts/build-repo.sh \
    && grep -q '/etc/vconsole.conf' scripts/build-repo.sh \
    && grep -q '/etc/calamares/\*' scripts/build-repo.sh; then
    note "chroot package installs override the base locale and Calamares configs"
else
    bad "build-repo.sh must allow soraos-release and soraos-installer to replace their base configs"
fi
nodeps_scope="$(sed -n '/^NODEPS_PACKAGES=(/,/^)/p' scripts/build-repo.sh)"
if [[ "$nodeps_scope" == *soraos-desktop-meta* && "$nodeps_scope" != *sora-desk* ]]; then
    note "chroot --nodeps is limited to the metapackage"
else
    bad "NODEPS_PACKAGES must list only soraos-desktop-meta"
fi
if grep -q 'SORAOS_REBUILD_REPO' scripts/build.sh \
    && grep -q 'soraos.db.tar.gz' scripts/build.sh; then
    note "ISO builds reuse an existing signed repository"
else
    bad "build.sh must reuse an existing repo unless SORAOS_REBUILD_REPO=1"
fi
if grep -q 'archive_superseded' scripts/build-repo.sh && grep -q 'repo/archive' scripts/build-repo.sh; then
    note "superseded packages are archived for downgrades"
else
    bad "build-repo.sh does not keep superseded packages"
fi

echo "== build order =="
build_order="$(sed -n '/^PACKAGES=(/,/^)/p' scripts/build-repo.sh | tr -s '[:space:]' ' ')"
missing_order=()
while IFS= read -r dir; do
    name="${dir%/}"
    name="${name##*/}"
    [[ " $build_order " == *" $name "* ]] || missing_order+=("$name")
done < <(find packages -mindepth 1 -maxdepth 1 -type d | sort)
if ((${#missing_order[@]})); then
    bad "packages not in the PACKAGES build order: ${missing_order[*]}"
else
    note "every packages/* directory is in the build order"
fi

echo "== mirror publication =="
if grep -Fq 'mv -f "$staged" "$TARGET/$db"' scripts/publish-mirror.sh; then
    note "the database is swapped by rename instead of being deleted first"
else
    bad "publish-mirror.sh must rename the staged database into place"
fi
copy_line="$(grep -n 'copying packages' scripts/publish-mirror.sh | head -1 | cut -d: -f1)"
swap_line="$(grep -n 'swapping \$db' scripts/publish-mirror.sh | head -1 | cut -d: -f1)"
if [[ -n "$copy_line" && -n "$swap_line" && "$copy_line" -lt "$swap_line" ]]; then
    note "packages are published before the database"
else
    bad "publish-mirror.sh must publish packages before the database"
fi

echo "== scripts =="
while IFS= read -r script; do
    if head -n 1 "$script" | grep -q '^#!.*python'; then
        if python3 -c 'import sys; compile(open(sys.argv[1]).read(), sys.argv[1], "exec")' "$script"; then
            note "python syntax $script"
        else
            bad "python syntax $script"
        fi
    elif bash -n "$script"; then
        note "bash -n $script"
    else
        bad "bash -n $script"
    fi
done < <(find scripts iso/airootfs/usr/local/bin packages \
    \( -path '*/pkg' -o -path '*/src' \) -prune -o \
    -type f \( -name '*.sh' -o -name '*.install' -o -name 'soraos-airootfs-setup' \
       -o -name 'livecd-sound' -o -name 'soraos-installer' -o -path '*/usr/lib/soraos/*' \) -print | sort)

if command -v shellcheck >/dev/null 2>&1; then
    while IFS= read -r script; do
        if shellcheck -x "$script"; then
            note "shellcheck $script"
        else
            bad "shellcheck $script"
        fi
    done < <(find scripts packages \
        \( -path '*/pkg' -o -path '*/src' -o -path '*/soraos-island/files/*' \) -prune -o \
        -type f \( -name '*.sh' -o -name 'soraos-installer' -o -path '*/usr/lib/soraos/*' \) -print | sort)
else
    echo "  skip    shellcheck not installed"
fi

echo
if ((fail)); then
    echo "Profile check FAILED." >&2
    exit 1
fi
echo "Profile check passed."
