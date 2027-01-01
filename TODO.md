# To do

Open work on the board, in order of priority. Items leave this file when
they are done; the record of what was found stays in `docs/` and in the
commit history.

## Board test of 7.3.9-r9 (2026-12-20)

The single test round of the mainline image, without a screen or a
camera on the board.

Works: boot to the login prompt in 21.5 s, no failed unit; microSD in
SDR104 at 150 MHz and 1.8 V, card detect sees the card; the CPUs over
all their points and the DSU between 780 and 910 MHz under a full load
for 60 s, no hang, 55.7 °C at most; the fan (pwm-fan, comes on by
itself); the GPU (Vulkan 1.2, vkmark 567, OpenGL ES 3.1 through Zink);
Wi-Fi and Bluetooth (scan, association, hci0 up); NVMe behind PCIe Gen3 x1, about
770 MB/s both ways, 175k/164k IOPS at 4 KiB, MSI-X; video encode H.264
at 1280x720.

Found and fixed (in develop, not yet tried on the board):

- Wi-Fi after a cold boot: the module enumerates but its SDIO function 2
  does not answer CMD52 (-110). `radio on` now power-cycles it first.
- HDMI: the controller reports a vendor PHY (HDMI_CONFIG2_ID 0xfe) and
  dw-hdmi gave up. The glue now runs the PHY sequence itself; needs a
  screen.
- aic8800_fdrv: an oops on the confirmation of an aborted scan
  (NetworkManager connecting during a scan), then a second one on rmmod.

Still open:

- Video decode: every frame comes out, but only the first (IDR) is
  right; from the first P frame on the pictures drift (22-26 dB against
  a software decode), H.264 and H.265 alike: reference or motion
  compensation setup of the A733 variant.
- Video decode H.265 at 1920x1080 resets the board (no oops printed:
  a bus hang or the watchdog).
- Video encode: H.264 at 1920x1080 and H.265 at any size time out with
  an IOMMU fault (`iova 0xffef8000`, master 0x8), likely an access past
  the end of a buffer that goes unnoticed without an IOMMU, where the
  encoder was brought up. `V4L2_CID_MPEG_VIDEO_HEADER_MODE` is missing,
  so FFmpeg only writes raw streams.
- NPU: Teflon crashed when it loaded, then every convolution hung. Fixed on a
  running 7.3.9-r20: the SRAM of the NPU was still mapped to the CPU, and Mesa
  lacked the fixes for this core (`gpu/mesa/npu/`). MobileNet v1 then gave the
  right class in 6.6 ms at 840 MHz (CPU 32 ms), 6000 runs without a hang. Run
  `a733-bench` again: it must end with `npu: ok` and glmark2 must name the
  PowerVR; note the time at the 480 MHz the device tree now asks for.
- OpenCL: Rusticl on Zink aborts (`Missing context feature
  set_global_binding`), `clinfo` crashes.
- microSD card detect (PF6): it saw the card in this test, but at another
  boot of the same device tree the kernel found the slot empty and the root
  never came up. The slot is polled again (`broken-cd`) until the pin is
  understood.
- HDMI audio waits for HDMI; camera untested (no sensor attached).
- Cosmetic: "cpufreq-dt is already registered" at boot (cpufreq works),
  no cp437 code page for the FAT boot partition, the PCIe node has no
  INTx `interrupt-map` (MSI-X works).
- The image lacks the tools of the tests: v4l2-ctl, FFmpeg, aplay,
  media-ctl, modetest, lspci, nvme-cli, iw, stress-ng.

## Vendor features on the mainline image

What the vendor image does and the mainline image does not yet. Each item
is brought to "written and built" first; the board test is one round for
all of them, on the first release that has them all.

On the board, for HDMI: `dmesg | grep -i hdmi`. If dw-hdmi says the PHY
type is unsupported, note the number it prints (HDMI_CONFIG2_ID): the glue
assumes the DWC HDMI 2.0 TX PHY. Then `modetest -c` and a console on a
1080p screen; 4K at 60 Hz needs the PHY tables above 340 MHz and
scrambling. The display engine drives one display: HDMI or, with
`hardware.a733.display = "usb-c"`, DisplayPort on the data port. Both at
once need mixer 1 of the display engine, not described yet.

For video decode: `v4l2-ctl -d /dev/video0 --list-formats-out` should list
MPEG-2, H.264 and H.265 slices; then a clip through GStreamer's
`v4l2slh264dec` or FFmpeg's `-hwaccel v4l2request`. A timeout ("frame
processing timed out") means the register layout differs from the H6's.

