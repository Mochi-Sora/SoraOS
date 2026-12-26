# Testing SoraOS

## What the build produces

```
repo/x86_64/*.pkg.tar.zst
repo/x86_64/*.pkg.tar.zst.sig
repo/x86_64/soraos.db
repo/x86_64/soraos.db.sig
repo/x86_64/soraos.files
repo/x86_64/soraos.files.sig
out/soraos-YYYY.MM.DD-x86_64.iso
out/soraos-YYYY.MM.DD-x86_64.iso.sha256
out/soraos-YYYY.MM.DD-x86_64.iso.sha256.sig  # only when SORAOS_RELEASE_KEYID is set
```

`make check` must pass before a build is considered valid. It resolves every
package (including the local source packages), verifies the LTS kernel names in
both boot loaders, checks the live setup wiring, and confirms the installed
branding matches the sources. It does not replace `build-repo.sh`'s signature
verification.

## Repository checks

Run these on the build host before booting anything:

```bash
./scripts/gen-test-key.sh   # only if repo/keys/keyid does not exist yet
make repo
```

Expected:

- `repo/x86_64` contains thirteen packages, `soraos.db`, `soraos.files`, and a
  detached `.sig` for each package and database. This includes
  `calamares-3.4.2`, `soraos-defaults-0.1.0`, `soraos-installer-0.2.0`, and
  `soraos-island-0.1.0`.
- `build-repo.sh` ends with all `gpg --verify` calls succeeding.
- `sudo make repo-chroot` builds the same thirteen packages inside
  `repo/.chroot`; no artifact under `repo/x86_64` is left root-owned.
- A build that stops producing a package leaves the previous version in
  `repo/archive/` and out of the published `soraos.db`.
- `repo/keys/` and `repo/x86_64/` do not appear in `git status`; only the public
  keyring under `packages/soraos-keyring/files/` is committed.
- SoraDesk's source build runs the version-consistency check before the
  package is created.

Verify independently with the repository keyring:

```bash
GNUPGHOME=repo/keys/gnupg gpg --verify \
  repo/x86_64/soraos.db.tar.gz.sig repo/x86_64/soraos.db.tar.gz
GNUPGHOME=repo/keys/gnupg gpg --verify \
  repo/x86_64/soraos.files.tar.gz.sig repo/x86_64/soraos.files.tar.gz
for sig in repo/x86_64/*.pkg.tar.zst.sig; do
  GNUPGHOME=repo/keys/gnupg gpg --verify "$sig" "${sig%.sig}"
done
```

### Bridge dependency check

The bridge upstream pins `websockets<17`, while Arch ships 17.x. The package
widens the guard only after this check passes:

```bash
python -m venv /tmp/soradesk-bridge-test
/tmp/soradesk-bridge-test/bin/pip install --no-deps /path/to/SoraAgent
/tmp/soradesk-bridge-test/bin/pip install --no-deps /path/to/SoraDesk/bridge
/tmp/soradesk-bridge-test/bin/pip install 'websockets==17.2'
/tmp/soradesk-bridge-test/bin/python /path/to/SoraDesk/bridge/tests/v2_smoke.py
```

Expect `v2 smoke: all checks passed`. Re-run this after a SoraDesk bridge bump.

### Hosted mirror checks

```bash
make publish
curl -fsSI https://mochi-sora.github.io/SoraOfficialWebsite/repo/x86_64/soraos.db
```

The mirror path must be a regular file, not a symlink, and the `.sig` files must
verify with the committed keyring. GitHub Pages can take a minute to deploy a
new directory, and caches `.db` files for roughly ten minutes with no way to
override it, so `pacman -Syy` immediately after a publish can still see the
previous database. Wait and retry before reporting a missing package.

After `make iso`, confirm the staged copy was removed from the working tree:

```bash
test ! -e iso/airootfs/opt/soraos/repo
```

The repository is still inside the ISO because it was staged while `mkarchiso`
copied the airootfs.

## Boot matrix

| Firmware | Command | Expected |
|---|---|---|
| UEFI | `make run` | systemd-boot menu, then Plasma greeter autologins `sora` |
| BIOS | `make run-bios` | syslinux menu, then Plasma greeter autologins `sora` |
| UEFI + Secure Boot | `make run-sb` | **expected to be rejected** until the signing pipeline lands |

`make run` uses `run_archiso` when available and otherwise falls back to a
plain QEMU invocation. For a manual run:

```bash
qemu-system-x86_64 -machine q35 -m 4096 -smp 4 -enable-kvm -cpu host \
  -device virtio-vga -device qemu-xhci -device usb-tablet \
  -nic user,model=virtio-net-pci \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.4m.fd \
  -cdrom out/soraos-*.iso
```

