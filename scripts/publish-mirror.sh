#!/usr/bin/env bash
# Publish the signed repository to a static mirror directory.
#
# The default target is the SoraOfficialWebsite GitHub Pages checkout. The
# script dereferences the repo-add symlinks so the mirror works over plain HTTP
# (GitHub Pages does not serve symlinked files).
#
# Publication order matters: packages are copied first and the database is
# swapped last, through a rename. A client that syncs while this runs therefore
# sees either the old database with the old packages, or the new database with
# packages that are already in place. It can never see a database that points
# at a package which has not been copied yet.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_DIR="$ROOT/repo/x86_64"
TARGET="${SORAOS_MIRROR_DIR:-$ROOT/../SoraOfficialWebsite/repo/x86_64}"
GNUPGHOME="${SORAOS_GNUPGHOME:-$ROOT/repo/keys/gnupg}"
export GNUPGHOME

die() { echo "error: $*" >&2; exit 1; }
log() { printf '==> %s\n' "$*"; }

[[ -f "$REPO_DIR/soraos.db.tar.gz" ]] || die "missing $REPO_DIR/soraos.db.tar.gz; run make repo"
[[ -f "$REPO_DIR/soraos.db.tar.gz.sig" ]] || die "repository database is unsigned"
[[ -n "${TARGET//\//}" && "$TARGET" != "/" ]] || die "refusing to use $TARGET as the mirror root"
[[ ! -e "$TARGET" || -d "$TARGET" ]] || die "$TARGET exists and is not a directory"

verify_repo_dir() {
    local dir="$1"
    gpg --batch --verify "$dir/soraos.db.sig" "$dir/soraos.db"
    gpg --batch --verify "$dir/soraos.files.sig" "$dir/soraos.files"
    local package
    for package in "$dir"/*.pkg.tar.zst; do
        [[ -e "$package" ]] || continue
        gpg --batch --verify "$package.sig" "$package"
    done
}

# Verify the source before copying anything.
log "verifying the signed repository in $REPO_DIR"
verify_repo_dir "$REPO_DIR"

mkdir -p "$TARGET"

# Drop staging files left behind by an interrupted or failed publish, so they
# never get committed into the website repository.
cleanup_staged() {
    rm -f "$TARGET"/.soraos.db.* "$TARGET"/.soraos.files.*
    return 0
}
trap cleanup_staged EXIT
cleanup_staged

# 1. Packages first. Existing files are replaced in place, which is safe: the
#    published database still describes the previous set.
log "copying packages"
for package in "$REPO_DIR"/*.pkg.tar.zst; do
    [[ -e "$package" ]] || continue
    cp -Lf "$package" "$TARGET/"
    cp -Lf "$package.sig" "$TARGET/"
done

# 2. The database last, staged and then renamed. rename(2) is atomic on the
#    same filesystem, so a reader sees the old file or the new one, never a
#    partially written one.
for db in soraos.db soraos.files; do
    staged="$TARGET/.$db.$$"
    log "swapping $db"
    cp -L "$REPO_DIR/$db" "$staged"
    cp -L "$REPO_DIR/$db.sig" "$staged.sig"
    gpg --batch --verify "$staged.sig" "$staged"
    chmod 0644 "$staged" "$staged.sig"
    mv -f "$staged" "$TARGET/$db"
    # The signature follows immediately; a client that fetches in between
    # retries on the next -Sy, which is why the window is kept to one rename.
    mv -f "$staged.sig" "$TARGET/$db.sig"
done

# 3. Remove only packages the new database no longer references, after the
#    swap. Anything still reachable from the published database is kept.
log "pruning superseded packages"
keep=$'\n'
for package in "$REPO_DIR"/*.pkg.tar.zst; do
    [[ -e "$package" ]] || continue
    keep+="${package##*/}"$'\n'
done
for package in "$TARGET"/*.pkg.tar.zst; do
    [[ -e "$package" ]] || continue
    name="${package##*/}"
    if [[ "$keep" != *$'\n'"$name"$'\n'* ]]; then
        rm -f "$package" "$package.sig"
    fi
done

# 4. Re-verify the published copy, including the dereferenced database files.
log "verifying the published copy in $TARGET"
verify_repo_dir "$TARGET"

echo "Published signed repository to: $TARGET"
echo "Commit and push that directory with the website repository."
echo
echo "GitHub Pages caches aggressively (about ten minutes) and sends no"
echo "Cache-Control override for .db files, so 'pacman -Syy' immediately after"
echo "a publish can still see the previous database. Retry before reporting a bug."
