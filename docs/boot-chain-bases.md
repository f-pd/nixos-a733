# Mainline boot chain: bases, layout and what is ours

How the firmware for the Orange Pi Zero 3W is put together (`SPEC.md` D2, D7, section 3.3):
which trees it is built from and why, what our patches change, where things sit in memory and
on the card, and what is not known yet. Trees were read on 2026-11-13. Nothing here has run on
the board; `docs/bring-up.md` is the plan for the first session with it.

```
BROM -> U-Boot SPL (our DRAM library, PHY training firmware) -> BL31 (TF-A) -> U-Boot
```

One file, `u-boot-sunxi-with-spl.bin`, at 128 KiB on the card.

## Bases

The maintainer's rule: the most reliable existing branch is the base, our own patches go on
top. Until 2026-12-13 third-party patch sets were read, not imported; since then open code is
forked and only blobs are kept out (D7), so the DockSeed set is taken from `f-pd/a733-bootchain`.

### U-Boot: `radxa/u-boot`, branch `u-boot-dlan17`, `d79733d67cc5`

| Candidate | State on 2026-11-13 | Verdict |
|---|---|---|
| upstream master | no `MACH_SUN60I_A733`; the series that adds it is at v3 since 2026-01 | nothing to build on |
| `dlan17/u-boot`, `allwinner/A733/boot-2026.04`, `boot`, `next` | the development branches of the series' author; rebased, three of them, each for a different way of booting | moving targets |
| `radxa/u-boot`, `u-boot-dlan17` | v2026.07 with the A733 work on top, maintained by the board vendor (last commit 2026-11-11), the base of the one chain known to boot an A733 board without boot0 (`DockSeed/a733-bootchain`, two Cubie A7S) | **base** |

It has what the port needs and nothing else has in one place: the A733 clock, pin, MMC and
GPADC code, the AXP318W tables, the eGON and FIT handling for this SoC, and two A733 boards to
model a third on.

What it does not have, and our patches add: a way to boot without the DRAM blob. In that tree
the SPL carries Radxa's `ddr.bin`; an AArch32 hook copies it to SRAM and runs it before the
SPL proper starts, and the SPL only reads the size it returned.

### TF-A: upstream `3d425f4f4598` with the series of `f-pd/a733-bootchain`

Since 2026-12-13 (D7 amended): upstream TF-A at the commit `DockSeed/a733-bootchain` builds on,
then the 17 TF-A patches of its fork `f-pd/a733-bootchain` (`797a561`), unchanged: the A733
platform, native PSCI `CPU_SUSPEND` (core idle), the Cortex-A76 errata, DSU cluster power,
the backup CPU PLL, power-off through the AXP318W. Ours on top: BL31 from DRAM. The U-Boot
tree keeps its base, plus four SoC patches of the fork (crypto engine, its TRNG, JTAG pins
back to IO disable). Until then, the base was:

### (until 2026-12-13) TF-A: `dlan17/trusted-firmware-a`, branch `A733`, `f4c0b0dba78a`

| Candidate | State on 2026-11-13 | Verdict |
|---|---|---|
| upstream master | no A733 platform, no A523 either | would mean writing the platform |
| `DockSeed/a733-bootchain` | upstream master plus 17 patches; a patch set, not a branch, and D7 rules out importing it | reference |
| `dlan17/trusted-firmware-a`, `A733` | TF-A v2.12 (2025-01), Jernej Skrabec's unmerged A523 series, one commit adding the A733 (2025-09); "tested only with power on/off" by its author; what `dlan17/a733` documents for booting an A7A | **base** |

It is the only branch with the platform. Its weaknesses are on record: fourteen months old,
three of its commits are marked as hacks or to be cleaned by their author, PSCI beyond CPU on
and off is untested, and it has none of the A76 errata work of the DockSeed set. It is enough
to reach U-Boot and to bring up the cores; before the chain is trusted for anything else the
errata and the power management need our own patches, with the DockSeed set as reference.

## Our patches

In `bootloader/patches/`, applied by the derivations in the order of `bootloader/sources.json`.

