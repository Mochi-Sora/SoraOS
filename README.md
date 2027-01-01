<p align="center">
  <img src="branding/sora-mark.svg" alt="SoraOS" width="112">
</p>

<h1 align="center">SoraOS</h1>

<p align="center"><strong>An Arch-based KDE Plasma desktop that stays Arch underneath.</strong></p>

<p align="center">
  <a href="#status"><img src="https://img.shields.io/badge/status-M3%20implemented-7aa2f7" alt="Status M3 implemented"></a>
  <a href="https://archlinux.org/"><img src="https://img.shields.io/badge/base-Arch%20Linux-1793d1" alt="Arch Linux"></a>
  <a href="https://archlinux.org/packages/core/x86_64/linux-lts/"><img src="https://img.shields.io/badge/kernel-linux--lts-333" alt="linux-lts"></a>
  <a href="https://kde.org/plasma-desktop/"><img src="https://img.shields.io/badge/desktop-KDE%20Plasma-1d99f3" alt="KDE Plasma"></a>
  <a href="./LICENSE"><img src="https://img.shields.io/badge/license-AGPL--3.0--only-2ea44f" alt="AGPL-3.0-only"></a>
</p>

<p align="center">
  <a href="https://mochi-sora.github.io/SoraOfficialWebsite/">Website</a> ·
  <a href="https://github.com/Mochi-Sora">SoraPlatform</a> ·
  <a href="https://github.com/Mochi-Sora/SoraAgent">SoraAgent</a> ·
  <a href="https://github.com/Mochi-Sora/SoraDesk">SoraDesk</a> ·
  <a href="docs/testing.md">Testing</a> ·
  <a href="https://discord.gg/s8W6JfBSMH">Discord</a>
</p>

**SoraOS is the SoraPlatform desktop operating system: an Arch-based KDE Plasma system built as an archiso layer on the official Arch repositories and the `linux-lts` kernel.** It is not a fork. `sudo pacman -Syu` keeps working exactly as on Arch, while SoraPlatform adds branding, defaults, a signed `[soraos]` repository, SoraAgent, SoraDesk, and a package-based Calamares installer.

## At a glance

**It is**

- an archiso profile plus a thin product layer over Arch, not a rebuilt distro;
- Arch official repositories for the base, `linux-lts`, the graphics stack, and KDE Plasma 6;
- thirteen packages served from the signed `[soraos]` repository: branding, release, keyring,
  mirrorlist, initramfs defaults, desktop meta, the SoraOS dynamic island, SoraAgent, the
  SoraDesk bridge, SoraDesk, one Python dependency, the Calamares framework, and the SoraOS
  installer configuration;
- a live desktop with Plasma Login Manager autologin, NetworkManager, PipeWire, Bluetooth,
  Firefox, the core KDE apps, and a working SoraAgent → bridge → SoraDesk local stack;
- a package-based Calamares installer that installs a normal Arch system with the SoraOS
  package layer, GRUB, and the `linux-lts` kernel;
- BIOS and UEFI, x86_64, with a separate accessibility/speech boot entry;
- rebuildable from one checkout: `make check`, `make repo`, `make iso`, checksummed output.

**It is not**

- a fork of Arch or a pinned snapshot of its packages;
- a custom kernel, a second updater, or a parallel repository for core packages;
- a squashfs-copy installer — Calamares pacstraps the same repositories the live image uses;
- production-signed yet — the hosted mirror uses a development test key;
- Secure Boot ready yet — the ISO is unsigned until M4, and package signing is not boot signing.

**Best for**

- people who want an Arch/KDE live desktop with SoraOS defaults and branding;
- installing SoraOS on a real disk through Calamares;
- testing the SoraAgent and SoraDesk stack on a controlled, repairable live image;
- anyone who wants to audit, rebuild, or remix the ISO and package repository from one checkout.

## Start here

