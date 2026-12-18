#!/usr/bin/env bash
# Build the SoraOS packages, sign them, and refresh the local repository.
#
# Release builds run inside a clean devtools chroot: the compiler flags come
# from packaging/makepkg.conf, and dependencies are installed into the chroot
# rather than borrowed from the build host. The result therefore depends on the
# PKGBUILDs and that configuration file, not on what happens to be installed on
# the machine running the build.
#
# Set SORAOS_BUILD_ENGINE=host for quick iteration. That path is not suitable
# for a published repository: it links against the host's libraries and only
# warns when a dependency is missing.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_DIR="$ROOT/repo/x86_64"
STAGE_DIR="$ROOT/repo/.staging/x86_64"
ARCHIVE_DIR="$ROOT/repo/archive"
CHROOT_DIR="${SORAOS_CHROOT_DIR:-$ROOT/repo/.chroot}"
MAKEPKG_CONF="$ROOT/packaging/makepkg.conf"
GNUPGHOME="${SORAOS_GNUPGHOME:-$ROOT/repo/keys/gnupg}"
export GNUPGHOME
KEYID_FILE="$ROOT/repo/keys/keyid"

# Explicit build order: a package is built only after everything it needs from
# [soraos] exists, because a built package is installed into the chroot before
# the next one is attempted. The script refuses to run when a directory under
# packages/ is missing from this list, so a new package cannot be silently left
# out of the repository.
PACKAGES=(
    soraos-keyring
    soraos-mirrorlist
    soraos-defaults
    soraos-release
    soraos-branding
    soraos-island
    python-questionary
    sora-agent
    sora-desk-bridge
    sora-desk
    soraos-desktop-meta
    calamares
    soraos-installer
)

# Pure dependency sets. makepkg would insist on the entire desktop being
# installed in the build chroot before it would package a metapackage that
# installs nothing. Their contents are validated by the ISO build and by
# scripts/check-profile.sh instead.
NODEPS_PACKAGES=(
    soraos-desktop-meta
)

ENGINE="${SORAOS_BUILD_ENGINE:-auto}"

# Filled by collect_built; declared here so `set -u` is satisfied even when a
# build produces nothing.
declare -a BUILT=()

die() { echo "error: $*" >&2; exit 1; }
log() { printf '==> %s\n' "$*"; }

command -v makepkg >/dev/null 2>&1 || die "makepkg not found; install base-devel"
command -v repo-add >/dev/null 2>&1 || die "repo-add not found; install pacman"
command -v gpg >/dev/null 2>&1 || die "gpg not found; install gnupg"
[[ -f "$MAKEPKG_CONF" ]] || die "missing $MAKEPKG_CONF"
[[ -f "$KEYID_FILE" ]] || die "no signing key; run scripts/gen-test-key.sh first"
KEYID="$(cat "$KEYID_FILE")"

# Stable timestamps: makepkg folds SOURCE_DATE_EPOCH into the package build
# date, so the same input does not produce a different mtree on every run.
if [[ -z "${SOURCE_DATE_EPOCH:-}" ]]; then
    if git -C "$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        SOURCE_DATE_EPOCH="$(git -C "$ROOT" log -1 --format=%ct 2>/dev/null || date +%s)"
    else
        SOURCE_DATE_EPOCH="$(date +%s)"
    fi
fi
export SOURCE_DATE_EPOCH