`make run-share` boots the ISO with a host directory exposed over virtio-9p so
files can move between host and guest. The default host directory is
`out/share`; override it with `SHARE=/path make run-share`, or combine sharing
with BIOS via `scripts/test-qemu.sh --bios --share DIR`.

`make run-install` creates `out/install-test.qcow2` (32 GiB, if missing) and
boots the ISO with it attached as a virtio disk for exercising the installer.
Override `DISK=/path` to use another image or block device. Inside the guest:

```bash
sudo mkdir -p /mnt/host
sudo mount -t 9p -o trans=virtio,version=9p2000.L hostshare /mnt/host
```

Host-to-guest clipboard sharing depends on the QEMU display backend. If it is
not available (for example in headless/offscreen tests), use the shared
directory to move files in and out of the test session.

## Live-session checklist

Run these inside the live desktop unless noted otherwise.

### Boot and identity

- [ ] Firmware menu shows **SoraOS Live** with the SoraOS splash on BIOS.
- [ ] systemd-boot menu appears within 5 seconds and boots the LTS entry.
- [ ] No `systemd-firstboot` prompt appears; boot reaches the greeter directly.
- [ ] Plymouth is not configured; boot messages are acceptable for M3.
- [ ] `cat /etc/os-release` shows `ID=soraos`, `ID_LIKE=arch`.
- [ ] `hostnamectl` reports `soraos`.
- [ ] `uname -r` ends in `-lts`.
- [ ] `pacman -Q soraos-keyring soraos-mirrorlist soraos-release soraos-branding soraos-desktop-meta`
      lists all five base packages.
- [ ] `pacman -Q sora-agent sora-desk sora-desk-bridge python-questionary` lists
      the four M2b packages.
- [ ] `pacman -Q calamares soraos-installer arch-install-scripts` lists the M3
      installer packages.
- [ ] `pacman -Q soraos-island` lists 0.1.0.
- [ ] `pacman -Q discord thunderbird openssh firewalld ddcutil i2c-tools wl-clipboard`
      lists the all-profile apps.
- [ ] The live desktop has an **Install SoraOS** launcher, and
      `soraos-installer` resolves on `PATH`.
- [ ] `calamares --version` prints `calamares 3.4.2`.

### Signed [soraos] repository and hosted mirror

The live medium starts with no pacman sync databases (`pacman-init` only loads
the keyrings), so sync databases must be fetched before repository queries.

- [ ] `pacman-key --list-keys` includes the **SoraOS Test Repository** key.
- [ ] `sudo pacman -Syy` exits 0 without a keyring or signature error.
- [ ] `pacman -Sl soraos` lists all thirteen packages (before the first `-Syy`
      this warns that `core`, `extra`, and `soraos` do not exist yet).
- [ ] `/etc/pacman.conf` contains `[soraos]` with
      `SigLevel = Required DatabaseOptional` and
      `Include = /etc/pacman.d/soraos-mirrorlist`.
- [ ] `cat /etc/pacman.d/soraos-mirrorlist` shows the HTTPS mirror first and
      `file:///opt/soraos/repo/$arch` second.
- [ ] `curl -fsSI https://mochi-sora.github.io/SoraOfficialWebsite/repo/x86_64/soraos.db`
      returns `200` (GitHub Pages can lag a few minutes after `make publish`;
      retry before treating a 404 as a failure).
- [ ] `pacman -Qi soraos-release` reports the `soraos` repository.
- [ ] `pacman -Qkk soraos-branding` reports only `/etc/motd` and
      `/etc/plasmalogin.conf` as altered: the live setup rewrites those two for
      the live session. All other files in the package must match.
- [ ] `pacman -Qo /usr/share/wallpapers/SoraOS/metadata.json` and
      `pacman -Qo /etc/skel/.config/kdeglobals` both report `soraos-branding`.
- [ ] `pacman -Qo /usr/share/soraos/os-release` reports `soraos-release`, and
      `/usr/lib/os-release` carries the SoraOS identity written by its helper.
- [ ] Reinstalling a signed package verifies against the live keyring:
      `sudo pacman -U /opt/soraos/repo/x86_64/soraos-mirrorlist-*.pkg.tar.zst`.

### SoraAgent and the bridge

- [ ] `sora --version` prints `sora-agent 0.5.5`.
- [ ] `python -c "import sys; print(sys.version_info >= (3, 11))"` prints `True`.
- [ ] `sora --help` starts without an import error.
- [ ] `sora-memory --help` and `sora-gateway --help` start without an import error.
- [ ] `sora-desktop --version` prints `sora-desktop 0.3.1`.
- [ ] `sora-desktop start` prints a `ws://127.0.0.1:18791` endpoint.
- [ ] `sora-desktop status` reports `running` with a pid, log, and devices count.
- [ ] `sora-desktop logs --tail 20 --no-follow` shows no traceback.
- [ ] `sora-desktop stop` stops it and removes `~/.sora_agent/run/desktop.json`.