For video encode: `v4l2-ctl --list-devices` shows the encoder as
`cedrus-enc`. Make a raw NV12 clip once (for instance
`ffmpeg -f lavfi -i testsrc2=size=1280x720:rate=30 -frames:v 60
-pix_fmt nv12 -f rawvideo /tmp/in.nv12`), then
`v4l2-ctl -d /dev/videoN --set-fmt-video-out=width=1280,height=720,pixelformat=NV12
--set-fmt-video=pixelformat=H264 --stream-out-mmap --stream-mmap
--stream-from=/tmp/in.nv12 --stream-to=/tmp/out.h264` (`pixelformat=HEVC`
for H.265) and play `out.h264` back. A timeout means the engine never
finished: `modprobe sunxi-cedrus dump_coded=1` prints the bitstream
addresses and the first bytes of each frame. Then 1920x1080 and GStreamer's
`v4l2h264enc`.

For the camera, with an IMX219 module on the connector: `media-ctl -p`
shows the sensor (`imx219 <bus>-0010`) linked to `sun60i-csic`. Set the
sensor and the video node to the same mode and take frames:
`media-ctl -V '"imx219 <bus>-0010":0[fmt:SRGGB10_1X10/1920x1080]'`, then
`v4l2-ctl -d /dev/video1 --set-fmt-video=width=1920,height=1080,pixelformat=RG10
--stream-mmap --stream-count=10 --stream-to=/tmp/raw.bin` (the video node
number depends on the order the drivers load). No frames: `dmesg` with
`dyndbg` on the driver shows the DMA error status; check the D-PHY lane
count and the 24 MHz clock first.

For audio: `aplay -l` lists `HDMI` and `Bluetooth`; `speaker-test -D
hw:HDMI -c 2` on a screen with speakers. Bluetooth voice over the PCM pins
also needs the module to send SCO to its PCM pins rather than over HCI,
a setting of its firmware not looked into yet; until then headsets carry
SCO over HCI as usual.