# ---------------------------------------------------------------------------
# Engine selection
# ---------------------------------------------------------------------------
resolve_engine() {
    case "$ENGINE" in
        auto)
            if command -v makechrootpkg >/dev/null 2>&1 && [[ "$EUID" -eq 0 ]]; then
                ENGINE=chroot
            elif command -v makechrootpkg >/dev/null 2>&1; then
                echo "warning: chroot builds need root; falling back to a host build." >&2
                echo "         for a publishable repository run: sudo make repo-chroot" >&2
                ENGINE=host
            else
                echo "warning: devtools not installed; falling back to a host build." >&2
                echo "         install devtools and run: sudo make repo-chroot" >&2
                ENGINE=host
            fi
            ;;
        chroot)
            command -v makechrootpkg >/dev/null 2>&1 \
                || die "SORAOS_BUILD_ENGINE=chroot needs makechrootpkg (install devtools)"
            command -v mkarchroot >/dev/null 2>&1 \
                || die "SORAOS_BUILD_ENGINE=chroot needs mkarchroot (install devtools)"
            ;;
        host) ;;
        *) die "unknown SORAOS_BUILD_ENGINE '$ENGINE' (use auto, chroot, or host)" ;;
    esac
}

# ---------------------------------------------------------------------------
# Chroot lifecycle
# ---------------------------------------------------------------------------
prepare_chroot() {
    if [[ -d "$CHROOT_DIR/root" ]]; then
        log "reusing build chroot $CHROOT_DIR"
    else
        log "creating build chroot $CHROOT_DIR (one-time, needs network)"
        mkdir -p "$CHROOT_DIR"
        # -M pins makepkg.conf inside the chroot. The pacman.conf is the host's
        # on purpose: that is devtools' documented behaviour, and it assumes the
        # build host does not have [testing] enabled.
        mkarchroot -M "$MAKEPKG_CONF" "$CHROOT_DIR/root" base-devel
    fi

    # A previous run may have left soraos-release's [soraos] include in the
    # chroot config. arch-nspawn parses that file on the host, where the chroot
    # mirrorlist does not exist, so strip it before the first arch-nspawn call.
    sanitize_chroot_pacman_conf

    # Re-apply the pinned configuration, so edits to packaging/makepkg.conf take
    # effect without recreating the chroot.
    install -Dm644 "$MAKEPKG_CONF" "$CHROOT_DIR/root/etc/makepkg.conf"

    if [[ "${SORAOS_CHROOT_UPDATE:-1}" != "0" ]]; then
        log "updating the chroot package database"
        arch-nspawn "$CHROOT_DIR/root" pacman -Syu --noconfirm
    fi
}

# ---------------------------------------------------------------------------
# Build helpers
# ---------------------------------------------------------------------------
read_deps() {
    local dir="$1"
    (
        cd "$dir" || exit 1
        # shellcheck disable=SC1091
        source PKGBUILD
        printf '%s\n' "${depends[@]-}" "${makedepends[@]-}"
    ) | sed '/^[[:space:]]*$/d'
}

