# To do

Open work on the board, in order of priority. Items leave this file when
they are done; the record of what was found stays in `docs/` and in the
commit history.

## DSU frequency scaling: test on the board

The DSU's PLL changes rate in place with linear frequency modulation, as
the vendor kernel's clock driver would (patch
`a733-clk-sunxi-ng-a733-cpu-change-the-dsu-rate-in-place`), N rising one
step at a time. Stepping it by hand on the board (speed bin 5) found a
ceiling that follows the voltage: 858 MHz runs and 884 MHz hangs at
800 mV, 962 MHz runs and 988 MHz hangs at 950 mV, whatever the AXI
divider. The vendor kernel never scales the DSU (it stays at 780 MHz), so
the SoC table's upper points were never run. The Zero 3W keeps the points
up to 780 MHz at 800 mV and 910 MHz at 950 mV.

To do: boot, step the CPUs over their points under a stress load, hot,
and watch the DSU follow between 780 and 910 MHz without a hang.

## GPU and NPU: test on the board

The PowerVR BXM-4-64 is on (board patch `zero3w-...-enable-the-gpu`: DCDC4
at 960 mV, 1008 MHz) with Imagination's firmware `rogue_36.56.104.183_v1.fw`
(`gpu/`, not yet in upstream linux-firmware; its hash is pinned from a third
party and has to be checked once on a machine that reaches
gitlab.freedesktop.org). The NPU runs through etnaviv and Mesa's Teflon.
The generic image has `a733-bench` and `a733-npu-bench`
(`modules/bench.nix`, TensorFlow Lite built from source in `npu/`).

To do: boot, check that `powervr` loads its firmware and `etnaviv` finds
the NPU, then run `a733-bench`: vulkaninfo, vkmark, glmark2 (OpenGL ES
through Zink), clpeak (Rusticl on Zink), and MobileNet on the CPU and on
the NPU. Mesa's PowerVR Vulkan driver is experimental and Teflon's support
for this NPU is unknown: record what fails. The vendor kernel's GPU
firmware is for pvrsrvkm and does not load here.

## Automatic updates and security

The board must stay safe once installed, before any service of its own
runs on it: updates from this repository's releases, with a rollback,
and the firmware never updated on its own.

## Bluetooth

Works on the board (2026-12-13): after `radio on`, `a733-bluetooth` runs
`a733-bt-setup`, `hci0` comes up and a scan finds the devices around.

- The core answers only with BT_RST_N (PM2) low, held by a GPIO hog.
- `a733-bt-setup` (aic8800/bt-setup.c) sends HCI_Reset, the address
  (0xfc70), a configuration block (0xfc4d) and three mode commands
  (0xfc50, 0xfc51, 0xfc52), then attaches the H4 line discipline on the
  same open line: reopened, the core does not answer the kernel's
  HCI_Reset. The 0xfc4d block is the one of the AIC8800D80 rev u02
  Bluetooth patch; other AIC chips may need another.
- The address is derived from the SoC's chip ID (SID bytes 0x00-0x0f) as
  a locally administered one.

To do: the low power mode (BT_WAKE, BT_HOST_WAKE) is not used; the core
stays awake.

## PCIe and NVMe

The PCIe controller is on in the device tree and untested on the board:
check the link and the drive behind the expansion module.

## microSD card detect: test on the board

`cd-gpios` on PF6 is back, with the pin's pull-up the vendor device tree
asks for: the transistor stage on sheet 12 only pulls the pin down. To
do: boot with the card and check that it is detected, then pull and
insert it.

## Boot time

Measure where the boot waits before the login prompt
(`systemd-analyze critical-chain`) and remove any needless wait.

## Thermal limits

Check on the board that the CPU thermal zones, trip points and cooling
devices are registered now that the cores have operating points, and
decide whether the passive trip at 90 °C suits a board without a fan.

## Power profiles (low priority, if time allows)

Two or three NixOS profiles, quiet, normal and maximum, that pick the
cpufreq governor and a frequency cap per cluster, the cap on the A76
cores above all (the board is passively cooled). No EPP on this SoC and
no power-profiles-daemon driver for cpufreq-dt: a module of our own, or
tuned.
