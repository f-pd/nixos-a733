# Unattended updates from the releases of nixos-a733, with a trial of each
# new generation and alerts when one fails (modules/update/a733-update.sh).
#
# The board only reads: the release pointer comes from an OCI registry,
# anonymously, and the binaries from the binary caches. It holds no
# credential for the registry or for any forge, and writes nothing there.
#
# The host configuration is a flake on the board (hardware.a733.update.flake)
# with nixos-a733 as an input and nixpkgs following it. Each release is
# built against that flake with the release's sources in place of those
# inputs, so the lock file of the host is never changed.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.a733.update;

  notifier = lib.types.submodule {
    options = {
      type = lib.mkOption {
        type = lib.types.enum [
          "ntfy"
          "homeassistant"
          "smtp"
          "telegram"
          "webhook"
        ];
        description = ''
          How the event is delivered:
          ntfy (message to url/topic), homeassistant (the event as JSON to a
          webhook URL), smtp (mail with msmtp), telegram (Bot API
          sendMessage) or webhook (the event as JSON to any URL).
        '';
      };
      events = lib.mkOption {
        type = lib.types.listOf (
          lib.types.enum [
            "rejected"
            "skipped"
            "updated"
            "failed"
            "recovered"
            "test"
          ]
        );
        default = [
          "rejected"
          "skipped"
          "failed"
          "recovered"
          "test"
        ];
        description = "Kinds of event sent to this notifier.";
      };
      url = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "ntfy server, or webhook URL (homeassistant, webhook).";
      };
      urlFile = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "File holding the URL, when the URL is a secret (homeassistant, webhook).";
      };
      topic = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "ntfy topic.";
      };
      tokenFile = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "File holding the access token (ntfy) or the bot token (telegram).";
      };
      headers = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        default = { };
        description = "Extra HTTP headers (webhook).";
      };
      headersFile = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "File with more headers, one 'Name: value' per line, for secrets (webhook).";
      };
      chatId = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Chat id (telegram).";
      };
      host = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "SMTP server (smtp).";
      };
      port = lib.mkOption {
        type = lib.types.port;
        default = 587;
        description = "SMTP port (smtp).";
      };
      tls = lib.mkOption {
        type = lib.types.enum [
          "on"
          "off"
        ];
        default = "on";
        description = "TLS for SMTP (smtp).";
      };
      from = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Sender address (smtp).";
      };
      to = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Recipient address (smtp).";
      };
      user = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "SMTP user; no authentication when null (smtp).";
      };
      passwordFile = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "File holding the SMTP password (smtp).";
      };
    };
  };

  notifyJson = pkgs.writeText "a733-update-notify.json" (
    builtins.toJSON (lib.mapAttrs (_: n: lib.filterAttrs (_: v: v != null) n) cfg.notify)
  );

  environment = {
    A733_UPDATE_SOURCE = cfg.source;
    A733_UPDATE_FLAKE = cfg.flake;
    A733_UPDATE_HOST = cfg.host;
    A733_UPDATE_INPUT = cfg.input;
    A733_UPDATE_NIXPKGS_INPUTS = lib.concatStringsSep " " cfg.nixpkgsInputs;
    A733_UPDATE_SNAPSHOTS = lib.concatStringsSep " " cfg.snapshots;
    A733_UPDATE_HEALTH_TIMEOUT = toString cfg.health.timeout;
    A733_UPDATE_HEALTH_ROUTE = if cfg.health.defaultRoute then "1" else "0";
    A733_UPDATE_HEALTH_RESOLVE = lib.concatStringsSep " " cfg.health.resolve;
    A733_UPDATE_HEALTH_UNITS = lib.concatStringsSep " " cfg.health.units;
    A733_UPDATE_HEALTH_MOUNTS = lib.concatStringsSep " " cfg.health.mounts;
    A733_UPDATE_HEALTH_COMMAND =
      lib.optionalString (cfg.health.command != null)
        "${cfg.health.command}";
    A733_UPDATE_LED = lib.optionalString (cfg.led.path != null) cfg.led.path;
    A733_UPDATE_LED_TRIGGER = cfg.led.trigger;
    A733_UPDATE_NOTIFY = "${notifyJson}";
  };

  exports = lib.concatStrings (
    lib.mapAttrsToList (k: v: "export ${k}=${lib.escapeShellArg v}\n") environment
  );

  notify = pkgs.writeShellApplication {
    name = "a733-update-notify";
    runtimeInputs = with pkgs; [
      coreutils
      curl
      jq
      msmtp
    ];
    # The send_ functions are called by name.
    excludeShellChecks = [ "SC2329" ];
    text = exports + builtins.readFile ./update/a733-update-notify.sh;
  };

  watch = pkgs.writeShellApplication {
    name = "a733-update-watch";
    runtimeInputs = with pkgs; [
      coreutils
      gawk
      jq
      config.systemd.package
    ];
    text = exports + builtins.readFile ./update/a733-update-watch.sh;
  };

  update = pkgs.writeShellApplication {
    name = "a733-update";
    runtimeInputs = with pkgs; [
      btrfs-progs
      coreutils
      curl
      findutils
      getent
      gnugrep
      gnused
      gnutar
      gzip
      iproute2
      jq
      config.nix.package
      config.systemd.package
      util-linux
      notify
    ];
    text = exports + builtins.readFile ./update/a733-update.sh;
  };

  watching = cfg.watchUnits && cfg.notify != { };