install_chroot_deps() {
    local -a wanted=()
    local dep base
    for dep in "$@"; do
        base="${dep%%[<>=]*}"
        # [soraos] packages are installed into the chroot as they are built.
        if [[ " ${PACKAGES[*]} " == *" $base "* ]]; then
            continue
        fi
        wanted+=("$base")
    done
    ((${#wanted[@]})) || return 0
    # depends and makedepends overlap; pacman rejects repeated targets.
    local -a unique=()
    mapfile -t unique < <(printf '%s\n' "${wanted[@]}" | awk '!seen[$0]++')
    arch-nspawn "$CHROOT_DIR/root" pacman -S --needed --noconfirm --asdeps "${unique[@]}"
}

install_chroot_packages() {
    local package name staged
    local -a overwrite=(
        --overwrite '/etc/locale.conf'
        --overwrite '/etc/vconsole.conf'
    )
    for package in "$@"; do
        name="${package##*/}"
        # arch-nspawn bind-mounts the host pacman cache over
        # /var/cache/pacman/pkg, so a package copied there is hidden. Stage it
        # under /root instead, which is not masked.
        staged="/root/.soraos-pkg/$name"
        install -Dm644 "$package" "$CHROOT_DIR/root$staged"
        local -a package_overwrite=("${overwrite[@]}")
        if [[ "$name" == soraos-installer-* ]]; then
            # soraos-installer intentionally replaces Calamares' default
            # settings and module configuration.
            package_overwrite+=(--overwrite '/etc/calamares/*')
        fi
        arch-nspawn "$CHROOT_DIR/root" pacman -U --noconfirm --asdeps \
            "${package_overwrite[@]}" "$staged"
        rm -f "$CHROOT_DIR/root$staged"
        sanitize_chroot_pacman_conf
    done
    rmdir "$CHROOT_DIR/root/root/.soraos-pkg" 2>/dev/null || true
}

sanitize_chroot_pacman_conf() {
    local conf
    for conf in "$CHROOT_DIR/root/etc/pacman.conf" "$CHROOT_DIR/build/etc/pacman.conf"; do
        [[ -f "$conf" ]] || continue
        # soraos-release appends an absolute Include that arch-nspawn parses on
        # the host, where the chroot mirrorlist does not exist. The build
        # chroot does not need the [soraos] repo; the live/installed systems
        # still get it from the package's post-install hook.
        sed -i '/^\[soraos\]$/,/^Include = \/etc\/pacman\.d\/soraos-mirrorlist$/d' "$conf"
        if grep -q '^\[soraos\]' "$conf"; then
            die "could not remove the chroot-only [soraos] repo from $conf"
        fi
    done
}

collect_built() {
    local pkgdir="$1"
    local -a produced=()
    mapfile -t produced < <(find "$pkgdir" -maxdepth 1 -name '*.pkg.tar.zst' -print | sort)
    ((${#produced[@]})) || die "no package was produced in $pkgdir"
    BUILT=()
    local f
    for f in "${produced[@]}"; do
        mv -f "$f" "$STAGE_DIR/"
        BUILT+=("$STAGE_DIR/${f##*/}")
    done
}

# makepkg keeps downloaded source archives in the package directory. If an
# upstream tag is re-cut or a checksum changes, makepkg reuses the stale archive
# and fails validation instead of downloading the new source. Every package
# here fetches its sources over the network, so drop cached archives first.
clear_cached_sources() {
    local pkgdir="$1"
    find "$pkgdir" -maxdepth 1 -type f \
        \( -name '*.tar.gz' -o -name '*.tar.xz' -o -name '*.tar.bz2' \
           -o -name '*.zip' -o -name '*.whl' \) -delete
}

build_chroot() {
    local name="$1"
    local pkgdir="$ROOT/packages/$name"
    local -a makepkg_args=()

    clear_cached_sources "$pkgdir"

    if [[ " ${NODEPS_PACKAGES[*]} " == *" $name "* ]]; then
        makepkg_args+=(--nodeps)
    fi

    log "building $name in the chroot"
    # makechrootpkg copies the package directory into a disposable copy of the
    # chroot, then moves the resulting package back into this directory.
    ( cd "$pkgdir" && makechrootpkg -c -r "$CHROOT_DIR" -l build -- "${makepkg_args[@]}" )

    collect_built "$pkgdir"
    # Install the package into the root chroot so dependent packages resolve it.
    install_chroot_packages "${BUILT[@]}"
}

build_host() {
    local name="$1"
    local pkgdir="$ROOT/packages/$name"
    # Host builds are iteration-only, and local [soraos] packages are not
    # installed on the host. Skip makepkg's dependency resolution so dependent
    # packages can build in sequence; build() still fails clearly if an
    # external toolchain is missing.
    local -a args=(--noconfirm --force --cleanbuild --clean --nodeps --config "$MAKEPKG_CONF")

    clear_cached_sources "$pkgdir"

    log "building $name on the host (not publishable)"
    ( cd "$pkgdir" && PKGDEST="$STAGE_DIR" makepkg "${args[@]}" )
}

# ---------------------------------------------------------------------------
# Repository rotation
# ---------------------------------------------------------------------------
# Packages are assembled in a staging directory and only replace repo/x86_64
# after every package has built, so a failure mid-run cannot destroy the
# repository the ISO build and the mirror still depend on.
prepare_stage() {
    rm -rf "$(dirname "$STAGE_DIR")"
    mkdir -p "$STAGE_DIR"
}

# Keep the last version of anything this build no longer produces, so a user
# can downgrade a broken [soraos] package with pacman -U.
archive_superseded() {
    [[ -d "$REPO_DIR" ]] || return 0
    mkdir -p "$ARCHIVE_DIR"
    local f base
    for f in "$REPO_DIR"/*.pkg.tar.zst; do
        [[ -e "$f" ]] || continue
        base="${f##*/}"
        if [[ ! -e "$STAGE_DIR/$base" ]]; then
            mv -f "$f" "$ARCHIVE_DIR/"
            [[ -e "$f.sig" ]] && mv -f "$f.sig" "$ARCHIVE_DIR/"
        fi
    done
}

commit_stage() {
    rm -rf "$REPO_DIR"
    mv "$STAGE_DIR" "$REPO_DIR"
}

# root builds leave root-owned artifacts behind, which breaks the next
# unprivileged run.
restore_ownership() {
    [[ -n "${SUDO_UID:-}" && -n "${SUDO_GID:-}" ]] || return 0
    local path
    # STAGE_DIR itself is moved into place by commit_stage; chown its parent so
    # the leftover repo/.staging directory does not block the next host build.
    for path in "$REPO_DIR" "$(dirname "$STAGE_DIR")" "$ARCHIVE_DIR" "$ROOT/repo/keys"; do
        [[ -e "$path" ]] && chown -R "$SUDO_UID:$SUDO_GID" "$path"
    done
    return 0
}
trap restore_ownership EXIT

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
for name in "${PACKAGES[@]}"; do
    [[ -f "$ROOT/packages/$name/PKGBUILD" ]] || die "missing packages/$name/PKGBUILD"
done
for dir in "$ROOT"/packages/*/; do
    name="${dir%/}"
    name="${name##*/}"
    if [[ " ${PACKAGES[*]} " != *" $name "* ]]; then
        die "packages/$name exists but is not in the build order list in scripts/build-repo.sh"
    fi
done

resolve_engine
log "build engine: $ENGINE"

stage_root="$(dirname "$STAGE_DIR")"
if [[ -e "$stage_root" && ! -O "$stage_root" && "$EUID" -ne 0 ]]; then
    die "$stage_root is not owned by you; run sudo make repo-chroot, or remove it with sudo"
fi

if [[ "$ENGINE" == chroot ]]; then
    prepare_chroot
fi

prepare_stage

for name in "${PACKAGES[@]}"; do
    pkgdir="$ROOT/packages/$name"

    if [[ "$ENGINE" == chroot ]]; then
        mapfile -t deps < <(read_deps "$pkgdir")
        ((${#deps[@]})) && install_chroot_deps "${deps[@]}"
        build_chroot "$name"
    else
        build_host "$name"
    fi
done

archive_superseded
commit_stage

mapfile -t packages < <(find "$REPO_DIR" -maxdepth 1 -name '*.pkg.tar.zst' -print | sort)
((${#packages[@]} > 0)) || die "no packages were built"

log "signing ${#packages[@]} packages with $KEYID"
for package in "${packages[@]}"; do
    gpg --batch --yes --local-user "$KEYID" --detach-sign --no-armor "$package"
done

repo-add --sign --key "$KEYID" "$REPO_DIR/soraos.db.tar.gz" "${packages[@]}"

for db in "$REPO_DIR/soraos.db.tar.gz" "$REPO_DIR/soraos.files.tar.gz"; do
    gpg --batch --verify "$db.sig" "$db"
done

echo
echo "Repository: $REPO_DIR"
printf '  %s\n' "${packages[@]##*/}"
if compgen -G "$ARCHIVE_DIR/*.pkg.tar.zst" >/dev/null; then
    echo
    echo "Superseded packages kept for downgrades: $ARCHIVE_DIR"
fi
