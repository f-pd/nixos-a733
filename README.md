# nixos-a733

NixOS board support for Allwinner A733 boards, starting with the Orange Pi
Zero 3W: the latest stable kernel.org kernel with the A733 patches, U-Boot and
TF-A built from source, a NixOS hardware module and an SD image generator.

This repository is generic: it holds no host configuration. A host imports the
modules below from its own flake and builds its own image.

> Status: the vendor variant (the manufacturer's kernel, boot chain, firmware
> and drivers) builds and is published under Releases. The mainline variant
> runs on the Orange Pi Zero 3W: the open boot chain (U-Boot SPL with our own
> DRAM init, TF-A, U-Boot) boots the latest stable Linux with a vendored A733
> patch stack from the microSD card to the login prompt. On the board:
>
> - the CPU cores scale (DVFS); the DSU stays at 780 MHz;
> - Wi-Fi works with the open AIC8800D80 driver (5 GHz, Wi-Fi 6, DHCP), with
>   the chip's firmware from linux-firmware;
> - Bluetooth works: `a733-bt-setup` sends the core its vendor setup and
>   attaches the HCI, and a scan finds the devices around;
> - PCIe/NVMe, card detect and automatic updates are open.
>
> See [TODO.md](TODO.md), [docs/boot-chain-bases.md](docs/boot-chain-bases.md),
> [docs/kernel-zero3w.md](docs/kernel-zero3w.md) and
> [docs/bring-up.md](docs/bring-up.md).

## Builds

