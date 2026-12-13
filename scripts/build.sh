#!/usr/bin/env bash
# Build the SoraOS live ISO.
#
# archiso 92+ can build unprivileged using user namespaces, so this script does
# not require root when mkarchiso is installed on the host. If mkarchiso is not
# available it can fall back to a privileged archlinux container.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
PROFILE="$ROOT/iso"
WORK="$ROOT/work"
OUT="$ROOT/out"
ENGINE="auto"
REPO_DIR="$ROOT/repo/x86_64"
STAGED_REPO="$PROFILE/airootfs/opt/soraos/repo"

usage() {
    cat <<'EOF'
usage: scripts/build.sh [options]

options:
  --container   build inside an archlinux container (podman/docker)
  --host        build with the host's mkarchiso (default when available)
  -h, --help    show this help
EOF
}

while (($#)); do
    case "$1" in
        --container) ENGINE="container" ;;
        --host) ENGINE="host" ;;
        -h|--help) usage; exit 0 ;;
        *) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
    shift
done

die() { echo "error: $*" >&2; exit 1; }

# Stable timestamps make the ISO label/version reproducible for a given commit.
if [[ -z "${SOURCE_DATE_EPOCH:-}" ]]; then
    if git -C "$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        # A fresh repo can be inside a work tree but still have no commits.
        SOURCE_DATE_EPOCH="$(git -C "$ROOT" log -1 --format=%ct 2>/dev/null || date +%s)"
    else
        SOURCE_DATE_EPOCH="$(date +%s)"
    fi
fi
export SOURCE_DATE_EPOCH

[[ -f "$PROFILE/profiledef.sh" ]] || die "missing $PROFILE/profiledef.sh"
[[ -f "$PROFILE/packages.x86_64" ]] || die "missing $PROFILE/packages.x86_64"

mkdir -p "$OUT" "$ROOT/.cache/pacman/pkg"

# M2b: stage a signed [soraos] repository. Reuse an existing repository so a
# chroot-built repo is not silently replaced by a host build during an ISO
# build. Use SORAOS_REBUILD_REPO=1 to force a rebuild, or SORAOS_SKIP_REPO=1
# to skip the repo step entirely.
if [[ "${SORAOS_SKIP_REPO:-0}" == "1" ]]; then
    :
elif [[ -f "$REPO_DIR/soraos.db.tar.gz" && "${SORAOS_REBUILD_REPO:-0}" != "1" ]]; then
    echo "Using existing $REPO_DIR (run make repo or sudo make repo-chroot to refresh)."
else
    "$ROOT/scripts/build-repo.sh"
fi
[[ -f "$REPO_DIR/soraos.db.tar.gz" ]] || die "missing $REPO_DIR/soraos.db.tar.gz; run make repo or sudo make repo-chroot"

rm -rf "$STAGED_REPO"
mkdir -p "$STAGED_REPO"
cp -a "$REPO_DIR" "$STAGED_REPO/"
cleanup_staged_repo() { rm -rf "$STAGED_REPO"; }
trap cleanup_staged_repo EXIT

# Local packages are rebuilt with the same filename. Drop cached copies so
# pacman cannot reuse an older build whose checksum no longer matches the DB.
find "$ROOT/.cache/pacman/pkg" -maxdepth 1 -type f \
    \( -name 'soraos-*.pkg.tar.zst*' -o -name 'sora-agent-*.pkg.tar.zst*' \
       -o -name 'sora-desk-*.pkg.tar.zst*' -o -name 'python-questionary-*.pkg.tar.zst*' \
       -o -name 'calamares-*.pkg.tar.zst*' \) \
    -delete

# Rootless builds cannot write the host's /var/cache/pacman/pkg. Give mkarchiso
# a build-only pacman config with a repo-local cache.
BUILD_PACMAN_CONF="$ROOT/.cache/pacman.conf"
sed "/^\[options\]/a CacheDir = $ROOT/.cache/pacman/pkg" \
    "$PROFILE/pacman.conf" >"$BUILD_PACMAN_CONF"
# The build host does not trust the local test key; build-repo.sh verifies
# every package and the database signature. The live system uses Required.
printf '\n[soraos]\nSigLevel = Never\nServer = file://%s\n' \
    "$REPO_DIR" >>"$BUILD_PACMAN_CONF"

# The container sees the checkout under /build, not at the host path.
CONTAINER_PACMAN_CONF="$ROOT/.cache/pacman-container.conf"
cp "$PROFILE/pacman.conf" "$CONTAINER_PACMAN_CONF"
printf '\n[soraos]\nSigLevel = Never\nServer = file:///build/repo/x86_64\n' \
    >>"$CONTAINER_PACMAN_CONF"