in
{
  options.hardware.a733.update = {
    enable = lib.mkEnableOption ''
      unattended updates from the releases of nixos-a733: each new
      generation is tried (in place, or with a restart when the kernel
      changes) and kept only if it passes the health check. A failure turns
      the status LED on, shows in "a733-update status" and the login screen,
      and goes to the notifiers. The board never writes to the registry or
      to any forge
    '';

    source = lib.mkOption {
      type = lib.types.str;
      default = "ghcr.io/f-pd/nixos-a733/release:latest";
      description = ''
        OCI artifact with the release pointer and its sources, read
        anonymously. Published by the release workflow of nixos-a733.
      '';
    };

    flake = lib.mkOption {
      type = lib.types.str;
      default = "/etc/nixos";
      description = "The host's flake on the board.";
    };

    host = lib.mkOption {
      type = lib.types.str;
      default = config.networking.hostName;
      defaultText = lib.literalExpression "config.networking.hostName";
      description = "nixosConfigurations attribute of the host flake.";
    };

    input = lib.mkOption {
      type = lib.types.str;
      default = "nixos-a733";
      description = "Name of the nixos-a733 input in the host flake.";
    };

    nixpkgsInputs = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "nixpkgs" ];
      description = ''
        Inputs of the host flake set to the release's nixpkgs, so that the
        kernel and everything else come from the caches.
      '';
    };

    dates = lib.mkOption {
      type = lib.types.str;
      default = "05:30";
      description = "When to look for a release (systemd calendar event, local time).";
    };

    randomizedDelaySec = lib.mkOption {
      type = lib.types.str;
      default = "15min";
      description = "Random delay added to dates.";
    };

    snapshots = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "/srv" ];
      description = ''
        btrfs subvolumes to snapshot (read-only, in <subvolume>/.snapshots)
        before each update.
      '';
    };

    health = {
      timeout = lib.mkOption {
        type = lib.types.ints.positive;
        default = 300;
        description = "Seconds a new generation has to pass the health check.";
      };
      defaultRoute = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Require a default route.";
      };
      resolve = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ "cache.nixos.org" ];
        description = "Names that must resolve.";
      };
      units = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = lib.optional config.services.openssh.enable "sshd.service";
        defaultText = lib.literalExpression ''lib.optional config.services.openssh.enable "sshd.service"'';
        description = "Units that must be active.";
      };
      mounts = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Mount points that must be mounted.";
      };
      command = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
        description = "Extra check: a program that exits 0 when the system is healthy.";
      };
    };

    led = {
      path = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = "/sys/class/leds/red:status";
        description = ''
          LED that stays on after a failed update, until
          "a733-update ack". null leaves the LEDs alone.
        '';
      };
      trigger = lib.mkOption {
        type = lib.types.str;
        default = "heartbeat";
        description = "Trigger the LED goes back to after \"a733-update ack\".";
      };
    };

    watchUnits = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Look for failed systemd units every five minutes and send an event
        when one fails and when it works again. Only with a notifier set.
      '';
    };

    heartbeat = {
      urlFile = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = ''
          File holding a URL requested at every interval. A board that hangs
          or loses power cannot send an event: a service at that URL, outside
          the board, can notice that the requests stopped. null requests
          nothing.
        '';
      };
      interval = lib.mkOption {
        type = lib.types.str;
        default = "5min";
        description = "Time between two requests (systemd time span).";
      };
    };

    notify = lib.mkOption {
      type = lib.types.attrsOf notifier;
      default = { };
      example = lib.literalExpression ''
        {
          phone = { type = "ntfy"; url = "https://ntfy.example.org"; topic = "board"; };
          automation = { type = "webhook"; urlFile = "/run/secrets/webhook-url"; events = [ "rejected" "updated" ]; };
        }
      '';
      description = ''
        Where events go besides the board itself. Empty by default: nothing
        is sent anywhere. Secrets are given as files, read when sending.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ update ];
    environment.etc."a733-update/notify.json".source = notifyJson;

    systemd.tmpfiles.rules = [ "d /var/lib/a733-update 0755 root root -" ];

    systemd.services.a733-update = {
      description = "Look for a nixos-a733 release and try it";
      wants = [ "network-online.target" ];
      after = [
        "network-online.target"
        "a733-update-confirm.service"
      ];
      restartIfChanged = false;
      unitConfig.X-StopOnRemoval = false;
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${update}/bin/a733-update run";
        ExecStopPost = "${config.systemd.package}/bin/systemctl start --no-block a733-update-notify.service";
      };
    };

    systemd.timers.a733-update = {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = cfg.dates;
        RandomizedDelaySec = cfg.randomizedDelaySec;
      };
    };

    # First thing in a generation on trial: whatever happens to it from here
    # on, the next start is the previous generation.
    systemd.services.a733-update-fallback = {
      description = "Keep the previous generation as the default during a trial";
      wantedBy = [ "sysinit.target" ];
      after = [ "local-fs.target" ];
      before = [
        "sysinit.target"
        "shutdown.target"
      ];
      conflicts = [ "shutdown.target" ];
      restartIfChanged = false;
      unitConfig = {
        DefaultDependencies = false;
        ConditionPathExists = "/var/lib/a733-update/trial";
      };
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${update}/bin/a733-update fallback";
      };
    };

    # Every boot: end an open trial, keep the LED on while an alert stands.
    systemd.services.a733-update-confirm = {
      description = "End the trial of a new nixos-a733 generation";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [
        "network-online.target"
        "multi-user.target"
      ];
      restartIfChanged = false;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        TimeoutStartSec = cfg.health.timeout + 120;
        ExecStart = "${update}/bin/a733-update confirm";
        ExecStartPost = "${config.systemd.package}/bin/systemctl start --no-block a733-update-notify.service";
      };
    };

    # A generation on trial that never gets to end its trial is restarted
    # into the default one.
    systemd.services.a733-update-trial-guard = {
      description = "Give up a trial that did not end";
      unitConfig.ConditionPathExists = "/var/lib/a733-update/trial";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = pkgs.writeShellScript "a733-update-trial-guard" ''
          if [ -e /var/lib/a733-update/trial ]; then
            echo "a733-update: the trial did not end in time, restarting"
            ${config.systemd.package}/bin/systemctl reboot
          fi
        '';
      };
    };
    systemd.timers.a733-update-trial-guard = {
      wantedBy = [ "timers.target" ];
      unitConfig.ConditionPathExists = "/var/lib/a733-update/trial";
      timerConfig.OnBootSec = "${toString (cfg.health.timeout + 900)}s";
    };

    systemd.services.a733-update-notify = {
      description = "Send the events of a733-update";
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${notify}/bin/a733-update-notify";
      };
    };
    systemd.timers.a733-update-notify = {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "5min";
        OnUnitActiveSec = "1h";
      };
    };

    systemd.services.a733-update-watch = lib.mkIf watching {
      description = "Look for failed units";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${watch}/bin/a733-update-watch";
      };
    };
    systemd.timers.a733-update-watch = lib.mkIf watching {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "3min";
        OnUnitActiveSec = "5min";
      };
    };

    # The URL is a secret: read from its file, never on a command line.
    systemd.services.a733-heartbeat = lib.mkIf (cfg.heartbeat.urlFile != null) {
      description = "Sign of life of the board";
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      serviceConfig = {
        Type = "oneshot";
        # A missed request is for the other side to notice, not a failed unit.
        ExecStart = "-${pkgs.writeShellScript "a733-heartbeat" ''
          printf 'url = "%s"\n' "$(${pkgs.coreutils}/bin/tr -d '\n' < ${lib.escapeShellArg cfg.heartbeat.urlFile})" |
            ${pkgs.curl}/bin/curl -fsS -m 20 --retry 3 -o /dev/null -K -
        ''}";
      };
    };
    systemd.timers.a733-heartbeat = lib.mkIf (cfg.heartbeat.urlFile != null) {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "1min";
        OnUnitActiveSec = cfg.heartbeat.interval;
        AccuracySec = "10s";
      };
    };
  };
}
