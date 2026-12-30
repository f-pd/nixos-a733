# Mainline kernel for the Orange Pi Zero 3W

What the `latest` kernel track is built from, what its device tree for the board describes,
and what is left. Nothing here has run on the board: the patches apply, the tree compiles
with `dtc`, and CI builds the kernel and the image. `docs/bring-up.md`, step 5, is the plan
for the first boot.

## Base: an assumption to be confirmed

`SPEC.md` D1 recommends patch stack A, `DockSeed/a7s-linux-mainline`, as the single base and
is still open. This work uses it, so that there is something to build and review. If the
maintainer decides otherwise, `patches/` is regenerated from another stack and the board's
device tree is rewritten for its bindings; nothing else depends on the choice.

| Item | Value |
|---|---|
| Kernel | the release in `kernel/version.json`, moved by `kernel-bump` (the current one is in the README's Builds table); the stack is written for 7.3.7 |
| Stack | `DockSeed/a7s-linux-mainline` @ `4f20394e5489` (release `v7.3.7-R1`), 375 patches, GPL-2.0-only, tested by its author on the Radxa Cubie A7S only |
| Vendored as | `patches/base/` (242) and `patches/optional/` (133), unchanged, with their authors' trailers; `patches/index.json` names the origin of each |
| Ours | one base patch, `a733-clk-sunxi-ng-a733-cpu-change-the-dsu-rate-in-place.patch` (the DSU's PLL changes rate in place, after the vendor kernel), and the board layer (`patches/board/`): the board's compatible and `sun60i-a733-orangepi-zero3w.dts`. They are applied only to build the device tree (`kernel/dtbs.nix`, flake output `dtbs`), not to the kernel source, so a change to the board's device tree does not rebuild the kernel |

`SPEC.md` D7 keeps third-party *boot chain* patches out of the tree. For the kernel, section 6
of the same document says patch stacks are vendored, and that is what this is.

### The two layers

The build applies every base patch, then every optional one, and skips an optional patch
that does not apply (`kernel/source.nix`). The stack is one series in one order, so the split
has to respect it: `patches/import-stack.py` sends the display, GPU, video, camera, NPU and
audio series to the optional layer, plus five series that are not multimedia but are written
on top of those and need the context they leave (the crypto engine, the Cubie's EEPROM, the
ADC, the header pin groups, a second set of bank supplies). With that split all 375 apply to
7.3.7 and 7.3.8 in layer order; `import-stack.py --check <kernel tree>` repeats the test.

Our device tree is in the board layer, applied on top of the base and optional layers when the device tree is built; it only refers to nodes the base layer provides.
That is why it has no HDMI, GPU or ADC yet.

### Refreshing the stack

```
git clone https://github.com/DockSeed/a7s-linux-mainline
git -C a7s-linux-mainline checkout v<release>-R<n>
python3 patches/import-stack.py a7s-linux-mainline --check <unpacked linux-<release>, in git>
```

The script rewrites the imported files and their index entries and keeps ours, and keeps the
`supersededIn` notes of imported patches (`patches/default.nix`). Import a release tag of the
stack, not its branch head.

## The device tree

Written from `docs/zero3w-wiring.md` (schematic V1.2) with the bindings of the stack, on the
model of its Cubie A7S tree.

| Described | How |
|---|---|
| Console | UART0 on PB9, PB10 |
| Oscillator | 26 MHz |
| BL31 | `reserved-memory`, `0x40000000`, 256 KiB, `no-map` |
| microSD | `mmc0`, 4 bit, card supply from DCDC1; UHS SDR50 and SDR104 up to 150 MHz (the vendor's cap), bank PF switching between VCC-IO and VCC18-PF (CLDO5) through the pin state, as on the Cubie A7S; not yet run on the board. Card detect on PF6, low with a card, with the pin's pull-up as in the vendor device tree; without it PF6 never reported a card (2026-12-12). Not yet run on the board with the pull-up |
| PMIC | AXP318W at `0x36` on `r_i2c0`, interrupt on NMI. Three outputs are named, always on, at the schematic's voltage: DCDC1 (3.3 V), DCDC8 (1.8 V), SWOUT2 (`VCC-IO`). Every other output is left as the boot chain set it |
| Pin bank supplies | PB, PD, PE, PF from SWOUT2; PC, PG, PH, PJ, PK, PM from DCDC8; PL not named (it carries the PMIC's own bus) |
| Type-C data port | FUSB302 at `0x22` on `r_i2c1` (PL12, PL13), interrupt PL9, VBUS switch on PL8; USB host on the DWC3 (`usb3`), its USB 2 PHY and the combo PHY with orientation switching |
| Type-C power port | USB0 as a peripheral |
| PCIe | one lane, reset on PD22, `PCIE_PWREN_H` (PD23) as the adapter's supply enable |
| LED | PL7, heartbeat |
| CPU frequency scaling | DCDC5 (`vdd-cpul`, the six Cortex-A55) and DCDC3 (`vdd-cpub`, the two Cortex-A76) are named, 800-1050 mV, and the cores use the SoC's operating point tables: on the board (speed bin 5) the A55 run 247-1794 MHz and the A76 247-2002 MHz, at 800-950 mV and 800-1000 mV under load (2026-12-12) |
| GPU | PowerVR BXM-4-64 on DCDC4 (`vdd-gpu`, fixed at 960 mV, always on) at the SoC's one point, 1008 MHz from the GPU PLL, as on the Cubie A7S; firmware `rogue_36.56.104.183_v1.fw` from Imagination's linux-firmware (`gpu/`), Mesa's PowerVR Vulkan driver. Not yet run on the board |
| NPU | Vivante, `okay` in the SoC's tree, etnaviv and Mesa's Teflon delegate with `gpu/mesa/npu/`; no firmware. The kernel hands it its SRAM and runs it at 480 MHz, which 0.8 V allows. Works on the board |
| Fan | `pwm-fan` on PWM0 channel 5 (PD5, mux 7), 40 kHz, the vendor's five levels, supply VCC-5V as on sheet 5; both CPU thermal zones start it at 55 °C and run it flat out from 70 °C. Not yet run on the board |
| HDMI | the default display: mixer 0, TCON TV0 (number 4 in the display engine's mux), the DesignWare HDMI 2.0 controller with its Synopsys PHY. The glue (`sun60i_dw_hdmi`, ours, after the vendor kernel's `sunxi_hdmi`, `phy_snps`, `phy_top`) writes the vendor's PHY tables, powers the PHY from its top block, takes the pixel clock from the CCU's `hdmi-tv` on PLL_VIDEO1 through VO1 (the vendor's "ccmu" source; the vendor board uses the PHY's own PLL) and selects the board's reference resistor. Supplies DCDC2 (left at the boot chain's voltage) and CLDO2. Not yet run on the board |
| DisplayPort | in place of HDMI, `hardware.a733.display = "usb-c"` (tree `sun60i-a733-orangepi-zero3w-usb-c-dp.dtb`, the base tree with an overlay) on the Type-C data port: mixer 0, TCON TV1, the DisplayPort transmitter, combo PHY 0 with the DisplayPort lanes inverted (the vendor's `lane_invert`), AUX on SBU; alternate mode with pin assignments C, D and E through the FUSB302, which hands the hot plug state to DRM. SBU1-DC and SBU2-DC (PL10, PL11) are set for a plug the right way up. Not yet run on the board |
| Audio | I2S3 into the HDMI transmitter (dw-hdmi's I2S input, card `HDMI`) or, with the DisplayPort tree, into the DisplayPort transmitter (card `DisplayPort`); I2S1 on PG11 to PG14 to the Bluetooth module's PCM pins (card `Bluetooth`, DSP A, two 16-bit slots, as the vendor tree); I2S0's pins on the 40-pin header (7, 12, 35, 38, 40) described, the controller left off. Not yet run on the board |
| Video decoder | Cedrus on the A733 decoder (`video-codec@1c0e000`): MPEG-2, H.264 and H.265 8-bit with the H6's register programming, module clock 624 MHz from VE0PLL, behind IOMMU 1. Not yet run on the board |
| Video encoder | Cedrus on the A733 encoder (`video-codec@1c10000`, top block at `+0x800`): stateful H.264 and H.265 from NV12, the encoder of tcmichals/linux-cubie (Bootlin's V3s encoder ported to the A733), module clock 400 MHz from VE1PLL, behind IOMMU 0. Not yet run on the board |
| Camera | the connector as in the vendor tree: IMX219 at `0x10` on I2C11 (PE7, PE8), 24 MHz from CSI master clock 1 on PE5, XCLR on PE6, two data lanes on MIPI port 0 (PK0 to PK9). The CSIC driver (`sun60i_csic`, ours, with the register programming of the vendor's `vin`) captures raw Bayer frames through parser 0 and DMA 0; CSIC and ISP clocks at 300 MHz from PLL_PERIPH0, behind IOMMU 0. The module makes its own rails from DCDC1. Not yet run on the board |
| DSU frequency scaling | the SoC's DSU table on DCDC5, shared with the A55 as in the vendor device tree; the DSU's PLL changes rate in place with linear frequency modulation, as in the vendor kernel, and the AXI divider is left as the boot firmware set it. Not yet run on the board. Before (2026-12-12): a relock parked on `pll-periph0-600m` stopped the SoC; at 910 MHz, reached through a park on the oscillator, two cores locked up |

Left out, and why:

| Not described | Reason |
|---|---|
| 32 kHz crystal | marked optional in the schematic; whether Y2 is fitted has to be seen on the board |
| Header functions, LCD, touch | nothing to attach yet |
| Camera ISP | the vendor drives it through the closed `libAWIspApi`; raw frames go to libcamera's software ISP instead |
| Inputs of the PMIC's regulator groups | the schematic sheet was not read for them |

## Kernel configuration

`kernel/config.nix`: the arm64 defconfig and the NixOS common configuration, plus what the
board needs before modules can load (the four clock controllers, the two pin controllers, the
PMIC and its regulators, the RTC, the power domains, the SID, PCIe) built in, and USB, the
Type-C controller, PWM and the watchdog as modules. Suspend is not turned off here although
the stack's own configuration does that because suspend resets the board: do not suspend.

## What CI shows

The `mainline` job of `build.yml` patches the source, lists optional patches that did not
apply, builds the kernel, checks that `dtbs/allwinner/sun60i-a733-orangepi-zero3w.dtb` is
in it, and builds the generic image with the firmware at 128 KiB. The image holds the PHY
training firmware, so it is neither cached nor uploaded.

## Left to do

1. Boot it (`docs/bring-up.md`, step 5) and correct the tree from what the board says.
2. D1: confirm the stack.
3. A second device tree patch in the optional layer: DisplayPort on the data port. GPU and NPU: run on the board (`TODO.md`).
4. DSU frequency scaling: run the in-place rate change on the board under a stress load.
5. Wi-Fi and Bluetooth: done in a second board patch (SMHC1 with WL_REG_ON as a fixed regulator for vmmc, UART1, Bluetooth GPIOs) and `aic8800/` with `modules/wireless.nix`; on the board Wi-Fi works (wlan0 associates, DHCP, Internet), and Bluetooth works with BT_RST_N held low and `a733-bt-setup` sending the core its setup before it attaches the HCI.
6. HDMI: written (glue `sun60i_dw_hdmi`), not yet run on the board.
7. The `lts` track (D1): nothing done.
