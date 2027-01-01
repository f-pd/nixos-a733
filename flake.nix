{
  description = "NixOS board support for Allwinner A733 boards (Orange Pi Zero 3W)";

  nixConfig = {
    extra-substituters = [ "https://nixos-a733.cachix.org" ];
    extra-trusted-public-keys = [
      "nixos-a733.cachix.org-1:rMgMVYYwVjmvg4b8FX59uavFlLCqP0YuR6O8NXgqcWY="
    ];
  };

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
  };

  outputs =
    { self, nixpkgs }:
    let
      inherit (nixpkgs) lib;

      system = "aarch64-linux";
      pkgs = nixpkgs.legacyPackages.${system};

      sources = lib.importJSON ./bootloader/sources.json;
      pinned = name: sources.${name}.hash or null != null;

      generic = self.nixosConfigurations.generic.config;
    in
    {
      nixosModules = {
        hardware = ./modules/hardware.nix;
        sd-image = ./modules/sd-image.nix;
        vendor = ./modules/vendor.nix;
        radio = ./modules/radio.nix;
        wireless = ./modules/wireless.nix;
        gpu = ./modules/gpu.nix;
        bench = ./modules/bench.nix;
        boot-log = ./modules/boot-log.nix;
        welcome = ./modules/welcome.nix;
        update = ./modules/update.nix;
        default = {
          imports = [
            self.nixosModules.hardware
            self.nixosModules.sd-image
            self.nixosModules.vendor
            self.nixosModules.wireless
            self.nixosModules.gpu
            self.nixosModules.bench
            self.nixosModules.boot-log
            self.nixosModules.welcome
            self.nixosModules.update
          ];
        };
      };

      # Minimal bootable image: the first login sets the root password and
      # creates the main user; SSH starts after that.
      nixosConfigurations.generic = lib.nixosSystem {
        modules = [
          { nixpkgs.hostPlatform = system; }
          self.nixosModules.default
          ./images/generic.nix
        ];
      };

      # What the first login of the generic image switches to, with sample
      # answers: built by CI, so that a board finds it in the cache.
      nixosConfigurations.first-login = lib.nixosSystem {
        modules = [
          { nixpkgs.hostPlatform = system; }
          self.nixosModules.default
          # The template as it is, with the answers over its placeholders:
          # filled in as a file, "nix flake check --no-build" could not read it.
          ./modules/welcome-host/configuration.nix
          {
            networking.hostName = lib.mkForce "sample";
            users.users."@user@".name = "sample";
            system.stateVersion = lib.mkForce lib.trivial.release;
          }
        ];
      };

      # Phase 3: the same image on the manufacturer's kernel and boot chain.
      nixosConfigurations.generic-vendor = lib.nixosSystem {
        modules = [
          { nixpkgs.hostPlatform = system; }
          self.nixosModules.default
          ./images/generic-vendor.nix
        ];
      };

      # The mainline boot chain: BL31 and U-Boot with our DRAM init, in one
      # file for the SD card. "firmware" and "dram-payload" hold the PHY
      # training firmware and are for local use only; "spl-zero-payload" is
      # the same SPL with zeros in its place.
      packages.${system} = {
        kernel-source = pkgs.callPackage ./kernel/source.nix { };
        kernel = pkgs.callPackage ./kernel { };
        dtbs = pkgs.callPackage ./kernel/dtbs.nix { src = pkgs.callPackage ./kernel/source.nix { }; };
        dtbs-check = pkgs.callPackage ./kernel/dtbs-check.nix { };
        sd-image-generic = generic.system.build.sdImage;
        # Wi-Fi and Bluetooth on the mainline kernel: the AIC8800D80 driver
        # built against the kernel above, and its firmware.
        aic8800 =
          (pkgs.linuxPackagesFor self.packages.${system}.kernel).callPackage ./aic8800/driver.nix
            { };
        aic8800-firmware = pkgs.callPackage ./aic8800/firmware.nix { };
        # PowerVR BXM-4-64 firmware for the mainline powervr driver.
        powervr-firmware = pkgs.callPackage ./gpu/firmware.nix { };
        # Mesa that knows the A733's NPU.
        mesa = pkgs.callPackage ./gpu/mesa { };
        # TensorFlow Lite benchmark_model and label_image, for the NPU.
        tflite = pkgs.callPackage ./npu/tflite.nix { };

        kernel-vendor = pkgs.callPackage ./vendor/kernel.nix { };
        boot-vendor = pkgs.callPackage ./vendor/boot-package.nix { };
        # The GPU module and drivers on their own; gpu-vendor is unfree, so
        # this nixpkgs allows it by name only.
        gpu-vendor =
          (import nixpkgs {
            inherit system;
            config.allowUnfreePredicate = pkg: nixpkgs.lib.getName pkg == "a733-vendor-gpu";
          }).callPackage
            ./vendor/gpu.nix
            { };
        gpu-module-vendor =
          (pkgs.linuxPackagesFor (pkgs.callPackage ./vendor/kernel.nix { })).callPackage
            ./vendor/gpu-module.nix
            { };
        sd-image-vendor = self.nixosConfigurations.generic-vendor.config.system.build.sdImage;
      }
      // lib.optionalAttrs (pinned "tf-a") {
        tf-a = pkgs.callPackage ./bootloader/tf-a.nix { };
      }
      // lib.optionalAttrs (pinned "u-boot" && pinned "tf-a") rec {
        dram-payload = pkgs.callPackage ./bootloader/dram-payload.nix { };
        uboot = pkgs.callPackage ./bootloader/u-boot.nix {
          tf-a = self.packages.${system}.tf-a;
          dramPayload = dram-payload;
        };
        firmware = uboot;
        spl-zero-payload = pkgs.callPackage ./bootloader/u-boot.nix {
          tf-a = self.packages.${system}.tf-a;
          dramPayload = pkgs.callPackage ./bootloader/dram-payload.nix { zero = true; };
        };
      };

      # Release gates that need more than a build: CI runs them on every
      # build of develop before promoting it to main.
      checks.${system} = {
        kernel-boot = import ./kernel/boot-test.nix {
          inherit pkgs;
          kernel = self.packages.${system}.kernel;
        };
        first-login = import ./modules/welcome-test.nix { inherit pkgs; };

        # The first login must not lose a program or a service of the image.
        first-login-host =
          let
            host = self.nixosConfigurations.first-login.config;
            names = c: map lib.getName c.environment.systemPackages ++ lib.attrNames c.systemd.services;
            lost = lib.subtractLists (names host ++ [ "a733-hostname" ]) (names generic);
          in
          lib.throwIf (lost != [ ]) "modules/welcome-host lacks what images/generic.nix has: ${toString lost}"
            host.system.build.toplevel;
      };
      checks.x86_64-linux.first-login = import ./modules/welcome-test.nix {
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
      };
      checks.x86_64-linux.update = import ./modules/update-test.nix {
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
      };

      formatter.${system} = pkgs.nixfmt-tree;
      formatter.x86_64-linux = nixpkgs.legacyPackages.x86_64-linux.nixfmt-tree;
    };
}