### SoraDesk

- [ ] `soradesk` opens the dark SoraDesk window with Chat, Sessions, Calendar,
      Specialists, Memories, and Settings.
- [ ] The app is the packaged frontend, not a white "Could not connect to
      localhost: connection refused" webview error.
- [ ] Create a local profile in Settings (or write a local profile and restart).
- [ ] With the bridge running, the profile connects and the top bar shows
      **Connected · local**.
- [ ] The window can be closed and reopened without losing the profile.
- [ ] The in-app updater and **Update SoraAgent** / remote framework update
      actions are not used on SoraOS; updates come from pacman.

### Session

- [ ] Plasma Login Manager autologins `sora` without a password.
- [ ] The greeter and desktop use the SoraOS dark wallpaper.
- [ ] The SoraOS mark is the gradient **S**, not the website placeholder **H**;
      accents are blue/purple (`#7aa2f7` / `#bb9af7`).
- [ ] Look and feel is **SoraOS** (`plasma-apply-lookandfeel --list`).
- [ ] Color scheme is **SoraOS** (`plasma-apply-colorscheme --list`).
- [ ] `id sora` shows `wheel,video,render,audio,optical,storage`.
- [ ] `sudo -n true` succeeds (passwordless sudo in the live session).
- [ ] Dolphin, Konsole, Kate, Ark, Gwenview, Okular and Firefox launch.
- [ ] Wayland session is active (`echo $XDG_SESSION_TYPE`), X11 fallback works.

### Dock and dynamic island

- [ ] The bottom panel is a centered, floating dock with no system tray, pager, or clock.
- [ ] The far-left dock button is the classic **Application Menu** (Kicker, a
      multi-column category menu, not the Kickoff launcher) and uses the purple
      Moon icon; Firefox, Dolphin, System Settings, and Konsole are pinned to its right.
- [ ] Opening the menu shows the SoraOS user avatar as a clean circle with no white
      crescents or gaps on the four sides (the full-bleed `.face.icon`).
- [ ] Launching, switching, and pinning/unpinning apps works through the icons-only
      task manager.
- [ ] The dock has a frozen-glass look: the wallpaper shows through the blurred,
      noise-frosted translucent `soraos-glass` panel (about 42% dark tint) instead
      of an opaque dark bar (`kreadconfig6 --file ~/.config/kwinrc --group Plugins
      --key blurEnabled` is `true`, and `~/.config/plasmarc` names `soraos-glass`).
- [ ] An always-visible compact island pill sits at the top center of the primary
      display, uses the same blurred frozen-glass material, and expands on hover;
      clicking pins it open and moving the pointer away collapses it (or hides it
      after the idle timeout when auto-hide is enabled).
- [ ] **Animations**: minimizing and restoring a window uses the Magic Lamp animation;
      dragging a window makes it stretch and flow like jelly (`wobblywindowsEnabled=true`).
- [ ] **Wobbly Windows settle**: drag a window quickly and release it, then do a slow
      drag and release. The spring settles smoothly all the way to its rectangle without
      a visible snap at the end (verify `StopVelocity=0.0005` and `StopAcceleration=0.0005`
      under `[Effect-wobblywindows]` with `Settings=Custom`).
- [ ] The clock is visible in the island header on every tab when expanded.
- [ ] `notify-send test "hello"` produces an in-island toast and the notification
      appears in the bell list; `GetServerInformation` reports SoraOS Dynamic Island.
- [ ] **Now Playing**: start a track or video in an MPRIS-capable player; title,
      artist, art, progress, seek, and transport controls work; the player switcher
      appears when more than one player is running.
- [ ] **Calendar**: the first visit shows the Thunderbird consent prompt; allowing
      shows the month grid and events (or a graceful "not found" state); revoking
      access in settings restores the consent prompt.
- [ ] **SoraAgent**: with a local SoraDesk profile, the island auto-connects on login,
      lists sessions, streams a reply, shows approvals, uploads an attachment, and
      starts a new chat without a session id.
- [ ] **SoraAgent over SSH**: with an SSH profile from SoraDesk (`mode: ssh`), the island
      opens the tunnel on login and connects; the pairing command appears when
      approval is needed.
- [ ] **Controls**: Wi-Fi toggle and a password-protected network connect work;
      Bluetooth scan, pair, connect, and disconnect work; firewall shows status only
      and `systemctl is-enabled firewalld` is `disabled`; the clipboard shows the
      current value, keeps an in-memory history, and clears it after reboot; internal
      and DDC/CI brightness sliders change their displays; power profile buttons switch
      profiles.
- [ ] `~/.config/SoraOS/island.conf` persists auto-hide, auto-connect, profile, and
      calendar consent across restarts.

### System services