| Feature | Mainline | Source |
|---|---|---|
| HDMI | written, builds: optional patches `a733-*hdmi*` (glue `sun60i_dw_hdmi`, TCON TV0, clocks), board patch `enable-hdmi`; the default display | vendor kernel (GPL): DesignWare HDMI 2.0 with the Synopsys PHY, pixel clock from the CCU |
| DisplayPort on the USB-C data port | written, builds: board patches `wire-displayport-...` and `add-displayport-in-place-of-hdmi`, `hardware.a733.display = "usb-c"`; pin assignments C, D, E; SBU bias for one plug orientation only | stack patches 0228-0358 (Cubie A7S), vendor device tree |
| Audio (HDMI, I2S0 on the header, I2S1 to Bluetooth) | written, builds: board patch `add-the-sound-cards`. Cards `HDMI` (I2S3; `DisplayPort` instead with `hardware.a733.display = "usb-c"`), `Bluetooth` (I2S1 to the module's PCM pins); I2S0 gets its header pins only, for an overlay with the attached codec. HDMI audio is stereo: more channels need I2S3's other three data lines mapped | stack patches 0150-0154 and DisplayPort audio (Cubie A7S), vendor device tree |
| Fan (PD5, PWM0 channel 5) | written, builds: board patch `add-the-fan`, active trips at 55 and 70 °C | vendor device tree |
| microSD UHS (1.8 V signalling) | written, builds: board patch `enable-uhs-on-the-microsd-card`, SDR50 and SDR104 at up to 150 MHz | stack series a733-a7s-sd-uhs, vendor device tree |
| Video decode | written, builds: the Cedrus series (optional patches `a733-*cedrus*`, see video encode) and `a733-arm64-dts-allwinner-a733-enable-the-video-decoder`. Stateless V4L2 with MPEG-2, H.264 and H.265 8-bit, as for the A523; VP9, AVS2 and 10-bit H.265 not yet | Armbian's A523 Cedrus variant, vendor kernel `cedar_ve` (clocks, top block reset) |
| Video encode | written, builds: optional patches `a733-wip-media-cedrus-a733-ve-encoder-...` to `a733-media-cedrus-fix-a733-h-264-subpix-...` (forked unchanged), `a733-media-cedrus-drive-the-a733-engines-through-their-binding` and `a733-arm64-dts-allwinner-a733-enable-the-video-encoder`. Stateful V4L2 encoder (`cedrus-enc`), NV12 in, H.264 (Baseline, Main, High, CAVLC and CABAC, P frames) and H.265 Main out, fixed QP or frame-level CBR/VBR; its authors run it on a Cubie A7A without the IOMMU, here it sits behind IOMMU 0. JPEG, B frames and the encoder's own rate control registers not yet | Bootlin's Cedrus H.264 encoder (V3s) as ported to the A733 in tcmichals/linux-cubie, register values from dumps of the vendor library; replaces our own A733 decoder patch, the rework covers both engines |
| Camera (MIPI CSI) | written, builds: optional patches `a733-media-sunxi-add-a-raw-capture-driver-for-the-a733-csic`, `a733-dt-bindings-media-...-add-the-inputs-and-the-isp` and `a733-arm64-dts-allwinner-a733-add-the-camera-inputs`, board patch `add-the-imx219-camera`. Raw Bayer capture (8, 10, 12 bit) from MIPI port 0 through parser 0 and DMA 0, IMX219 on its mainline driver; the ISP is not used (the vendor's needs the closed `libAWIspApi`), colour comes from libcamera's software ISP, which still has to learn the driver name. Ports 1 and 2, the other DMA channels and the ISP not yet | vendor kernel `vin` (GPL): `combo_csi`, `parser`, `dma140`, `top` registers and start order; vendor device tree for the connector |

## GPU and NPU

The PowerVR BXM-4-64 is on (board patch `zero3w-...-enable-the-gpu`: DCDC4
at 960 mV, 1008 MHz) with Imagination's firmware `rogue_36.56.104.183_v1.fw`
(`gpu/`, not yet in upstream linux-firmware; its hash is pinned from a third
party and has to be checked once on a machine that reaches
gitlab.freedesktop.org). The NPU runs through etnaviv and Mesa's Teflon.
The generic image has `a733-bench` and `a733-npu-bench`
(`modules/bench.nix`, TensorFlow Lite built from source in `npu/`).

The GPU works on the board (see the test of 7.3.9-r9), and so does the NPU. Its
convolutions match exact arithmetic byte for byte (27 layers of MobileNet v1);
the CPU's rounding is off by up to 1 per layer, so the two scores differ a
little and `a733-npu-bench` compares the first class. To do: the NPU's other
operating points, which need its speed bin and a higher VDD-SYS; OpenCL through Rusticl, which aborts; check the
firmware hash from gitlab.freedesktop.org.

## Unattended updates: test on the board

`hardware.a733.update` (`docs/updates.md`) and the watchdog in U-Boot
(patch 0007) are in the tree, untested on the board. The firmware has to be
written to the card by hand once.

To do, in order:

- Write the new firmware; `echo c > /proc/sysrq-trigger` resets the board
  within 30 s; U-Boot's `wdt stop` still works at the prompt.
- Check that the first release with the `pointer` job reaches GHCR and that
  the package is public, so the board can pull it anonymously.
- On a host flake with `hardware.a733.update.enable`: a release arrives with
  no one at the keyboard; a generation with a broken service goes back with
  a `switch` and an alert; one with `init=/bin/false` comes back through the
  watchdog on the old default; the next night does not try it again; the
  LED stays on until `a733-update ack`; `a733-update test-notify` reaches
  each notifier.
- kexec on the A733 hangs (7.3.9 to 7.3.11, no output past the shutdown; the
  same kernel starts with a normal restart), so the trial of a new kernel is
  a restart. Left to cover: a kernel that hangs before systemd starts stays
  the default, which takes boot counting in U-Boot.
- Boot counting with systemd-boot through U-Boot's UEFI
  (`boot.loader.systemd-boot.bootCounting`): try it on the board; it needs a
  bigger FAT partition for the kernels. If it does not work, U-Boot's own
  boot counter in RTC GP_DATA_REG7 (as on the Cubie A7S of
  `f-pd/a733-bootchain`), which needs a way for Linux to clear it.

## Live status dashboard

A terminal dashboard in the spirit of btop, for watching the board in real
time over SSH or on the serial console: per-core load and frequency, the
DSU frequency, temperatures of every thermal zone, the PMIC rails that have
a reading, memory, disks (SD, NVMe), network rates, Wi-Fi signal, the state
of the services and of unattended updates.

## USB-C dock on the data port

Planned, after unattended updates. A dock with Ethernet, power delivery,
HDMI, USB-C and USB-A on the Type-C data port needs three things on the
Zero 3W. The vendor kernel (GPL) supports DisplayPort alt mode on this
board and is the reference to reuse: the dual-role connector node with the
alt mode 0xff01, and `lane_invert` on combophy0. The DP encoder and the
combo PHY are already in the stack (patches 0228 to 0357).

- DisplayPort out: in the device tree (board patch
  `enable-displayport-on-the-usb-c-data-port`), untested. The vendor caps
  the pixel clock to about 1080p60 while USB 3 is on; that limit is in
  software. Hot plug detect needs nothing more: the mainline FUSB302
  driver registers the HPD bridge itself.
- SBU bias: SBU1-DC (PL10) and SBU2-DC (PL11) are fixed for a plug the
  right way up; with the plug flipped the bias, and maybe the AUX
  polarity, are reversed. If the flipped plug fails, drive them from the
  orientation.
- The Type-C port as dual role (DRP) with data role swap, as in the vendor
  device tree (sink 5 V 2 A, source 1.2 A), instead of the fixed source and
  host at 5 V 900 mA of today.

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

Works on the board (Gen3 x1, see the test of 7.3.9-r9). To do: the
`interrupt-map` for INTx, and L1 substates (off today).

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
