# AIC8800D80 Wi-Fi and Bluetooth on the mainline kernel

The Orange Pi Zero 3W carries a Cdtech 20800D8 module with an AIC8800D80:
Wi-Fi on SDIO (SMHC1), Bluetooth HCI on UART1. Mainline has no driver for
it yet.

## Driver

AIC Semiconductor is upstreaming a GPL-2.0 FullMAC driver for the D80 U02 on
SDIO (series "wifi: aic: add AIC8800D80 SDIO FullMAC driver" on
linux-wireless). `sources.json` pins the RFC v3 tree as the Radxa Cubie A5E
port keeps it building and running (`tcmichals/cubie-a5e`, `aic8800-rfcv3`).
`patches/` adds:

| Patch | What it does |
|-------|--------------|
| `0001` | builds against Linux 7.3 (cfg80211 cookies, `cfg80211_probe_status` link ID) |
| `0002` | loads the Bluetooth firmware over SDIO, as the manufacturer's driver does; turns its low power mode off |
| `0003` | looks for the firmware in `aic/aic8800d80/`, the linux-firmware layout |
| `0007` | builds against Linux 7.4 (cfg80211 key types); refuses the control frame key, which the firmware has no use for |

`driver.nix` builds `aic8800_bsp` and `aic8800_fdrv` out of tree against the
board kernel.

## Firmware

The chip runs firmware of its own, loaded by the driver: there is no open
firmware for it. AIC Semiconductor publishes it in linux-firmware under
`LICENSE.aic`, which allows redistributing it unchanged, images included.
`firmware.nix` fetches only those files, from the tag in `sources.json`.

## Bluetooth

The Wi-Fi driver loads the Bluetooth ROM patch over SDIO before the Wi-Fi
firmware starts. HCI then runs as plain H4 on `ttyS1` at 1.5 Mbaud with flow
control, attached with `btattach` from BlueZ: no vendor `hciattach`.
Bluetooth therefore needs the Wi-Fi driver loaded.

## Use

`modules/wireless.nix` (`hardware.a733.wifi.enable`,
`hardware.a733.bluetooth.enable`, both on by default) installs the driver
and firmware and keeps them off until `radio on` (`modules/radio.nix`), which
asks whether the antenna is connected.