- [ ] NetworkManager is running and the Ethernet interface gets DHCP.
- [ ] `ping -c1 archlinux.org` succeeds after DHCP.
- [ ] Wi-Fi networks are listed in the Plasma applet (if hardware exists).
- [ ] Bluetooth adapter is powered and discoverable (if hardware exists).
- [ ] `wpctl status` shows PipeWire and WirePlumber running.
- [ ] Audio plays through the default sink (test with `speaker-test`).
- [ ] `timedatectl` shows NTP synchronized once the network is up.
- [ ] `systemctl is-system-running` reports `running` or `degraded` only for
      expected missing hardware units.

### Live-medium behavior

- [ ] `findmnt /` shows the squashfs + overlay, not a physical disk.
- [ ] Writing a file to `$HOME` works (CoW space is 4 GiB).
- [ ] `journalctl --no-pager -b -p err` has no SoraOS-induced errors.
- [ ] In QEMU, a failed `systemd-loop@...-sr0.service` is expected: systemd-dissect
      scans the emulated CD-ROM and finds no partitions. The journal shows
      `Failed to start Attach File ... to Loopback Block Device` and
      `no suitable partitions found`; both are normal for the live ISO in QEMU.
- [ ] With `make run-share`, a file written to `/mnt/host` in the guest appears
      in `out/share` on the host, and a file placed in `out/share` appears in
      `/mnt/host`.
- [ ] Rebooting returns to a clean live session (no stored users or files).
      Use `make run-share` or a plain QEMU command for this check: `run_archiso`
      (used by `make run`) passes `-no-reboot`, so a guest reboot exits QEMU.

### Accessibility entry

- [ ] The "with speech" entry boots with `accessibility=on`.
- [ ] `systemctl status livecd-talk.service` reports success.
- [ ] `systemctl status espeakup.service` is active and speech is audible.

For a complete QEMU test, give the guest a sound card so espeakup has a sink:
`-audiodev none,id=snd0 -device intel-hda -device hda-duplex,audiodev=snd0`.
Without any audio hardware the speech units are expected to fail.

## Installer checks (M3)

Use a disposable disk (`make run-install`). The install job downloads the Arch
base and desktop from the network; the live medium only carries the signed
`[soraos]` repository as a fallback.

### Launch and branding

- [ ] Click **Install SoraOS** on the live desktop (or run
      `soraos-installer` from Konsole).
- [ ] Calamares opens with the SoraOS mark, dark blue/purple palette, and the
      SoraOS wallpaper. The window title says SoraOS, not Calamares.
- [ ] The welcome page reports storage, RAM, internet, and root checks. The
      install cannot continue offline.
- [ ] The default Calamares menu entry is hidden; only **Install SoraOS** is
      visible in the launcher.

### License, profile, and optional apps pages

- [ ] **License & Notes** is the first page and shows the AGPL-3.0-only note
      with working Discord, GitHub, X, and Reddit links.
- [ ] The local license link opens `/usr/share/licenses/soraos-release/LICENSE`
      (or the GitHub license fallback).
- [ ] The **SoraOS Support** and **Known issues** buttons on the Welcome page
      open in Firefox. Links and documents must open as the live `sora` user
      (Firefox/Kate), not as root; a root browser prints
      `Running Firefox as root in a regular user's session is not supported`
      or silently does nothing.
- [ ] The **Installation Profile** page offers exactly: Gaming, Productivity,
      Productivity — Dev, Productivity — Creative, and Plain old Arch; Next is
      disabled until one is chosen.
- [ ] The **Optional Apps** page lists the Flatpak choices and allows leaving
      everything unselected (Ctrl-click selects more than one).
- [ ] The Summary page shows the disk layout and user; after installation,
      `/etc/soraos/install-profile` records the chosen profile.

### Partitioning and users

- [ ] The progress sidebar is a step indicator, not navigation; use **Next**
      and **Back** to move through the wizard.
- [ ] On an empty disk the partition page offers **Erase disk** and **Manual
      partitioning** (alongside and replace need an existing OS on the disk).
- [ ] **Manual partitioning**: select **Manual partitioning** → Next → **New
      Partition Table** (GPT) → create a FAT32 partition mounted at `/boot/efi`
      with the **boot** flag ticked → create an ext4 partition mounted at `/`.
      Next becomes available once `/` is assigned; LUKS1 encryption is optional.
- [ ] The live image includes `os-prober`, so alongside/replace choices appear
      when another OS is present on the selected disk.
- [ ] ext4, btrfs, and xfs are selectable. LVM controls are not shown.
- [ ] Automatic encryption is available and uses LUKS1. A separate `/boot` is
      created when encryption is selected.
- [ ] Swap choices are none, small, suspend, and file.
- [ ] The users page creates a user in `wheel`; root login is disabled; the
      installation does not enable autologin.