| Patch | What it does |
|---|---|
| U-Boot 0001 | `SUNXI_A733_DRAM_SOURCE`: the boot hook no longer copies and runs a blob, it only switches to AArch64. BL31 moves to DRAM (`0x40000000`) and the SCP image goes, for an SPL built that way |
| U-Boot 0002 | builds the DRAM library into the SPL and implements its platform interface: register access, polling with a 5 s timeout, delays, the DRAM rails on the AXP318W through a small polling driver for R_TWI0, the memory strap on GPADC channel 1. Links the PHY firmware from the file named by `A733_DRAM_PAYLOAD`. Does what boot0 does before DRAM init and nothing else in the SPL does (see below) |
| U-Boot 0003 | the SPL clocks the card from the 24 MHz oscillator, not from PLL_PERI0 |
| U-Boot 0004 | the board: `orangepi_zero3w_defconfig` and `sun60i-a733-orangepi-zero3w.dts` (UART0 on PB9/PB10, microSD on mmc0, PMIC on R_TWI0, USB0 as a host with keyboard and storage, from `docs/zero3w-wiring.md`) |
| U-Boot 0005 | `SUNXI_A733_VENDOR_CLOCKS`, on by default: the system supply, the CPU PLLs and the bus clock as boot0 sets them (see below) |
| TF-A 0001 | BL31 runs from DRAM by default on the A733, as on the H616, on top of the `f-pd/a733-bootchain` series |
| U-Boot 0006 | the crypto engine RNG in the board's defconfig (driver from `f-pd/a733-bootchain`) |
| (dropped 2026-12-13) TF-A 0002 | power-off through the AXP318W: the `f-pd/a733-bootchain` series has its own |

The DRAM library itself is not a patch: `bootloader/u-boot.nix` copies `bootloader/dram/include`
and `src` into `arch/arm/mach-sunxi/a733_dram/` of the U-Boot tree, so there is one copy of it,
the one `make -C bootloader/dram check` tests.

## What boot0 does before DRAM init, and what our SPL does about it

From `docs/dram-init-spec.md`, "boot0 before and after the DRAM routine, in registers". In the
base tree the blob did these things; without it they are ours.

| boot0 | Our SPL |
|---|---|
| UART0 gate, reset, pins, divisor 13 for 115200 at 24 MHz | U-Boot's own console setup, same divisor |
| PMIC first contact: ID register `0x0e` must read 3; DCDC4 on; bit 7 of `0x13`–`0x1a` | the same, in the glue; a wrong ID stops DRAM init |
| `0xa7070025` to `0x08000144`, twice; DCDC2 (register `0x13`) to code `0x1e`, 800 mV, and on (bit 1 of `0x10`) | the same, with `SUNXI_A733_VENDOR_CLOCKS`; a PMIC error here stops DRAM init |
| bit 24 of thirteen PLL registers | the same, in the glue |
| the three CPU PLLs, factors by the oscillator that bits 14–15 of `0x07090160` report (26 MHz: 1014, 1014 and 780 MHz), then the cores switched to them at `+0x1c` | the same sequence, with `SUNXI_A733_VENDOR_CLOCKS`. A PLL that does not lock within 10 ms leaves the CPU clocks as they are and DRAM init goes on, where boot0 would wait for ever |
| bus clock switch at `CCU+0x518`, `0x07010010`, `CCU+0x580` | the same, with `SUNXI_A733_VENDOR_CLOCKS`; see "Not known", item 3, for the one field that is assumed |
| GPADC clock, gate and reset, then setup | the same, in the glue |
| strap: three samples averaged, repeated until stable within 5 mV, 2 s at most | the same; unlike boot0, no data from the GPADC stops DRAM init instead of selecting block 0 |
| a write of `0xc` to `0x07090000` after the GPADC setup | the same, with `SUNXI_A733_VENDOR_CLOCKS`, after the strap is read; purpose not known |
| DRAM rails by its regulator table | the same table: ELDO1 at "1080 mV" is code 23, 1075 mV, as in boot0 |
| MMC0 from the 24 MHz oscillator, card capped at 25 MHz | U-Boot 0003: the SPL uses the oscillator for every card clock |
| after DRAM: no register write | nothing to do |

## The PHY training firmware