[![release](https://img.shields.io/github/v/release/f-pd/nixos-a733?label=latest%20release)](https://github.com/f-pd/nixos-a733/releases/latest)
[![build](https://img.shields.io/github/actions/workflow/status/f-pd/nixos-a733/build.yml?branch=develop&label=develop%20build)](https://github.com/f-pd/nixos-a733/actions/workflows/build.yml)

<!-- versions:start -->
nixos-a733 **7.3.9-r23**. These tables are written by `ci/readme-versions.py`
from the files that pin each component, so they always match the branch they
are on: on `main` the latest release, on
[`develop`](https://github.com/f-pd/nixos-a733/blob/develop/README.md#builds) what the
next release will ship.

### Mainline

Runs on the Orange Pi Zero 3W. Published under Releases.

| Component | Version | Source |
|-----------|---------|--------|
| NixOS (nixpkgs) | `nixos-26.11` of 2026-12-31 | [`32495c7`](https://github.com/NixOS/nixpkgs/commit/32495c760d5d963a175b0048d9447612acc3574f) |
| Linux, latest stable | [7.3.11](https://cdn.kernel.org/pub/linux/kernel/v7.x/ChangeLog-7.3.11) | kernel.org, `kernel/version.json`, moved nightly by `kernel-bump` |
| A733 patches | 244 base, 160 optional | [`DockSeed/a7s-linux-mainline@4f20394`](https://github.com/DockSeed/a7s-linux-mainline/tree/4f20394e54890b41e25d035297fda01a2668b8e6), `patches/index.json` |
| TF-A | [`3d425f4`](https://github.com/TrustedFirmware-A/trusted-firmware-a/commit/3d425f4f459820a44d24b23464dbc09d6baab7bb) + 18 patches | [`TrustedFirmware-A/trusted-firmware-a`](https://github.com/TrustedFirmware-A/trusted-firmware-a/tree/master) `master` |
| U-Boot | [`d79733d`](https://github.com/radxa/u-boot/commit/d79733d67cc54120a7897f7dba9cb84611acfb4c) + 11 patches | [`radxa/u-boot`](https://github.com/radxa/u-boot/tree/u-boot-dlan17) `u-boot-dlan17` |
| Wi-Fi/BT driver (AIC8800D80) | RFC v3 @ [`c4a462f`](https://github.com/tcmichals/cubie-a5e/commit/c4a462f440769905c49ee48abb241afec39bbf7a) + 6 patches | [`tcmichals/cubie-a5e`](https://github.com/tcmichals/cubie-a5e/tree/c4a462f440769905c49ee48abb241afec39bbf7a/aic8800-rfcv3) `aic8800-rfcv3` |
| Wi-Fi/BT firmware (aic8800d80) | [`20261124`](https://gitlab.com/kernel-firmware/linux-firmware/-/tree/20261124/aic/aic8800d80) | [`linux-firmware`](https://gitlab.com/kernel-firmware/linux-firmware), `LICENSE.aic` |

### Vendor

The manufacturer's kernel, boot chain, firmware and drivers: see
[vendor/README.md](vendor/README.md). Published under Releases.

| Component | Version | Source |
|-----------|---------|--------|
| Linux | 6.6.98 @ [`2ac08e8`](https://github.com/orangepi-xunlong/linux-orangepi/commit/2ac08e8c7cdc28abbdc5c9a9dd812f887ae9c79f) | [`orangepi-xunlong/linux-orangepi`](https://github.com/orangepi-xunlong/linux-orangepi/tree/orange-pi-6.6-sun60iw2) `orange-pi-6.6-sun60iw2` |
| U-Boot | 2018.05 @ [`b791be8`](https://github.com/orangepi-xunlong/u-boot-orangepi/commit/b791be842935b27268ae3d00e943a9075495f30a) | [`orangepi-xunlong/u-boot-orangepi`](https://github.com/orangepi-xunlong/u-boot-orangepi/tree/v2018.05-sun60iw2) `v2018.05-sun60iw2` |
| Wi-Fi/BT firmware (aic8800d80) | [`dc163b0`](https://github.com/orangepi-xunlong/firmware/commit/dc163b0ed2e0272d9ee31977a0e0a04884f0ae61) | [`orangepi-xunlong/firmware`](https://github.com/orangepi-xunlong/firmware) |
| Video engine (libcedarc) | 2.0.0 | [`orangepi-xunlong/rk-rootfs-build`](https://github.com/orangepi-xunlong/rk-rootfs-build/tree/sun60iw2_packages) `sun60iw2_packages` @ [`7b6d78d`](https://github.com/orangepi-xunlong/rk-rootfs-build/commit/7b6d78d4f5eaefd5456777fbea5057a0876e8f4d) |
| GStreamer OMX | 1.18.3 | [`orangepi-xunlong/rk-rootfs-build`](https://github.com/orangepi-xunlong/rk-rootfs-build/tree/sun60iw2_packages) `sun60iw2_packages` @ [`7b6d78d`](https://github.com/orangepi-xunlong/rk-rootfs-build/commit/7b6d78d4f5eaefd5456777fbea5057a0876e8f4d) |
| Camera ISP (libAWIspApi) | 1.0.0 | [`orangepi-xunlong/rk-rootfs-build`](https://github.com/orangepi-xunlong/rk-rootfs-build/tree/sun60iw2_packages) `sun60iw2_packages` @ [`7b6d78d`](https://github.com/orangepi-xunlong/rk-rootfs-build/commit/7b6d78d4f5eaefd5456777fbea5057a0876e8f4d) |
| GPU drivers (PowerVR) | 24.2.6603887 | [`orangepi-xunlong/rk-rootfs-build`](https://github.com/orangepi-xunlong/rk-rootfs-build/tree/sun60iw2_packages) `sun60iw2_packages` @ [`7b6d78d`](https://github.com/orangepi-xunlong/rk-rootfs-build/commit/7b6d78d4f5eaefd5456777fbea5057a0876e8f4d) |
| NPU runtime (viplite) | `7b6d78d` | [`orangepi-xunlong/rk-rootfs-build`](https://github.com/orangepi-xunlong/rk-rootfs-build/tree/sun60iw2_packages) `sun60iw2_packages` @ [`7b6d78d`](https://github.com/orangepi-xunlong/rk-rootfs-build/commit/7b6d78d4f5eaefd5456777fbea5057a0876e8f4d) |
<!-- versions:end -->

Mainline firmware: `nix build .#firmware` gives `u-boot-sunxi-with-spl.bin`, to be written at 128 KiB
of the card, and `sunxi-spl.bin` for FEL. It is built from source except for the training
firmware of the DRAM PHY, which the build cuts out of the manufacturer's boot0: the result is
for your own board and is not published. Untested on hardware.

## Layout

| Path | What it holds |
|------|---------------|
| `kernel/` | `version.json` (pinned release), patched source, kernel build and config |
| `patches/` | A733 patches in two layers, `base/` and `optional/`, listed in `index.json` |
| `bootloader/` | the mainline boot chain: TF-A and U-Boot pinned in `sources.json`, our patches for them in `patches/`, the DRAM init library in `dram/` |
| `modules/` | `hardware.nix` (kernel, console, device tree), `wireless.nix` and `radio.nix` (Wi-Fi and Bluetooth, off until `radio on`), `sd-image.nix`, `boot-log.nix` and `welcome.nix` |
| `images/` | the generic image configuration |
| `aic8800/` | Wi-Fi and Bluetooth on the mainline kernel: the AIC8800D80 driver pinned in `sources.json` with our patches in `patches/`, its firmware from linux-firmware, and `bt-setup.c` (`a733-bt-setup`), which brings up the Bluetooth core on UART1 |
| `vendor/` | the vendor variant: the manufacturer's kernel, U-Boot, firmware and drivers; their files are copied in `vendor/blobs/`, with their origin |
| `ci/` | scripts used by the workflows |
| `docs/` | `mainline-notes.md`: state of A733 support outside the vendor tree and how it maps onto `patches/` and `bootloader/`; `boot-chain-bases.md`: how the mainline firmware is put together; `bring-up.md`: the first session with the board; `dram-init-spec.md`: how the vendor DRAM init works; `zero3w-wiring.md`: how the Zero 3W is wired, per peripheral; `board/`: the manufacturer's schematics, drawings and manual |
| `tools/` | `a733-bench.sh`, installed on the generic images as `a733-bench` |

## Flake outputs

| Output | Description |
|--------|-------------|
| `packages.aarch64-linux.kernel` | latest stable kernel with the patches applied |
| `packages.aarch64-linux.kernel-source` | patched source tree, with `.a733-optional-skipped` |
| `packages.aarch64-linux.tf-a` | BL31, built from source |
| `packages.aarch64-linux.firmware` (also `uboot`) | the mainline firmware: SPL with our DRAM init, BL31 and U-Boot in `u-boot-sunxi-with-spl.bin`; also `sunxi-spl.bin` for FEL and the SPL's ELF. Holds the DRAM PHY firmware: not for publishing |
| `packages.aarch64-linux.dram-payload` | the DRAM PHY firmware, cut out of the manufacturer's boot0. Not for publishing |
| `packages.aarch64-linux.spl-zero-payload` | the same build with zeros in place of that firmware: what CI uploads |
| `packages.aarch64-linux.sd-image-generic` | minimal image: root login on the serial console, guided first login |
| `packages.aarch64-linux.aic8800`, `aic8800-firmware` | the AIC8800D80 Wi-Fi and Bluetooth driver, built against `kernel`, and its firmware |
| `packages.aarch64-linux.kernel-vendor`, `boot-vendor` | the manufacturer's kernel and boot chain |
| `packages.aarch64-linux.sd-image-vendor` | the minimal image on the manufacturer's kernel and boot chain |
| `nixosModules.hardware` | kernel, console on `ttyS0` at 115200 baud, device tree, binary cache |
| `nixosModules.sd-image` | SD image with the boot chain written before the first partition |
| `nixosModules.vendor` | `hardware.a733.vendor.enable`: switch to the manufacturer's kernel and boot chain |
| `nixosModules.wireless` | `hardware.a733.wifi.enable`, `hardware.a733.bluetooth.enable`: AIC8800D80 Wi-Fi and Bluetooth on the mainline kernel, turned on by `radio on` |
| `nixosModules.boot-log` | `hardware.a733.bootLog.enable`: boot logs on the FAT partition |
| `nixosModules.welcome` | `hardware.a733.welcome.enable`: slogans, fastfetch, Tokyo Night, starship, comfort tools and aliases, guided first login |
| `nixosModules.default` | all of the above |

## Using it from a host flake

```nix
{
  inputs = {
    nixos-a733.url = "github:f-pd/nixos-a733";
    # Follow this flake's nixpkgs: the kernel is only fetched from the binary
    # cache when it is built from the same nixpkgs revision as in CI.
    nixpkgs.follows = "nixos-a733/nixpkgs";
  };

  outputs = { nixpkgs, nixos-a733, ... }: {
    nixosConfigurations.myboard = nixpkgs.lib.nixosSystem {
      modules = [
        { nixpkgs.hostPlatform = "aarch64-linux"; }
        nixos-a733.nixosModules.default
        ./configuration.nix
      ];
    };
  };
}
```

The image is then `nixosConfigurations.myboard.config.system.build.sdImage`.

## Binary cache

CI pushes every build to [nixos-a733.cachix.org](https://nixos-a733.cachix.org):

```
substituter: https://nixos-a733.cachix.org
public key:  nixos-a733.cachix.org-1:rMgMVYYwVjmvg4b8FX59uavFlLCqP0YuR6O8NXgqcWY=
```

`nixosModules.hardware` adds it to the board's Nix settings
(`hardware.a733.useBinaryCache`, on by default).

## CI

| Workflow | When | What |
|----------|------|------|
| `ci` | every push and pull request | evaluates the flake, checks formatting, runs the DRAM library against the reference scripts; builds no derivation |
| `build` | push to `main` or `develop` touching the build, or by hand | builds the vendor image (kept as an artifact), the mainline firmware (layout checked; the SPL without the DRAM PHY firmware kept as an artifact) and the mainline kernel and image, runs `dtbs_check` on the board's device tree and boots NixOS on the kernel in QEMU, on native ARM runners, pushing to Cachix except what holds firmware without a redistribution grant. On `develop` it ends with one release candidate issue that mentions the owner (one email per build: patches, `dtbs_check`, checks, verdict; none for a build cancelled by a newer push) and, when every job passed, releases the commit it built to `main` with no human step (`ci/promote.sh`) |
| `release` | push to `main`, started by `build` after an automatic release, or by hand on `develop` | on `main`, publishes the version in `VERSION` (`<kernel>-r<n>`, written by `ci/promote.sh`: the mainline kernel and the number of the release on it, back to `r1` with every new kernel) as a GitHub Release, tag `v<VERSION>`, with the mainline and vendor SD images and their checksums, and skips versions already released; its notes give the kernel of each image and what nixpkgs moved since the previous release: the packages of the system that changed version and the CVEs that nixpkgs commits name for them (`ci/nixpkgs-changes.sh`); on `develop`, publishes a pre-release `v<kernel>-dev.<run>` to try on the board, never marked as latest |
| `readme` | push to `main` or `develop` | rewrites the version tables and the download commands of this README from the files that pin them (`ci/readme-versions.py`) and commits the result when it changed; `kernel-bump` and `ci/promote.sh` do the same in their own commits |
| `kernel-bump` | nightly and by hand | pins the newest kernel.org release on which the base patches apply (latest stable first, then the newest release of the series pinned now) on `develop`, opens an issue for releases they do not apply on, and starts `build` unless a build already covers the pin |

A patch whose changes are already in the kernel (merged upstream, often as a
stable backport) is detected before it is applied, left out, and listed in one
standing issue so that the stack can drop it. A base patch that no longer
applies fails the build and opens an issue for that kernel version (later
failures on the same version comment on it; a green build closes it). An
optional patch that no longer applies is left out, the build goes on, and an
issue lists what was skipped.

## Download

Ready SD images are on the
[Releases](https://github.com/f-pd/nixos-a733/releases) page. To write one:

<!-- download:start -->
```
# mainline
sha256sum -c nixos-a733-v7.3.9-r23.img.zst.sha256
zstd -dc nixos-a733-v7.3.9-r23.img.zst | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress
# or vendor
sha256sum -c nixos-a733-vendor-v7.3.9-r23.img.zst.sha256
zstd -dc nixos-a733-vendor-v7.3.9-r23.img.zst | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress
```
<!-- download:end -->

Tags are `v<kernel>-r<n>`: the mainline kernel and the number of the release
on it. Pre-releases (`v<kernel>-dev.<n>`) are images from `develop`, published
to be tried on the board before a release. Builds of `develop` also keep the
vendor image as a workflow artifact for 30 days.

## Serial console

UART0 on the 40-pin header: pin 6 ground, pin 8 TX, pin 10 RX, 115200 baud,
`ttyS0`.

## First login

The generic images turn on `hardware.a733.welcome.enable`
(`modules/welcome.nix`, `modules/welcome-info.sh`).

Above the login prompt, on the serial console and, on the vendor image, on
HDMI (on the mainline image HDMI is written but not yet run on the board,
see `TODO.md`):

- the NixOS snowflake in the colours of the pride flag, one per lambda. Each
  time the prompt appears the colours turn around it twice and stop where
  they stay: the animation is drawn on the very rows the prompt then prints.
  Beside it the system in short: release, board, host, image, kernel, CPU,
  memory, address, SSH, the slogan;
- the hardware: CPU cores and clocks, memory, storage, the manufacturer's
  drivers (loaded or missing), Bluetooth;
- the versions: nixos-a733, NixOS, kernel, the U-Boot actually on the card
  (read from it, or the one the system is built with), kernel sources, boot
  blobs, firmware, GPU, video and NPU drivers;
- the network: each interface with its address and Wi-Fi network, the
  default route;
- the services: SSH, what is running, what failed;
- until the first login is done, what to do.

The snowflake takes 256 colours, which nearly every terminal has; one
that lacks them shows it without colours.
`hardware.a733.welcome.promptColours = "16"` works on any terminal, with
cyan in place of orange.

The screen is refreshed every 30 seconds while the prompt waits, and redrawn
when something changed (an address, a service). `a733-info` shows the same
overview once logged in.

The first login:

- Log in as `root` on the serial console (or on HDMI, vendor image). Root has no password
  yet, so none is asked, and the login prompt makes you choose one. You are
  then asked whether your terminal shows Nerd Font icons, for the board's
  hostname, for the SSH public key you will log in with, and for the name
  and the password of the main user, which can use `sudo`. Ctrl-C skips a
  question until the next root login.
- The answers become the board's own flake in `/etc/nixos`: hostname, main
  user with its key, SSH with keys only, unattended updates
  (`docs/updates.md`), the benchmarks (`modules/welcome-host`). Its `nixpkgs`
  follows the one of nixos-a733, so the kernel comes from the cache. The
  passwords stay on the board and never go into the flake.
- The board then needs the internet. With no network it offers to join a
  Wi-Fi network: it asks whether the antenna is connected, turns the radio
  on, lists the networks and asks for the password. A USB Ethernet adapter
  works too. It then downloads the latest release and switches to the new
  configuration, which takes several minutes, and says `DONE`.
- Interrupted, offline or failed: the board says `NOT DONE YET`, there and on
  the login screen. `a733-setup` goes on from where it stopped, after a
  reboot too, without asking again what it already knows.
- With a Nerd Font, `eza` shows icons and the `starship` prompt uses its
  Tokyo Night preset; without, both stay plain text, as they always do on the
  HDMI console. To change the answer: `echo yes > /var/lib/a733-welcome/icons`
  (or `no`), then log in again.
- Wi-Fi and Bluetooth are off: they share the antenna, and transmitting
  without it can burn the radio's amplifiers. Connect the antenna before you
  confirm it at the first login. The radio then stays on across reboots until
  `radio off`; `radio on` asks about the antenna again. `nmtui` joins another
  network.
- SSH starts once an account has a password, so not before the first login.
  It takes keys only: no password works over SSH, and root cannot log in.
- After every login: the snowflake and the system in short again, in as many
  colours as the terminal has (24-bit, 256 or 16). Over SSH, which has no
  screen above its login prompt, the whole overview follows, and a slogan.
  `hardware.a733.welcome.animation = false` keeps the snowflake still, here
  and above the prompt. `fastfetch` is still there for a longer list.
- Colours are Tokyo Night: the palette of the HDMI console, `btop` and
  `fastfetch`. Other tools use the 16 colours of your terminal, so on the
  serial console and over SSH they follow your terminal's theme.
- Installed: `a733-info`, `fastfetch`, `btop`, `starship`, `eza`, `bat`,
  `git`, `curl`, `wget`, `tmux`, `ripgrep`, `fd`, `tree`, `file`, with the
  shell aliases of CachyOS (`ls`, `ll`, `cat`, `..` and so on). No font is
  installed: the icons need a Nerd Font in the terminal you connect from.

A host's own configuration can add lines to the versions with
`hardware.a733.components` and to the drivers with `hardware.a733.drivers`.

## Benchmark

`a733-bench` runs the same measurements on any image and saves them to a
text file: CPU and memory (`sysbench`), SD card (`fio`), the GPU through
Vulkan and OpenCL (`vulkaninfo`, `clinfo`, `clpeak`), the video engine (H.264
1080p encode with `omxh264videoenc`), the NPU (the manufacturer's sample
network with `vpm_run`), temperatures before and after. A test whose tool or
driver is missing says `skipped`. To compare with the manufacturer's Debian,
copy `tools/a733-bench.sh` there and install its tools first (the list is at
the top of the script).

`btop` cannot show this GPU: it reads only NVIDIA, AMD, Intel and Apple GPUs.
The PowerVR driver exposes its frequency through devfreq
(`/sys/class/devfreq/*gpu*/cur_freq`) and its state in debugfs
(`/sys/kernel/debug/pvr/`).

## Boot logs without a serial adapter

The generic images write how far the boot got to the FAT partition of the SD
card (`FIRMWARE`, the first partition), which any computer can read. Power the
board off after a minute or two, put the card in a computer and open:

| File | Written by | What it says |
|------|------------|--------------|
| `a733-uboot.txt` | U-Boot (`boot.scr`) | script found, kernel, initrd and device tree loaded, overlays, kernel started |
| `a733-uboot-env.txt` | U-Boot | the whole U-Boot environment |
| `a733-initrd-*.txt` | stage 1 | status, kernel log, journal: root file system and driver problems |
| `a733-system-*.txt` | the booted system | the same plus the failed units, refreshed for five minutes |

No `a733-uboot.txt` means U-Boot never ran `boot.scr`: boot0, U-Boot or the
card itself. `a733-uboot.txt` without `a733-initrd-*` files means the kernel
did not get as far as stage 1. The status LED blinks in a heartbeat pattern
while the kernel runs, and on the vendor image the console is also on HDMI
(`tty1`).

`hardware.a733.bootLog.enable` turns the Linux part on for a host's own image;
`boot.scr` of the vendor variant always writes its file.

## Branches

Git flow: `main` holds releases, `develop` is the integration branch, work
happens on `feature/*`, fixes on `bugfix/*` and `hotfix/*`. A release goes
through `release/<version>`, where `ci/promote.sh` sets `VERSION`, is merged
into `main` and back into `develop`; the merge into `main` publishes it.

## License

GPL-3.0, see [LICENSE](LICENSE).