- [ ] A weak password is rejected unless the explicit override is ticked.

### Package-based install

- [ ] The summary page shows the selected disk layout, user, and profile.
- [ ] Installation reaches the pacstrap step and downloads Arch packages. The
      `[soraos]` packages resolve from the local medium or the HTTPS mirror.
- [ ] The slideshow shows SoraOS text and the SoraOS mark.
- [ ] The install completes without a package or keyring error.
- [ ] The journal/log shows the `Installation profile:` and `Hardware packages:`
      lines from the pacstrap job, and the profile configuration overlays applied.

### Profile and hardware checks

- [ ] **Every profile**: `/etc/soraos/install-profile` contains the chosen id.
- [ ] **Every profile**: hardware detection selected the matching microcode
      (`intel-ucode` on Intel, `amd-ucode` on AMD — never both), and installed
      `fwupd`, `lm_sensors`, `alsa-ucm-conf`, `pciutils`, `usbutils`,
      `smartmontools`, `cpupower`.
- [ ] **Every profile**: `discord`, `thunderbird`, `openssh`, `firewalld`,
      `ddcutil`, `i2c-tools`, `wl-clipboard`, and `soraos-island` are installed;
      `systemctl is-enabled firewalld` prints `disabled`; `/etc/modules-load.d/soraos-i2c.conf`
      exists and `lsmod | grep i2c_dev` succeeds after boot.
- [ ] **NVIDIA hardware**: `nvidia-open-lts`, `nvidia-utils`, `nvidia-settings`,
      and `nvidia-prime` are installed; a Gaming install also has
      `lib32-nvidia-utils`. Intel/AMD systems get the matching Vulkan/VA-API and
      `intel-gpu-tools` (Intel) packages.
- [ ] **Gaming**: `steam`, `lutris`, `wine`, `wine-mono`, `wine-gecko`,
      `winetricks`, `gamemode`, `mangohud`, `gamescope`, `goverlay`, `vkd3d`,
      `vulkan-tools`, `modrinth-app`, and the lib32 stack are installed.
- [ ] **Gaming**: `/etc/pacman.conf` has an active `[multilib]` section and
      `/etc/sysctl.d/99-soraos-gaming.conf`, `/etc/MangoHud.conf`,
      `/etc/gamemode.ini`, and `/etc/systemd/zram-generator.conf` exist.
- [ ] **Productivity**: `libreoffice-fresh`, `hunspell-en_us`, `hyphen-en`,
      `mythes-en`, `obsidian`, `keepassxc`, `syncthing`,
      `remmina`, `flameshot`, `qalculate-qt`, `ttf-jetbrains-mono`, `cups`,
      `cups-pdf`, and `print-manager` are installed; `cups.service` is enabled;
      `~/Documents/Notes/Welcome.md` exists; Zed is **not** installed.
- [ ] **Productivity — Dev**: Productivity plus `base-devel`, `git`, `zed`,
      `ripgrep`, `fd`, `fzf`, `jq`, `neovim`, `docker`,
      `docker-compose`, `podman`, `distrobox`, `virt-manager`, `libvirt`,
      `qemu-desktop`, `tailscale`, `wireguard-tools`, and `openvpn`.
      `~/.config/zed/settings.json` exists; the user is in `docker` and `libvirt`;
      `docker.socket` and `libvirtd.service` are enabled.
- [ ] **Productivity — Creative**: Productivity plus `gimp`, `inkscape`, `krita`,
      `kdenlive`, `obs-studio`, `audacity`, `ffmpeg`, and `imagemagick`.
- [ ] **Plain old Arch**: no profile packages or settings overlays are installed;
      only the baseline SoraOS system and hardware detection apply.
- [ ] **Every profile**: Flathub is configured in the target
      (`flatpak remotes --system` shows `flathub`), and only optional apps that
      belong to the chosen profile were installed.
- [ ] A service from a profile that was not chosen is not installed/enabled
      (for example `cups` on Gaming, or `libvirtd` on Productivity).

### First boot of the installed system

- [ ] The disk boots through GRUB on UEFI (and on BIOS where tested).
- [ ] The GRUB menu entry is **SoraOS** and uses `vmlinuz-linux-lts`.
- [ ] Plasma Login Manager shows the SoraOS greeter wallpaper. The account
      created in the installer can log in; the live session account itself is
      not carried over.
- [ ] `uname -r` ends in `-lts`; `bootctl status` / `efibootmgr` shows the GRUB
      entry on UEFI.
- [ ] `id` shows the user in `wheel`, and `sudo -v` prompts for the user's
      password (not NOPASSWD). `/etc/sudoers.d/05-soraos` exists.
