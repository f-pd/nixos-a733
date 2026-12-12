# To do

Open work on the board, in order of priority. Items leave this file when
they are done; the record of what was found stays in `docs/` and in the
commit history.

## DSU frequency scaling

The cores scale, but the DSU (the cluster's shared L3 and interconnect)
stays at the 780 MHz the boot firmware sets: the Zero 3W device tree gives
it no operating points.

What the board showed (2026-12-12, speed bin 5):

- The DSU driver with the 780 MHz point alone runs, with or without the
  AXI divider change.
- A relock of the DSU's PLL while the DSU is parked on `pll-periph0-600m`
  stops the SoC at once, with no output.
- Parked on the oscillator (`cpu-slow`), the relock runs.
- At 910 MHz on 800 mV, the voltage the DSU table gives that point for
  bin 5, two cores locked up within seconds (hard lockup, RCU stalls).

To do:

1. Park the DSU on the oscillator during a relock: a property on the
   CPU clock controller, chosen per board.
2. Measure, point by point, the lowest voltage on VDD-CPUL (DCDC5) at
   which the DSU stays stable under a stress load, and add a margin.
   Never go above the vendor's maximum for the rail.
3. Give the Zero 3W its own DSU table with those voltages, and turn the
   DSU driver back on.

## Automatic updates and security

The board must stay safe once installed, before any service of its own
runs on it: updates from this repository's releases, with a rollback,
and the firmware never updated on its own.

## Bluetooth

Wi-Fi works on the board (2026-12-12: wlan0 associates on 5 GHz, Wi-Fi 6,
DHCP, Internet). Bluetooth does not: after `radio on` an `hci0` appears,
but `bluetoothctl` finds no controller.

To do: check `a733-bluetooth` (btattach, H4 at 1.5 Mbaud on UART1), the
firmware patch load over SDIO, the controller's address (an unconfigured
controller is hidden from `bluetoothctl`) and the UART flow control.

## PCIe and NVMe

The PCIe controller is on in the device tree and untested on the board:
check the link and the drive behind the expansion module.

## microSD card detect

PF6 never reports a card, so the slot is polled (`broken-cd`). Find out
why (pin bias, the transistor stage on sheet 12, the pin's function) and
go back to `cd-gpios`.

## Boot time

Measure where the boot waits before the login prompt
(`systemd-analyze critical-chain`) and remove any needless wait.

## Thermal limits

Check on the board that the CPU thermal zones, trip points and cooling
devices are registered now that the cores have operating points, and
decide whether the passive trip at 90 °C suits a board without a fan.