# Never silently reuse a stale work directory: mkarchiso's -r only removes a
# work directory it created itself.
if [[ -e "$WORK" ]]; then
    if [[ -O "$WORK" ]]; then
        echo "Removing stale $WORK..."
        if ! rm -rf -- "$WORK" 2>/dev/null; then
            # A failed unprivileged build can leave root-owned files inside the
            # userns. Remove them through a fresh mapping instead of asking for
            # real root.
            unshare --map-auto --map-root-user rm -rf -- "$WORK"
        fi
    else
        die "$WORK exists and is not owned by you. Check 'findmnt' for stale
bind mounts, then remove it with sudo before building."
    fi
fi

run_container() {
    local engine
    if command -v podman >/dev/null 2>&1; then
        engine=podman
    elif command -v docker >/dev/null 2>&1; then
        engine=docker
    else
        die "no container engine found; install archiso or podman/docker"
    fi

    echo "Building in an archlinux container with $engine..."
    "$engine" run --rm --privileged \
        --security-opt label=disable \
        -e SOURCE_DATE_EPOCH="$SOURCE_DATE_EPOCH" \
        -v "$ROOT:/build:Z" \
        -w /build \
        docker.io/archlinux:latest \
        bash -lc '
            set -euo pipefail
            pacman -Syu --noconfirm --needed archiso
            mkarchiso -v -r -C /build/.cache/pacman-container.conf -w /build/work -o /build/out /build/iso
        '
}

run_host() {
    command -v mkarchiso >/dev/null 2>&1 || die \
        "mkarchiso not found. Install it with: sudo pacman -S --needed archiso"

    if ((EUID == 0)); then
        echo "warning: building as root; archiso recommends an unprivileged build" >&2
    elif ! unshare --map-auto --map-root-user -- true >/dev/null 2>&1; then
        die "user namespaces are unavailable; rerun as root or use --container"
    fi

    if command -v pacman >/dev/null 2>&1; then
        echo "archiso: $(pacman -Q archiso 2>/dev/null || echo 'unknown')"
    fi

    mkarchiso -v -r -C "$BUILD_PACMAN_CONF" -w "$WORK" -o "$OUT" "$PROFILE" </dev/null
}

case "$ENGINE" in
    container) run_container ;;
    host) run_host ;;
    auto)
        if command -v mkarchiso >/dev/null 2>&1; then
            run_host
        elif command -v podman >/dev/null 2>&1 || command -v docker >/dev/null 2>&1; then
            run_container
        else
            die "mkarchiso not found. Install it with: sudo pacman -S --needed archiso
(or install podman/docker and rerun with --container)"
        fi
        ;;
esac

iso="$(find "$OUT" -maxdepth 1 -name 'soraos-*.iso' -printf '%T@ %p\n' | sort -nr | head -1 | cut -d' ' -f2-)"
if [[ -n "$iso" ]]; then
    (cd "$OUT" && sha256sum "$(basename "$iso")" > "$(basename "$iso").sha256")
    echo
    echo "Built: $iso"
    echo "SHA256: $(cut -d' ' -f1 "$iso.sha256")"

    # Signing the checksum, not the ISO: the checksum file is the small,
    # human-verifiable artifact, and signing it keeps the release key off the
    # multi-gigabyte download path. Use a RELEASE key here, never the [soraos]
    # package key — package signing and release signing are different trust
    # stores (see docs/secureboot.md).
    if [[ -n "${SORAOS_RELEASE_KEYID:-}" ]]; then
        release_gnupg="${SORAOS_RELEASE_GNUPGHOME:-$HOME/.gnupg}"
        if GNUPGHOME="$release_gnupg" gpg --batch --yes \
            --local-user "$SORAOS_RELEASE_KEYID" \
            --detach-sign --no-armor "$iso.sha256"; then
            echo "Signed: $iso.sha256.sig (key $SORAOS_RELEASE_KEYID)"
        else
            echo "error: could not sign $iso.sha256 with $SORAOS_RELEASE_KEYID" >&2
            echo "       a passphrase-protected release key needs a gpg-agent with" >&2
            echo "       the key unlocked; the ISO itself is still usable." >&2
        fi
    else
        echo
        echo "Note: the checksum is unsigned. Set SORAOS_RELEASE_KEYID (and"
        echo "      SORAOS_RELEASE_GNUPGHOME if needed) to publish a verifiable"
        echo "      release artifact."
    fi
fi