- [ ] `pacman -Q calamares soraos-installer` fails: the installer is live-only.
- [ ] `pacman -Q soraos-desktop-meta soraos-release soraos-branding` reports the
      installed package set, with `soraos-release` and `soraos-branding` at
      0.2.0. They must not be the older 0.1.0 packages from the hosted mirror.
- [ ] `/usr/share/licenses/soraos-release/LICENSE` exists and is the AGPL-3.0
      license text.
- [ ] `/etc/soraos/install-profile` names the profile chosen in the installer.
- [ ] `cat /etc/motd` does not mention `Live session` or `passwordless sudo`.
- [ ] `cat /etc/plasmalogin.conf` shows the SoraOS wallpaper and no
      `[Autologin]` section.
- [ ] `hostname` and `hostnamectl` report the chosen hostname (the target must
      include `inetutils`).
- [ ] `cat /etc/os-release` reports `ID=soraos`; `/etc/locale.conf` and
      `/etc/vconsole.conf` match the installer choices.
- [ ] `systemctl is-enabled plasmalogin.service NetworkManager.service
      bluetooth.service` reports `enabled` for each; `sddm.service` is not
      enabled.
- [ ] `findmnt /` and `findmnt /boot/efi` show the expected filesystems.
- [ ] `sudo grep -R archiso /etc/mkinitcpio.conf /etc/mkinitcpio.conf.d` finds
      nothing, and the `linux-lts` initramfs does not include the archiso hook.
- [ ] `lsinitcpio /boot/initramfs-linux-lts.img` lists the `encrypt` hook on
      every install, encrypted or not (`soraos-defaults` owns the position).
- [ ] A LUKS1 install prompts for the passphrase once and reaches the
      graphical login. This is the check that catches a missing
      `encrypt` hook; see `docs/architecture.md`.
- [ ] NetworkManager starts and the network comes up; Bluetooth and PipeWire
      work where hardware exists.
- [ ] `sudo pacman -Syy` exits 0; `pacman -Sl soraos` lists all thirteen
      packages.
- [ ] SoraDesk opens and connects to the local bridge. SoraAgent commands work.
- [ ] The SoraOS look-and-feel and color scheme are selected for the new user.
- [ ] A fresh user profile gets the centered floating frozen-glass dock (no system
      tray) with the classic Application Menu (Kicker), purple Moon launcher icon, and
      Firefox, Dolphin, System Settings, and Konsole pinned; an existing user's Plasma
      layout is not rewritten.
- [ ] The dock and island show the frozen-glass backdrop blur, and Wobbly Windows
      settle without snapping back (defaults from `/etc/xdg/kwinrc`).
- [ ] `soraos-island` starts on login, owns `org.freedesktop.Notifications`, and
      appears as a compact pill at the top center of the primary display.
- [ ] `pacman -Q discord thunderbird openssh firewalld` reports all four on this
      install; `systemctl is-enabled firewalld` prints `disabled`.

### Boot matrix

| Firmware | Layout | Encryption | Expected |
|---|---|---|---|
| UEFI | GPT / ext4 | none | GRUB EFI, LTS kernel, graphical login |
| BIOS | MBR / ext4 | none | GRUB BIOS, LTS kernel, graphical login |
| UEFI | GPT / btrfs | none | GRUB EFI, LTS kernel, graphical login |
| UEFI | GPT / ext4 | LUKS1 | GRUB boots an unencrypted /boot, the initramfs prompts once, graphical login |

## Release checks

- [ ] `make check` and `make repo` pass, including every signature verification.
- [ ] The repository contains `calamares` and `soraos-installer`, and the live
      image boots with both installed.
- [ ] An installed system from the current ISO passes the first-boot checklist
      above on at least UEFI/ext4.
- [ ] `make publish` succeeds and the hosted `.db` is a regular file.
- [ ] `sha256sum -c out/*.iso.sha256` passes.
- [ ] If `SORAOS_RELEASE_KEYID` was set for the build,
      `gpg --verify out/soraos-YYYY.MM.DD-x86_64.iso.sha256.sig out/soraos-YYYY.MM.DD-x86_64.iso.sha256`
      passes; otherwise the build reports that the checksum is unsigned.
- [ ] ISO label is `SORAOS_YYYYMM` (`xorriso -indev out/*.iso -pvd_info | grep -i 'Volume id'`).
- [ ] The ISO boots in QEMU with 2 GiB RAM.
- [ ] The ISO boots on real UEFI hardware with Secure Boot **disabled**.
- [ ] The live session can complete `sudo pacman -Syy`, `pacman -Sl soraos`, and
      launch SoraDesk connected to the local bridge.
- [ ] Known limitations in `README.md` are still accurate.
- [ ] **Do not call this a public release**: the repo key is a test key and the
      mirror is a GitHub Pages development host.

## Failure triage

