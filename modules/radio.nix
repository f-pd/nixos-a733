# "radio on" / "radio off": Wi-Fi and Bluetooth stay off until the user
# confirms the antenna is connected. Shared by the mainline driver
# (modules/wireless.nix) and the vendor variant (modules/vendor.nix), which
# say what turning the radio on means for them.
#
# Wi-Fi and Bluetooth share the antenna, and transmitting without one can
# burn the radio's amplifiers. The image cannot see whether it is there, so
# both start off and "radio on" turns them on only after the user confirms
# it. The answer is kept: they come back at every boot until "radio off".
# The welcome screen (modules/welcome-info.sh) reads radioState to say so
# above the login prompt, the only place a headless user sees.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.a733.radio;

  radioState = "/var/lib/a733-radio/on";
  radio = pkgs.writeShellApplication {
    name = "radio";
    runtimeInputs = [
      pkgs.kmod
      pkgs.coreutils
      config.systemd.package
    ];
    text = ''
      start() {
        :
        ${lib.concatMapStrings (d: ''
          # Power-cycle the card behind ${d.device}: unbinding its host
          # turns its vmmc off, binding powers it up and enumerates it again.
          if [ -e /sys/bus/platform/drivers/${d.driver}/${d.device} ]; then
            echo ${d.device} > /sys/bus/platform/drivers/${d.driver}/unbind
            sleep 0.5
          fi
          echo ${d.device} > /sys/bus/platform/drivers/${d.driver}/bind
          # Wait for the card to enumerate again.
          for _ in $(seq 50); do
            for f in /sys/bus/sdio/devices/*; do
              [ -e "$f" ] && break 2
            done
            sleep 0.1
          done
        '') cfg.rebind}
        ${lib.concatMapStrings (m: "modprobe ${m}\n") cfg.load}
        ${lib.concatMapStrings (s: "systemctl start --no-block ${s}.service\n") cfg.services}
      }

      case "''${1:-status}" in
        on | off) [ "$(id -u)" = 0 ] || exec sudo "$0" "$@" ;;
      esac

      case "''${1:-status}" in
        on)
          if [ ! -e ${radioState} ]; then
            echo "Wi-Fi and Bluetooth share the antenna. Transmitting without it can"
            echo "burn the radio's amplifiers."
            read -r -p 'Is the antenna connected? Type "yes" to turn the radio on: ' answer
            if [ "$answer" != yes ]; then
              echo "Radio left off."
              exit 1
            fi
            mkdir -p ${dirOf radioState}
            touch ${radioState}
          fi
          start
          echo "Radio on, and on at every boot until \"radio off\". Run nmtui to join a network."
          ;;
        off)
          rm -f ${radioState}
          ${lib.concatMapStrings (s: "systemctl stop ${s}.service || true\n") cfg.services}
          ${lib.concatMapStrings (m: "[ ! -e /sys/module/${m} ] || rmmod ${m}\n") cfg.unload}
          echo "Radio off."
          ;;
        boot)
          [ ! -e ${radioState} ] || start
          ;;
        status)
          if [ -e ${radioState} ]; then echo on; else echo off; fi
          ;;
        *)
          echo "usage: radio [on|off|status]" >&2
          exit 2
          ;;
      esac
    '';
  };

  enabled = cfg.load != [ ] || cfg.services != [ ];
in
{
  options.hardware.a733.radio = {
    load = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Kernel modules \"radio on\" loads, in order.";
    };

    rebind = lib.mkOption {
      type = lib.types.listOf (
        lib.types.submodule {
          options = {
            driver = lib.mkOption {
              type = lib.types.str;
              description = "Platform driver of the host, as under /sys/bus/platform/drivers.";
            };
            device = lib.mkOption {
              type = lib.types.str;
              description = "Platform device of the host.";
            };
          };
        }
      );
      default = [ ];
      description = ''
        Hosts "radio on" unbinds and binds again before loading the
        modules, so the card behind them starts from a fresh power-up.
      '';
    };

    unload = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Kernel modules \"radio off\" removes, in order.";
    };

    services = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = ''
        systemd services "radio on" starts after loading the modules and
        "radio off" stops first. They must not start at boot by themselves.
      '';
    };
  };

  config = lib.mkIf enabled {
    systemd.services.a733-radio = {
      description = "Turn Wi-Fi and Bluetooth on if radio on was run";
      wantedBy = [ "multi-user.target" ];
      after = [ "systemd-modules-load.service" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${lib.getExe radio} boot";
      };
    };

    environment.systemPackages = [ radio ];
  };
}