| You want to… | Go to |
| --- | --- |
| Build and boot the live ISO | [Build and test](#build-and-test) |
| See what each milestone includes | [Status](#status) |
| Run the acceptance checklist | [docs/testing.md](docs/testing.md) |
| Understand the design | [docs/architecture.md](docs/architecture.md) |
| Plan Secure Boot | [docs/secureboot.md](docs/secureboot.md) |
| Use the agent runtime | [SoraAgent](https://github.com/Mochi-Sora/SoraAgent) |
| Use the desktop client | [SoraDesk](https://github.com/Mochi-Sora/SoraDesk) |
| Ask a question | [Discord](https://discord.gg/s8W6JfBSMH) |

## Why SoraOS

- **Arch underneath, no fork.** Official packages and `pacman -Syu` remain the update path.
- **One product layer, real packages.** Branding and defaults ship through packages, not a pile of copied root files.
- **The products are in the OS.** SoraAgent, its bridge, and SoraDesk are installed and connected locally on the live image.
- **One protocol, one update path.** SoraDesk talks to SoraAgent over the bridge; SoraOS updates itself through pacman.
- **LTS kernel, no kernel build.** `linux-lts` comes from `core`; SoraOS never compiles a kernel.
- **A product layer, not a walled garden.** Branding and packages are additive, and every file is inspectable.

## Status

| Milestone | Scope | State |
|---|---|---|
| M0 | Repo skeleton, archiso 92 profile, build/test scripts | Done |
| M1 | Branded KDE Plasma live ISO on linux-lts | Done — UEFI, BIOS, and speech entry validated in QEMU |
| M2a | Signed local `[soraos]` repo, keyring, release, branding, desktop meta | Done — boot-validated in QEMU |
| M2b | SoraAgent/SoraDesk packages and a hosted signed mirror | Implemented — development mirror; production key pending |
| M3 | Calamares installer and installable system | Done — UEFI install and installed-system boot validated in QEMU |
| M4 | Secure Boot signing chain (optional), CI, release automation | Planned |

### What M1 delivers

- `linux-lts` only, with the archiso initramfs hooks intact and no custom kernel.
- KDE Plasma 6 with Plasma Login Manager and autologin to a live `sora` user.
- SoraOS branding: `os-release`, boot menus, the SoraOS Plasma color scheme, look-and-feel, wallpaper, icon, MOTD, and greeter wallpaper.
- NetworkManager, PipeWire, Bluetooth, Firefox, Dolphin, Konsole, Kate, Ark, Gwenview, Okular, and Flatpak.
- Live-medium behavior: 4 GiB CoW space, volatile journal, no suspend on lid close, pacman keyring initialized at boot, mirrors ready.
- BIOS and UEFI boot, including a separate speech/accessibility entry.

### What M2a adds

- Five package sources were added under `packages/`: `soraos-keyring`, `soraos-mirrorlist`,
  `soraos-release`, `soraos-branding`, and `soraos-desktop-meta`.
- `scripts/build-repo.sh` builds every package, signs each package and the
  repository database, refreshes `repo/x86_64`, and verifies the signatures.
- A live `[soraos]` repository at `file:///opt/soraos/repo/$arch`, trusted by
  `pacman-key` through `soraos-keyring`, with `SigLevel = Required DatabaseOptional`.
- `soraos-release` owns the identity files and the repository helpers. Its
  post-install hooks reapply `/etc/os-release`, `/etc/issue`, and `[soraos]`
  after filesystem or pacman upgrades.
- Branding and user defaults moved out of the airootfs overlay into
  `soraos-branding`; the live setup hook now only creates the live account and
  enables live services.

### What M2b adds

> The repository and current ISO carry `sora-agent` 0.6.4, `sora-desk` 0.3.7, and
> `sora-desk-bridge` 0.3.7. The versions below are the original M2b integration
> snapshot.

- `sora-agent` 0.4.1, built from the upstream release source, with the OpenAI,
  CLI, PDF, and questionary dependencies supplied by Arch packages. The
  release's `AGENT.md` framework primer is included in the wheel.
- `sora-desk` 0.2.6, built natively from the Tauri source with
  `tauri build --no-bundle`, so the binary embeds the production frontend and
  links against the Arch WebKitGTK stack. The package's check phase runs the
  version-consistency check.
- `sora-desk-bridge` 0.2.6, the `sora-desktop` bridge, built against Arch's
  `websockets` 17 after the upstream `<17` guard was verified against the full
  bridge smoke suite.
- `python-questionary` 2.1.1, because the interactive `sora setup` wizard needs
  it and it is not in the official repositories.
- A hosted, signed mirror at
  `https://mochi-sora.github.io/SoraOfficialWebsite/repo/$arch`, published by
  `scripts/publish-mirror.sh`. The live system uses the HTTPS mirror first and
  the on-medium repository as an offline fallback.
- A `soraos-desktop-meta` package set that includes the products, plus pinned
  provider choices so the ISO build is non-interactive.
- Build hardening: non-interactive pacstrap, stale cached local packages are
  discarded, and unshare-owned stale work directories are cleaned safely.

### What M3 adds

- `calamares` 3.4.2, built from the upstream release source with Qt 6, KF 6,
  KPMcore, Python job modules, and the Arch `initcpio` / `initcpiocfg`
  modules. Calamares is not in the official Arch repositories, so it ships
  from `[soraos]`.
- `soraos-installer` 0.2.0: Calamares settings, module overrides, SoraOS
  branding, a live installer launcher, and the package-based install job.
- The wizard opens with a **License & Notes** page (AGPL-3.0-only with the
  creator's contact links; the full license ships at
  `/usr/share/licenses/soraos-release/LICENSE`), then offers five profiles:
  **Gaming**, **Productivity**, **Productivity — Dev**,
  **Productivity — Creative**, and **Plain old Arch**.
- Hardware detection runs for every profile: matching CPU microcode, NVIDIA
  open drivers on NVIDIA GPUs, Intel/AMD graphics helpers, and firmware and
  monitoring tools (`fwupd`, `lm_sensors`, `alsa-ucm-conf`, `thermald` on
  Intel, `qemu-guest-agent` in QEMU) are selected from the live hardware.
- Flathub is configured in the target for every profile. An optional-apps page
  offers profile-appropriate Flatpaks (Heroic Games Launcher, ProtonUp-Qt,
  Bottles, OnlyOffice, Zotero, Slack, Zoom, Postman, DBeaver, Blender), and the
  installer only installs selections that match the chosen profile.
- Every profile installs `discord`, `thunderbird`, `openssh`, `firewalld`
  (installed but disabled by default; the island shows status only), `ddcutil`,
  `i2c-tools` with `i2c-dev` loaded at boot, and `wl-clipboard`. These live in
  the base package list so any profile can auto-connect to SoraAgent over SSH,
  receive desktop notifications, and use the island.
- The desktop shell replaces the default panel with a centered, floating bottom
  dock and adds the SoraOS Dynamic Island:
  - `soraos-branding` 0.2.0 ships a Plasma look-and-feel layout with the
    classic **Application Menu** (Kicker) on the far left and an icons-only task
    manager whose default pinned apps are Firefox, Dolphin, System Settings,
    and Konsole. The launcher uses the purple Moon icon (`soraos-moon`). There
    is no system tray. The layout applies only to fresh Plasma profiles, so
    existing user layouts are left untouched.
  - `soraos-glass` is a Breeze-derived Plasma theme whose translucent panel
    background lowers the tint to 42% (with a light top rim) so the KWin blur
    and frost noise actually show through as frozen glass; `/etc/xdg/plasmarc`
    and the look-and-feel defaults select it. The full-bleed `sora-face.svg`
    renders `.face.icon` without transparent margins so circular user avatars
    in the menu header have no white gaps on the four sides.
  - `/etc/xdg/kwinrc` also enables KWin's Magic Lamp minimize animation and
    Wobbly Windows with custom jelly parameters. The Wobbly Windows stop
    thresholds are lowered to `0.0005` so a slowly returning window keeps its
    spring settle all the way to rest instead of snapping back to square.
  - `soraos-island` 0.1.1 is a standalone Qt 6 / LayerShellQt app at the top
    center of the primary display: an always-visible compact pill that expands
    on hover (click to pin), shows the clock in its header on every tab, and
    has an optional auto-hide-when-idle setting. It registers as the
    `org.freedesktop.Notifications` D-Bus server, so notifications become
    in-island toasts and stay in the bell list. Its translucent panel (about
    35–55% dark tint with a top sheen and icy rim) asks KWin for blur-behind and
    background contrast through KWindowEffects, giving it the same
    frozen-glass material as the dock.
  - Island tabs: **Now Playing** (MPRIS2 music and video with art, progress,
    seek, transport controls, and player switching), **Calendar** (month grid
    and selected-day events from local Thunderbird calendars, read-only,
    behind a first-run consent prompt and refreshed on boot), **SoraAgent**
    (streaming chat over the unified conversation, approvals, and attachments;
    reuses
    SoraDesk's saved profiles, token, and SSH key; defaults to the local
    bridge and auto-connects on boot), and **Controls** (Wi-Fi with password
    entry, Bluetooth scan/pair/connect, current clipboard plus an in-memory
    history that clears on reboot, internal backlight and external DDC/CI
    brightness, power profiles, and firewall status only).
- The install job runs in the live system and pacstraps the target from the
  same `[core]`, `[extra]`, and `[soraos]` repositories. It prefers the signed
  `[soraos]` repository staged on the live medium, so the installed SoraOS
  versions match the ISO; the hosted mirror is only a fallback. It prepares
  the target keyring, writes the target pacman configuration, and installs
  `soraos-desktop-meta`, the LTS kernel, GRUB, firmware, filesystem tools, and
  the base system.
- Calamares then creates the user in `wheel`, writes fstab, enables
  NetworkManager, Bluetooth, plasmalogin, and time sync, builds the
  `linux-lts` initramfs, and installs GRUB for BIOS or UEFI.
- The installed system is a normal Arch system: no Calamares, no
  `soraos-installer`, no archiso hook, and the same `[soraos]` repository and
  `pacman -Syu` update path.
- `soraos-defaults` owns the installed system's `HOOKS` and inserts the `encrypt` hook ahead
  of `filesystems`, so a LUKS1 install boots. Calamares' `initcpiocfg` module can only
  prepend or append a whole list and cannot express that position, so the hook order lives
  in a package instead of the installer configuration.
- `soraos-release` 0.2.0 adds the standard `%wheel` sudoers rule for installed
  users and ships the AGPL-3.0 license text; `soraos-branding` 0.2.0 adds the
  SoraOS greeter wallpaper for the installed Plasma Login Manager.
- `sora-agent` is updated to 0.6.4, which requires Python 3.11 or newer. 0.6.4
  tightens the system, identity/state/clock, specialist, scheduled,
  memory-consolidation, insight, wake, and judge prompts for token efficiency
  and makes `memory_recall` recommended before answering for earlier sessions,
  preferences, and ongoing work while still optional for self-contained tasks;
  session state remains a compact summary, not a transcript. It keeps 0.6.3's
  state-first context: `limits.max_turns` defaults to 1 (only the previous
  user/assistant exchange is replayed alongside the 4 KB state document), and
  older conversation is retrieved through `memory_recall` (7-day verbatim
  daily store plus consolidated long-term memory) instead of transcript
  compression. Config version 1 files carrying the old 40/80 turn defaults
  migrate to 1 on load (config version 2). It also keeps 0.6.2's FTS5 index
  optimization in `sora-memory optimize [--vacuum]`
  and 0.6.1's rebuilt CortexDB memory: LLM consolidation with curated memories and typed
  entities/relations, exact/near-duplicate upsert, durable conflict records,
  durable preference/decision/fact kinds, Louvain communities, LLM-judged
  insights, canonical-entity recall with typed graph facts and recall
  write-back, a shared `owner_id` principal, and idempotent legacy rebuild with
  legacy graph cleanup. It also keeps 0.6.0's hidden `Scheduled`
  check-in (silent periodic self-check with a read-only `calendar_list` +
  `memory_recall` allowlist that writes at most one message into the unified
  conversation), live `/reasoning` effort control with a config-watching
  provider resolver, stable Responses/Codex prompt caching with encrypted
  reasoning replay and cached/reasoning token accounting, stable session
  message IDs, and protocol 2.3.0 (`chat.options`, `chat.options.set`,
  `chat.edit`, `chat.options.updated`, `chat.message.edited`), with 0.5.13's
  Codex OAuth scope fix and device-code/paste sign-in plus 0.5.12–0.5.8's
  provider refresh, Responses API path, hardened `web_search`, and 0.3.7
  bridge pin remain included. `sora-desk` and `sora-desk-bridge` are now at
  0.3.7: a model/reasoning selector in the chat header, user-message editing
  after send or a stopped reply, and a reworked iOS/Android mobile UI (icon
  tab bar, bottom sheets, 360 px-safe layouts), building on 0.3.6's sanitized
  GitHub-flavoured Markdown rendering with Obsidian-style styling (the earlier
  validated M3 image carried 0.5.4 and 0.3.0). The M2b section records the
  original 0.4.1/0.2.6 integration.

### Known limitations in M3

- **The mirror is signed with a test key.** The public key is committed; the
  private key stays in `repo/keys/` and is ignored by git. Replace both with an
  offline production key before calling the repository public.
- **The hosted mirror is a development host.** It lives under the official
  website's GitHub Pages site for bootstrap convenience. Move it to a dedicated
  static host with release automation before a stable release.
- **Package signing is not Secure Boot signing.** It authenticates `[soraos]`
  packages to pacman; it does not make the ISO boot under Secure Boot.
- **SoraDesk and bridge update actions are not the SoraOS update path.**
  The 0.3.7 client speaks Sora Protocol v2 only (spec 2.3.0) and exposes **Update SoraAgent**
  and remote framework updates;
  on SoraOS these packages are rebuilt and updated with `sudo pacman -Syu`.
  The packaged client is rebuilt from source for each package release.
- **Validated in QEMU only so far.** The UEFI/BIOS live boot matrix, the
  live-session checklist, the UEFI Calamares install, the installed-system
  boot, SoraAgent, the bridge, and SoraDesk have been exercised in QEMU; real
  hardware and a BIOS install are the next validation steps.
- **The ISO is unsigned.** Secure Boot must stay off until the signing pipeline
  in [docs/secureboot.md](docs/secureboot.md) lands — the same situation as the
  official Arch ISO.
- **NVIDIA support uses the open kernel modules.** Hardware detection installs
  `nvidia-open-lts` on NVIDIA GPUs, which supports Turing and newer cards; older
  cards need a legacy driver that is not in the official repositories.
- **The installer requires network access for the Arch base.** The live ISO
  carries the signed `[soraos]` repository, but official Arch base and desktop
  packages are downloaded during installation. The installer prefers the
  on-medium `[soraos]` repository, so the installed SoraOS package versions
  match the ISO. Optional Flatpak apps and their runtimes are also downloaded
  from Flathub during installation; a failure is logged and does not abort the
  installation.
- **The installed bootloader is GRUB only.** The live ISO still uses
  systemd-boot; the installer deliberately installs GRUB so one path covers
  BIOS and UEFI.
- **The partition page does not offer LVM.** It supports erase, alongside, and
  manual partitioning, ext4/btrfs/xfs, and optional LUKS1 encryption. LUKS1 is
  chosen because GRUB in the official repositories does not support
  LUKS2 + Argon2id.
- **Calamares is built from upstream, not an official Arch package.** The
  framework is pinned to 3.4.2 and is rebuilt into `[soraos]` like the other
  SoraPlatform packages.
- **The live session is passwordless.** The installed user gets a real
  password and the standard `%wheel` sudoers rule; the live `sora` account is
  not a secure installed-system account.
- **NVIDIA proprietary drivers are not preinstalled.** Nouveau/Mesa works;
  users can install `nvidia-lts` after installation.
- **The dock and dynamic island are new.** They are covered by `make check` and
  offscreen rendering tests; interaction testing on real Plasma Wayland
  hardware is the next validation step. The island uses LayerShellQt on
  Wayland and falls back to an always-on-top window on X11.
- **The dock layout is only applied to fresh Plasma profiles.** Existing
  `plasma-org.kde.plasma.desktop-appletsrc` files are not rewritten on update;
  new installs and the live session get the centered dock.
- **Thunderbird calendar access is read-only and best-effort.** The island's
  helper reads local Thunderbird profile databases after the first-run consent
  prompt and degrades gracefully when no profile or calendar is found.
- **External DDC/CI brightness needs an active local session.** `ddcutil`
  grants `/dev/i2c-*` access through logind's `uaccess` udev rule, and the
  `i2c-dev` module loads at boot from `soraos-i2c.conf`.
- **The frozen-glass material needs compositing and KWin's Blur effect.** The
  island requests blur through KWin; on a compositor without blur support the
  translucent panels fall back to a dark translucent tint. A user-level
  `~/.config/kwinrc` still overrides the system defaults in `/etc/xdg/kwinrc`
  (including the Wobbly Windows stop thresholds that prevent snap-back).

## Build and test

Requirements: an Arch-based host (EndeavourOS is fine), `archiso` 92+, `devtools` for the
reproducible package build, and the package/build toolchain. SoraDesk is compiled from source,
so Rust, Node.js, npm, WebKitGTK, and GTK 3 are required. Calamares is also compiled from
source, so the Qt 6/KF 6 development stack, KPMcore, `yaml-cpp`, and `libpwquality` are
required. archiso 92 can build unprivileged through user namespaces, so the ISO build itself
does not need sudo.

```bash
# Refresh the sync database first; a stale database makes package downloads 404.
sudo pacman -Syu --needed archiso devtools qemu-desktop edk2-ovmf librsvg base-devel gnupg \
  rust nodejs npm python-build python-installer python-wheel python-setuptools \
  webkit2gtk-4.1 gtk3 cmake ninja extra-cmake-modules kcoreaddons kpmcore \
  libpwquality qt6-declarative qt6-svg qt6-tools qt6-translations yaml-cpp \
  layer-shell-qt kwindowsystem qt6-websockets python polkit hicolor-icon-theme
```

make deps                   # report what is installed
./scripts/gen-test-key.sh   # once: create the local TEST signing key
make check                  # static validation of the profile and packages
make repo                   # build, sign, and verify repo/x86_64 (host iteration)
sudo make repo-chroot       # same, in a clean chroot (publishable)
make iso                    # build out/soraos-YYYY.MM.DD-x86_64.iso
make run                    # boot the newest ISO in UEFI QEMU
make run-share              # same, sharing out/share with the guest
make run-install            # boot with a disposable qcow2 disk for installer tests
make run-bios               # boot the newest ISO in BIOS QEMU
make publish                # sync the signed repo to the website mirror
```

`make run-share` exposes `out/share` to the live guest over virtio-9p (set
`SHARE=/path` to choose another directory). Inside the guest:

```bash
sudo mkdir -p /mnt/host
sudo mount -t 9p -o trans=virtio,version=9p2000.L hostshare /mnt/host
```

Files written there appear in `out/share` on the host and vice versa.

The island sources can also be edited on macOS without a Linux Qt stack. With Homebrew Qt
(`brew install qtbase qtdeclarative qtwebsockets`), clangd resolves the Qt headers through the
macOS include paths in `packages/soraos-island/app/.clangd`. The Linux-only KF6WindowSystem and
layer-shell-qt headers are stubbed in `packages/soraos-island/app/ide-stubs/` for the editor
only; the stubs are not referenced by `CMakeLists.txt` and are never built.

`make run-install` creates `out/install-test.qcow2` (32 GiB, if missing) and
boots the ISO with it attached as a virtio disk, so the Calamares installer
can be exercised without touching a real disk. Override `DISK=/path` to use a
different image or block device.

`make repo` builds on the host and is meant for fast iteration: the packages link against
whatever is installed there. `make repo-chroot` builds every package inside a devtools chroot
with the pinned configuration in `packaging/makepkg.conf`, and is the only build that should
be published. It needs root for the chroot on first run (the chroot under `repo/.chroot` is
reused afterwards) and the script hands artifact ownership back to the invoking user.

`make iso` reuses an existing signed `repo/x86_64`; it only builds the repo
when none exists. This prevents a host build from silently replacing a
chroot-built repo during an ISO build. Run `sudo make repo-chroot` first, then
`make iso`. Use `SORAOS_REBUILD_REPO=1 make iso` to force a repo rebuild, or
`SORAOS_SKIP_REPO=1 make iso` to skip the repo step explicitly.
`make clean` removes `work/`, `out/`, and the generated `repo/x86_64`, but keeps
the test key so the next build can reuse it.

SoraDesk and Calamares are the slowest source builds. SoraDesk needs network
access for npm and crates.io, and its package check runs the client protocol
smoke suite before the package is produced. Calamares needs the Qt 6/KF 6
development packages and downloads its upstream release tarball.

The build host does not trust the test key, so the build-only pacman config uses
`SigLevel = Never` for `[soraos]`; `build-repo.sh` verifies every signature
separately. The live system uses `SigLevel = Required DatabaseOptional` and
trusts `soraos-keyring`.

`make iso` uses the host `mkarchiso`. If `archiso` is not installed, it can use
a privileged `archlinux` container instead:

```bash
./scripts/build.sh --container
```

Build artifacts are written to `out/`; `work/` is removed after a successful
build. The generated ISO gets a `.sha256` checksum automatically. To also
detached-sign the checksum with a release key, set `SORAOS_RELEASE_KEYID` (and
`SORAOS_RELEASE_GNUPGHOME` if the key is not in `~/.gnupg`); do not reuse the
`[soraos]` package key for this. The live-session acceptance checklist is in
[docs/testing.md](docs/testing.md).

## Repository and mirror

The `[soraos]` mirror is a static directory containing only signed artifacts:

```
repo/x86_64/
├── soraos.db, soraos.db.sig          # pacman database (dereferenced for HTTP)
├── soraos.files, soraos.files.sig
├── calamares-*.pkg.tar.zst(.sig)
├── sora-agent-*.pkg.tar.zst(.sig)
├── sora-desk-*.pkg.tar.zst(.sig)
├── sora-desk-bridge-*.pkg.tar.zst(.sig)
├── python-questionary-*.pkg.tar.zst(.sig)
└── soraos-*.pkg.tar.zst(.sig)
```

`scripts/publish-mirror.sh` verifies every signature before and after copying,
dereferences the `repo-add` symlinks, and writes into
`../SoraOfficialWebsite/repo/x86_64` by default. Set `SORAOS_MIRROR_DIR` to
publish to another static host checkout. Commit and push the website repository
afterward.

## Layout

```
SoraOS/
├── LICENSE                     # AGPL-3.0-only
├── README.md
├── Makefile                    # deps, check, repo, iso, publish, run, clean
├── branding/                   # SVG logo, wallpaper, and splash sources
├── docs/
│   ├── architecture.md         # layers, update model, package and mirror flow
│   ├── secureboot.md           # signing chain and key custody plan
│   └── testing.md              # boot matrix, repository, installer, and live checks
├── packaging/
│   └── makepkg.conf            # pinned build toolchain for the chroot build
├── packages/
│   ├── calamares/              # the installer framework, built from source
│   ├── python-questionary/     # setup-wizard dependency not in [extra]
│   ├── sora-agent/             # SoraAgent runtime and CLI
│   ├── sora-desk/              # native Tauri client, built from source
│   ├── sora-desk-bridge/       # sora-desktop WebSocket bridge
│   ├── soraos-branding/        # Plasma defaults, wallpapers, icons, MOTD
│   ├── soraos-defaults/        # initramfs hook defaults (the encrypt hook)
│   ├── soraos-desktop-meta/    # the KDE/desktop/product dependency set
│   ├── soraos-installer/       # Calamares config, branding, and pacstrap job
│   ├── soraos-island/          # Qt 6/LayerShellQt dynamic island and notifications
│   ├── soraos-keyring/         # committed public repository key
│   ├── soraos-mirrorlist/      # hosted + on-medium [soraos] servers
│   └── soraos-release/         # identity, pacman helpers, hooks, sudoers
├── repo/                       # generated repository and keys (gitignored)
├── iso/                        # the archiso profile
│   ├── airootfs/               # live-only files overlaid onto the root
│   ├── efiboot/                # systemd-boot entries and loader config
│   ├── syslinux/               # BIOS boot menu and splash
│   ├── packages.x86_64         # live image package set
│   ├── pacman.conf             # build-time pacman config
│   └── profiledef.sh           # ISO identity, bootmodes, permissions
└── scripts/
    ├── build.sh                # build the repo, then the ISO
    ├── build-branding.sh       # regenerate PNGs from SVG sources
    ├── build-repo.sh           # build, sign, and verify all packages
    ├── check-profile.sh        # static validation before a build
    ├── deps.sh                 # report build/test dependencies
    ├── gen-test-key.sh         # create the local TEST signing key
    ├── publish-mirror.sh       # stage the signed repository for the website
    └── test-qemu.sh            # boot the newest ISO in QEMU (optionally with a shared folder)
```

## Design rules

1. **Never fork core Arch packages.** SoraOS packages are additive.
2. **Never pin individual packages.** Either follow the official rolling repos or move the whole system to a tested snapshot. Partial upgrades break Arch.
3. **The ISO and the installed system share one package/repo definition.** The live image is not the installation source.
4. **The live image is a demo/rescue environment.** User data belongs on the installed system, not the CoW overlay.
5. **Build-time secrets never enter the image.** Package and Secure Boot private keys stay outside the profile and outside git; only the public keyring is committed.
6. **Package signing and boot signing are separate.** A signed `[soraos]` repository gives pacman authenticity; Secure Boot trust for the boot chain is a separate, optional milestone.
7. **Build the products from source for Arch.** Do not repackage a foreign distro binary into a rolling Arch system.
8. **The package manager owns updates.** Application self-updaters are not the supported path on SoraOS.
9. **The installer is package-based, not image-based.** Calamares installs from `[core]`, `[extra]`, and `[soraos]`; it never copies the live squashfs.
10. **The boot contract is a package, not installer YAML.** Anything the installed boot chain depends on — its initramfs hooks and their order — ships in `soraos-defaults`, so a hand-built Arch plus `[soraos]` boots the same way as a Calamares install.

## SoraPlatform

SoraOS is product 05 of [SoraPlatform](https://github.com/Mochi-Sora), an umbrella
of open-source, independent products built against telemetry and bloat. It is the
platform's operating-system layer. [SoraAgent](https://github.com/Mochi-Sora/SoraAgent)
is the agent runtime; [SoraDesk](https://github.com/Mochi-Sora/SoraDesk) is its native
desktop client; [SoraSkills](https://www.agensi.io/creators/mochi-sora) packages
framework-agnostic agent skills on Agensi; and the official site lives at
[SoraOfficialWebsite](https://github.com/Mochi-Sora/SoraOfficialWebsite).

## License

GNU Affero General Public License v3.0 only (`AGPL-3.0-only`).

Copyright (C) 2026 Tam Kuan Hou (譚君浩 / Marco Tam) — GitHub:
[Mochi-Sora](https://github.com/Mochi-Sora).

Files copied from archiso (for example `livecd-sound`) keep their original
`GPL-3.0-or-later` headers.