| Symptom | Likely cause |
|---|---|
| ISO build stops at `Enter a number (default=1)` | a provider choice was not pinned; add the provider package and keep `mkarchiso` stdin on `/dev/null` |
| `cp: error writing '/tmp/pacman.conf...': No space left on device` | the host `/tmp` is full (often old ISO test images); clear it and retry |
| Build stops at package install with `target not found: soraos-*` | local repo staging failed or pacman used a stale build config; run `make repo` and retry |
| `corrupted (invalid or corrupted package (checksum))` for a local package | old cached package with the same filename; the build clears local cache entries, or remove `.cache/pacman/pkg/soraos-*` manually |
| `Permission denied` while removing `work/` | a failed userns build left root-owned files; `build.sh` retries through `unshare`, or run `unshare --map-auto --map-root-user rm -rf work` |
| `mount: /run/archiso/bootmnt: special device does not exist` | initramfs lacks the `archiso` hook; check `iso/airootfs/etc/mkinitcpio.conf.d/archiso.conf` |
| Kernel panic finding root | boot entry points at `vmlinuz-linux` instead of `vmlinuz-linux-lts` |
| Black screen after boot | GPU driver missing; try the X11 session or `nomodeset` |
| Greeter asks for a password | `/etc/plasmalogin.conf` missing or wrong `User=`/`Session=` |
| Pink **H** logo or Breeze Dark colors | stale branding assets; run `make branding`, confirm `ColorScheme=SoraOS`, and rebuild |
| Boot hangs at an **Initial Setup** prompt | `systemd-firstboot` ran because `/etc/machine-id` is `uninitialized`; check `systemd.firstboot=no` in `profiledef.sh` and the mask symlink in `airootfs` |
| SoraDesk shows **Could not connect to localhost** | binary built with a bare `cargo build`; rebuild with `tauri build --no-bundle` so `frontendDist` is embedded |
| SoraDesk window is black for a second | WebKit is still loading the bundled frontend; wait for the UI, then check `~/.config/com.mochi-sora.soradesk/` and the bridge |
| SoraDesk has no profile / Connect disabled | add a local profile in Settings, or ensure the bridge is running and the profile is active |
| `sora-desktop` not found by Settings | install `sora-desk-bridge`; the app searches `PATH`, `~/.local/bin`, `~/.sora_agent/venv/bin`, Homebrew, and `/usr/local/bin` |
| `make repo` says `cargo not found` | install `rust` and `npm`; SoraDesk is built from source |
| Bridge fails its smoke suite on `websockets` 17 | re-check the upstream guard and the bridge smoke output before widening the pin |
| Speech entry: `Unable to locate executable '/usr/local/bin/livecd-sound': Permission denied` | `mkarchiso` does not preserve modes; list the script as `0:0:755` in `file_permissions` |
| Speech entry: `livecd-talk` fails but the desktop is fine | QEMU without a sound card; add `-device intel-hda -device hda-duplex` or retest on hardware |
| `Failed to create dri2 screen` / `Failed to create screen` | Mesa EGL warnings under QEMU's `virtio-vga` without virgl; harmless while apps render through llvmpipe. Retest on real hardware or boot with a GL-capable display (`virtio-vga-gl`). |
| `journalctl: Unknown log level error` | use `-p err` (or numeric `-p 3`), not `-p error` |
| Guest reboot exits QEMU instead of rebooting | `run_archiso` passes `-no-reboot`; use `make run-share` or a plain QEMU invocation without it |
| `pacman -Sl` warns databases do not exist | expected before the first `sudo pacman -Syy` on the live medium |
| No network | NetworkManager unit not enabled or firmware package missing |
| Secure Boot rejects the ISO | expected; the live image is unsigned, and package signing does not sign the boot chain |
| Calamares does not open from the desktop under Wayland | the launcher forces XWayland and grants root with `xhost`; check that `xorg-xhost` is installed |
| Calamares says it must run as root | launch it through `soraos-installer`, not the bare `calamares` binary |
| `pacstrap: command not found` | the live image is missing `arch-install-scripts`; rebuild after adding it to `iso/packages.x86_64` |
| Installer fails with `target not found: soraos-*` | the target keyring was not populated or the on-medium repo was not staged; check `pacman-key --list-keys` and `/opt/soraos/repo` |
| Installer fails with a signature error | the target keyring is missing the SoraOS test key; the pacstrap job should run `pacman-key --populate soraos` |
| GRUB installation fails | the target is missing `grub`/`efibootmgr`, or the EFI system partition is not mounted at `/boot/efi` |
| Manual partitioning has **Create**/**Edit**/**Delete** disabled | there is no partition table yet; click **New Partition Table** first |
| Users page warns `EFI system partition configured incorrectly` | the `/boot/efi` partition was created without the **boot** flag (or without FAT32); go back, edit it, and tick `boot` |
| **SoraOS Support**/**Known issues** or license links do nothing, or Firefox prints `Running Firefox as root` | old `soraos-installer`; the launcher must put `/usr/lib/soraos/installer/bin/xdg-open` first in `PATH` so links open as the live user |
| Installed system drops to an emergency shell | the initramfs or GRUB kernel line points at the wrong kernel; verify `linux-lts` and the `mkinitcpio` preset |
| Installed system has no graphical login | `plasmalogin.service` was not enabled or `plasma-login-manager` is missing from the target package set |
| Calamares reports an unknown module | the module was skipped at build time; rebuild `calamares` with the M3 `SKIP_MODULES` list |
| Installer stops with a provider prompt | keep stdin on `/dev/null`; the target package list must pin providers explicitly |
| Installed system has 0.1.0 SoraOS packages | the hosted mirror was preferred during install; the install config must list `file:///opt/soraos/repo/$arch` before the HTTPS mirror |
| Installed login shows the live-session MOTD | `soraos-branding` is stale or the installed MOTD is wrong; the package owns the installed text and the live setup writes the live text |
| Installed greeter uses the default Plasma wallpaper | `soraos-branding` 0.2.0 (with `/etc/plasmalogin.conf`) was not installed; verify the on-medium repo and package version |
| `hostname` command not found on the target | the target package set is missing `inetutils` |
| Dock is not centered or the old panel/tray is still there | the layout only applies to fresh Plasma profiles; remove or back up `~/.config/plasma-org.kde.plasma.desktop-appletsrc` and log in again, or test as a new user |
| Launcher still shows the old Start icon or the old Kickoff popup | existing Plasma profiles keep their saved widget/config; the dock layout only applies to fresh profiles. Set the icon to `soraos-moon` or test a fresh profile |
| Menu header avatar has white wedges on its sides | `~/.face.icon` is the old rounded-tile icon with transparent margins; reinstall `soraos-branding` or copy `/etc/skel/.face.icon` to `~/.face.icon` |
| Dock is still nearly opaque | the `soraos-glass` Plasma theme is not active; check `~/.config/plasmarc` `[Theme] name=soraos-glass` and `plasma-apply-desktoptheme soraos-glass` |
| Dock or island looks opaque and has no blur | KWin's Blur effect is off or a user `~/.config/kwinrc` overrides `/etc/xdg/kwinrc`; enable **Blur** in Desktop Effects, remove the `blurEnabled` override, and relogin. The island also needs a compositor with backdrop blur support |
| Wobbly Windows snap back instead of settling | `/etc/xdg/kwinrc` must set `Settings=Custom` and `StopVelocity=0.0005`/`StopAcceleration=0.0005`; a user `~/.config/kwinrc` with the default Auto preset (thresholds 0.5) overrides it. Remove the override and restart KWin |
| Wobbly Windows or Magic Lamp are not active | check `kwinrc` `[Plugins]` has `wobblywindowsEnabled=true` and `magiclampEnabled=true` and that compositing is enabled; System Settings > Desktop Effects lists both |
| Island does not sit at the top center | the Plasma session must be Wayland for LayerShellQt placement; on X11 it falls back to an always-on-top window near the top center |
| Island icons are blank | the Breeze icon theme is missing or `QIcon::themeSearchPaths()` was not populated; ensure `breeze-icons`/Plasma is installed |
| Notifications never appear in the island | another process owns `org.freedesktop.Notifications` (for example a Plasma notification applet/system tray). The dock layout has no tray; check `gdbus introspect --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications` and restart `soraos-island` |
| Island Controls tab is slow or freezes | an older build ran nmcli/bluetoothctl/ddcutil synchronously; use the current package where refreshes run on worker threads |
| Calendar tab says no Thunderbird profile or calendars | run Thunderbird once so it creates `~/.thunderbird/profiles.ini` and a calendar, and allow the consent prompt in the island; the helper is read-only and best-effort |
| External monitor brightness has no DDC/CI slider | install `ddcutil` and `i2c-tools`, load `i2c-dev` (`/etc/modules-load.d/soraos-i2c.conf`), and use an active local session so logind's `uaccess` rule applies; retry with `ddcutil detect` |
| Island SoraAgent tab keeps reconnecting | confirm the SoraDesk profile in `~/.config/com.mochi-sora.soradesk/profiles.json`, run `sora-desktop status` for local mode, or check the SSH host/key/remote port for `mode: ssh`; pairing may require `sora-desktop pairing approve <code>` |
| Island clipboard history is empty or stale | the island falls back from `wl-paste` to Klipper; history is intentionally in memory only and clears on reboot/shutdown |
| Island settings do not persist | check `~/.config/SoraOS/island.conf`; the settings use QSettings INI format |
| `make check` fails on `bash -n` for the Python calendar helper | the script validates Python files with `compile()`; update the Python helper or the check script if the shebang changes |
