SHELL := /usr/bin/env bash
SHARE ?= $(CURDIR)/out/share

.PHONY: all deps branding check repo repo-chroot publish iso run run-share run-bios run-sb clean

all: check iso

deps:
	@./scripts/deps.sh

branding:
	@./scripts/build-branding.sh

check:
	@./scripts/check-profile.sh

repo:
	@./scripts/build-repo.sh

# Publishable build: every package is built inside a clean devtools chroot with
# packaging/makepkg.conf, so the output does not depend on the host. Needs root
# for the chroot; artifacts are chowned back to the invoking user afterwards.
repo-chroot:
	@SORAOS_BUILD_ENGINE=chroot ./scripts/build-repo.sh

publish:
	@./scripts/publish-mirror.sh

iso:
	@./scripts/build.sh

run:
	@./scripts/test-qemu.sh --uefi

# Boot UEFI QEMU with a host directory shared over virtio-9p (mount tag hostshare).
run-share:
	@./scripts/test-qemu.sh --share "$(SHARE)"

run-bios:
	@./scripts/test-qemu.sh --bios

run-sb:
	@./scripts/test-qemu.sh --uefi --secureboot

clean:
	@rm -rf work out repo/x86_64 repo/.staging iso/airootfs/opt/soraos/repo
	@echo "Removed work/, out/, and the generated package repo."
