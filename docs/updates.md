# Unattended updates

`hardware.a733.update` (`modules/update.nix`) keeps a board on the latest
release of this repository with no one at the keyboard, and keeps a new
generation only once it has shown that it works on the board.

The board only reads. The release pointer comes from an OCI artifact on
GHCR, pulled anonymously, and the binaries come from the binary caches. The
board holds no credential for the registry or for any forge and never
writes to them. The firmware on the SD card is never updated by it.

## How a release reaches the board

1. A push to `main` (a release) runs the `pointer` job of the release
   workflow: it pushes `ghcr.io/f-pd/nixos-a733/release`, tagged with the
   version and `latest`. The artifact holds `release.json` (version,
   commit, nixpkgs revision), the source of the commit and the source of
   its nixpkgs.
2. On the board, `a733-update.timer` (05:30 by default, local time, with up
   to 15 minutes of random delay) pulls `latest`, checks every layer
   against its digest, and builds the host configuration with
   `--override-input` set to those sources. The host's lock file is not
   changed.
3. If the build would compile a kernel, the cache does not have the release
   yet: the night is skipped.
4. A generation that failed before is never tried again
   (`/var/lib/a733-update/bad`).
5. Read-only btrfs snapshots of `hardware.a733.update.snapshots` are taken.
6. The new generation is tried:
   - same kernel, initrd, device trees and kernel parameters:
     `switch-to-configuration test`, then the health check;
   - otherwise the board restarts into the new generation, as in any
     restart. The first thing that does is make the previous generation the
     boot default again (`a733-update-fallback`), before any other service;
     then `a733-update-confirm` runs the health check. From there on, a hang
     ends in a watchdog reset, a failed check in a reboot, and a trial that
     never ends in a reboot after the health timeout plus 15 minutes
     (`a733-update-trial-guard`). In each case the board comes back on the
     previous generation.
7. Only a generation that passed becomes a system generation and the boot
   default (`switch-to-configuration boot`).

A kernel that hangs before systemd starts, or an initrd that cannot mount
the root, is not covered: the watchdog restarts the board into the same
generation again. CI boots every kernel in QEMU before a release, which
catches what is not specific to the board. To come back by hand, pick the
previous configuration in the boot menu (serial console or screen), or set
`DEFAULT` to `nixos-<number>-default` in `/boot/extlinux/extlinux.conf` on
the card. A new kernel is not started with kexec: on the A733 that hangs,
and the watchdog is stopped while it does.

`a733-update try <system> [version]` tries a system that is already built in
the same way.

## Health check

Within `health.timeout` seconds (300): a default route, the names in
`health.resolve` resolve, the units in `health.units` are active (`sshd`
when OpenSSH is on), the paths in `health.mounts` are mounted, and
`health.command` exits 0 when set.

## When an update fails

- The status LED (`led.path`, the red LED on the Zero 3W) stays on instead
  of its heartbeat until `a733-update ack`, or until a later update passes.
- The login screen shows the failure under Services.
- A run that stops on an error before it has anything to try (no network, a
  release it cannot read) counts as a failure too. It is told once, and the
  alert goes away by itself when a later run gets to its end.
- `a733-update status` prints the open trial, the last event, the alert and
  the notifications still to send.
- Every notifier in `hardware.a733.update.notify` gets the event. None is
  configured by default, so a board sends nothing anywhere unless its own
  configuration says so.

## Notifiers

Each notifier gets the same event (host, kind, summary, reason, version,
running system, time) and the kinds of event listed in its `events`
(default: all but `updated`). Events wait in
`/var/lib/a733-update/outbox` until every notifier has them, and are retried
every hour and at boot. Secrets are given as files, read when sending.

| `type` | Delivery | Settings |
|---|---|---|
| `ntfy` | message to `url`/`topic` | `tokenFile` for a protected topic |
| `homeassistant` | the event as JSON to a webhook | `url` or `urlFile` |
| `smtp` | mail with msmtp | `host`, `port`, `tls`, `from`, `to`, `user`, `passwordFile` |
| `telegram` | Bot API `sendMessage` | `tokenFile`, `chatId` |
| `webhook` | the event as JSON to any URL | `url` or `urlFile`, `headers`, `headersFile` |

`a733-update test-notify` sends a test event.

With a notifier set, failed systemd units are events too: every five minutes
`a733-update-watch` sends `failed` for a unit that failed and `recovered`
once it works again. A job that fails every night is sent once.
`watchUnits = false` turns it off.

## A board that goes silent

A board that hangs or loses power cannot send an event. With
`hardware.a733.update.heartbeat.urlFile` set to a file holding a URL, the
board requests that URL every `heartbeat.interval` (5 minutes): a service
outside the board can then raise the alarm when the requests stop. Nothing
is requested by default.

## The workflows of this repository

`ci/notify.sh` sends events from the workflows with the same script, to the
notifiers in two repository secrets: `NOTIFY_CONFIG`, the JSON form of
`hardware.a733.update.notify` without the `*File` settings, and
`NOTIFY_TOKEN`, the token or URL. Sent are: a kernel release the patches do
not apply on, a workflow that fails on `main` or `develop`, and one that
works again. What lasts is repeated once a week. Without the secrets
nothing is sent. Running the `notify` workflow by hand sends a test event.

## The host flake

The host configuration lives on the board, by default in `/etc/nixos`. The
first login of the generic image writes one there, with the nixpkgs of
nixos-a733 (`nixpkgs.follows = "nixos-a733/nixpkgs"`). A host can also bring
its own, as a flake whose `nixos-a733` input takes its nixpkgs from the host:

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    nixos-a733.url = "github:f-pd/nixos-a733";
    nixos-a733.inputs.nixpkgs.follows = "nixpkgs";
  };
  outputs = { nixpkgs, nixos-a733, ... }: {
    nixosConfigurations.<hostname> = nixpkgs.lib.nixosSystem {
      modules = [
        { nixpkgs.hostPlatform = "aarch64-linux"; }
        nixos-a733.nixosModules.default
        ./configuration.nix
        {
          hardware.a733.update.enable = true;
          hardware.a733.update.notify.phone = {
            type = "ntfy";
            url = "https://ntfy.example.org";
            topic = "board";
          };
        }
      ];
    };
  };
}
```

Changes to the host configuration are applied by hand, as usual
(`nixos-rebuild switch`); the timer only follows the releases.
