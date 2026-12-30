# The configuration of @host@, written at its first login. Change it here, or
# keep it in a repository of your own and copy it back. The nightly
# a733-update builds it against the latest nixos-a733 release, and keeps a
# new generation only if it passes the health check.
{
  inputs = {
    nixos-a733.url = "github:f-pd/nixos-a733/main";
    # The nixpkgs of the release: the kernel then comes from its cache.
    nixpkgs.follows = "nixos-a733/nixpkgs";
  };

  outputs =
    { nixpkgs, nixos-a733, ... }:
    {
      nixosConfigurations."@host@" = nixpkgs.lib.nixosSystem {
        modules = [
          { nixpkgs.hostPlatform = "aarch64-linux"; }
          nixos-a733.nixosModules.default
          ./configuration.nix
        ];
      };
    };
}