The DRAM PHY trains with firmware that runs inside the PHY (`docs/dram-init-spec.md`, "PHY
firmware"). It cannot be replaced and has no redistribution grant.

- `bootloader/dram-payload.nix` cuts it out of the manufacturer's boot0 at build time: the
  eight ranges the LPDDR5 path reads, 72 678 bytes, by the offsets of the specification.
- The SPL links that file (`a733_dram_payload` to `a733_dram_payload_end`). It is never in
  the tree.
- Every derivation that holds it has `nopublish` in its name: the payload, the firmware.
  The Cachix push filter of the three workflows drops those paths; images were already
  dropped. Nothing of it is uploaded as a workflow artifact or attached to a release.
- `spl-zero-payload` is the same SPL with zeros in place of the firmware. That one is
  uploaded by CI, ELF and map included.

## Memory layout

| What | Where | Source |
|---|---|---|
| SPL image, as the BROM loads it | SRAM `0x47000`; code from `0x47060` | U-Boot `SPL_TEXT_BASE`, FEL tool `spl_addr` |
| SPL size limit | `0x29000` from `0x47060`, so the image ends below `0x71000` | `SPL_MAX_SIZE` in our defconfig; the FEL tool keeps its own data from `0x71000` |
| SPL as built on 2026-11-13 | 147 456 bytes: `0x47000` to `0x6b000`, 24 576 bytes below the limit. Code 48.7 KiB, the PHY firmware 71 KiB, library tables and other data 19 KiB | CI, `u-boot-spl.map` in the artifact |
| SPL early stack, with the pre-DRAM heap below it | down from `0x90000` | `SPL_STACK` in our defconfig; see "Not known" |
| SPL BSS, stack and heap after DRAM init | DRAM `0x4ff80000`, `0x4fe00000` | as in the base tree |
| FIT, as read from the card | DRAM `0x47a00000` | as in the base tree |
| BL31 | DRAM `0x40000000`, 256 KiB reserved | TF-A `SUNXI_BL31_IN_DRAM`, U-Boot `SUNXI_BL31_BASE` |
| U-Boot | DRAM `0x4a000000` | as in the base tree |

Why BL31 moved: the base trees put it in SRAM at `0x62000`. Their SPL is done with DRAM before
it starts and the blob's copy in the image is dead weight by then. Ours runs DRAM init from
SRAM and its image, with the PHY firmware, covers `0x62000`: loading BL31 there would
overwrite the SPL while it runs.

Consequence for the kernel: the first 256 KiB of DRAM belong to BL31. TF-A adds a
`reserved-memory` node to the device tree it finds at U-Boot's address, which covers U-Boot.
The kernel's own device tree needs the same reservation (`0x40000000`, `0x40000`), as the H616
trees have.

## On the card

| Item | Offset | Notes |
|---|---|---|
| GPT | 0 to 17 KiB | |
| `u-boot-sunxi-with-spl.bin` | 128 KiB (sector 256) | the BROM looks for an eGON image at 8 KiB and at 128 KiB |
| FIT inside it | `0x4a000` into the file | U-Boot `SYS_MMCSD_RAW_MODE_U_BOOT_SECTOR=0x250`, binman `min-size` of the SPL blob |
| first partition | 32 MiB | `sdImage.firmwarePartitionOffset` |

`ci/check-firmware.py` checks this on the built file: eGON magic, length and checksum, the SPL
signature, the SPL size against the FEL limit, the FIT at `0x4a000`, U-Boot and BL31 at their
addresses with BL31 entered first, no SCP image, and the end of the file before the first
partition.

## USB in U-Boot

The base tree drives USB0 and USB1 of the SoC (EHCI, OHCI, the MUSB controller and their PHY).
It has no driver for USB2, the DWC3 controller with its USB 2 and combo PHYs.

On the Zero 3W (`docs/zero3w-wiring.md`, "USB") USB1 reaches no connector, the Type-C data
port is on USB2, and USB0 is on the Type-C port the board is powered through: fixed pull-downs
on CC, no VBUS switch. So the one port U-Boot can use is the power port, as a host, and only
with something that puts 5 V into that port while passing data: a powered hub or a Type-C
adapter with power input. A keyboard or a stick there works at the prompt (`usb start` is
run before it; `usb storage`, `usb tree`). The data port needs a DWC3 glue and two PHY
drivers ported from the kernel patches: not done.

## What TF-A lacks for this board

| Function | State |
|---|---|
| CPU on and off | in the base branch, tested by its author on a Radxa board |
| System reset | in the base branch: the reset register of the R-domain watchdog (`0x07021008`) |
| System off | the `f-pd/a733-bootchain` power-off patch (before: our TF-A 0002): AXP318W register `0x55` bit 7 over R_TWI0. Nothing is needed from the analysis side: the register is in the public AXP318W kernel series |
| CPU suspend, idle states | not there: the idle state table is empty. The DockSeed set has CPU_SUSPEND; the kernel patches do not rely on it (`cpuidle-psci-no-suspend`) |
| System suspend | not there, and the kernel patch stack turns suspend off because it resets the board |
| Cortex-A76 errata | none enabled: `allwinner-common-a76.mk` of the base carries the A55 list commented out. Which revision of the A76 the A733 has, and so which errata apply, has to be read from the board (`MIDR_EL1`) or taken from the DockSeed set |
| Cortex-A55 errata | `ERRATA_A55_1530923` only |
| Secure memory, TZC | as the base branch leaves it |

## Watchdog

`SPEC.md` 3.3 says U-Boot hands a running watchdog to Linux. The base tree does not start
the watchdog (`WATCHDOG_AUTOSTART` is off for sunxi); our patch 0007 turns the autostart on
and moves it from WDT0 to WDT_CPUS (`watchdog@7021000`), the watchdog the kernel device tree
drives, as the Cubie A7S patches of `f-pd/a733-bootchain` do. WDT0 is disabled in U-Boot's
device tree because it does not reliably reset the SoC.

The timeout is 16 s. The kernel's `sunxi_wdt` is built in and keeps a watchdog it finds
running, and systemd feeds it from userspace. To debug at the U-Boot prompt without a reset,
`wdt dev watchdog@7021000` then `wdt stop`.

## Verification without the board

| Check | Where | Shows |
|---|---|---|
| `make -C bootloader/dram check` | CI on every push, and locally | the library issues the register writes of the reference scripts, with the whole and with the packed payload |
| flake evaluation | CI on every push | the derivations and the image module evaluate |
| firmware build | CI job `firmware` of `build.yml` | the patches apply, the SPL links with the library and fits its limit |
| `ci/check-firmware.py` | same job | the image layout above |
| SPL with zero payload | artifact `a733-spl-zero-payload` of the same job: `sunxi-spl.bin`, the ELF `u-boot-spl` with symbols, its map, the `.config`, `bl31.elf`, checksums | lets the analysis side run the SPL's DRAM path (`sunxi_dram_init`) against the register model, after putting the packed payload at `a733_dram_payload` |

None of this shows that the board boots.

## Not known

What the chain depends on and neither the public trees nor our documents settle. The analysis
side settled the rest on 2026-11-13 (clocks before DRAM init, PMIC encodings, the strap, the
SRAM range, what boot0 leaves behind); those are in the table above.

1. **Crystal.** Settled by the analysis side: the crystal is 26 MHz, the boot ROM's reference
   PLL makes the 24 MHz that the CCU domain runs on, and only the CPU PLLs see 26 MHz. See
   "Reference clock" in `docs/dram-init-spec.md`. The console divisor and the delays are right
   as they are. What is left for the board: confirm that `0x07090160` bits 14–15 read 2.
2. **PLL_PERI0 for U-Boot proper.** The SPL no longer needs it. U-Boot proper still takes
   faster card clocks from it, as it does on the chain with the blob, where it works on what
   the boot ROM left plus bit 24.
3. **The bus clock switch and the CPU PLLs.** Our SPL now does them as the specification
   describes boot0 doing them. Four readings of that text are ours and are with the analysis
   side: which bits of `CCU+0x518` are cleared (the code clears the source field, bits 24–26);
   that nothing but source, update and gate is written to `CCU+0x580`; that the cores are
   switched after all three PLLs have locked; and that only the PLLs and the switch are skipped
   with a 19.2 MHz oscillator. `CONFIG_SUNXI_A733_VENDOR_CLOCKS=n` takes all of it out.
4. **R_TWI0 clock.** The polling driver sets its divider for 100 kHz from a 24 MHz bus clock;
   the actual bus clock is not known. Any plausible value gives a rate the PMIC accepts.
5. **SRAM in FEL mode.** `0x47000`–`0xc9500` is RAM and boot0 itself puts its stack at
   `0x8d000`, so the early stack below `0x90000` is sound for a boot from the card. Whether
   the boot ROM keeps anything of its own there in FEL mode is not known.
6. **TF-A on this board.** The branch was tested by its author for power on and off on a
   Radxa board; BL31 in DRAM on the A733 has not run anywhere.
7. **USB in U-Boot.** USB0 is enabled on the model of the two Radxa boards of the base tree;
   on this board it is the power port. `usb start` runs before the prompt (U-Boot's default
   with a USB keyboard configured), so a fault in the USB PHY setup would show there.
