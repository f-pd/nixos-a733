{ ... }:
{
  networking.hostName = "@host@";
  networking.networkmanager.enable = true;

  # The passwords stay on the board, as set at the first login.
  users.mutableUsers = true;
  users.users."@user@" = {
    isNormalUser = true;
    extraGroups = [
      "wheel"
      "networkmanager"
    ];
    openssh.authorizedKeys.keys = [ "@key@" ];
  };

  # Keys only, and never root.
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  hardware.a733.welcome.enable = true;
  hardware.a733.bootLog.enable = true;
  hardware.a733.update.enable = true;
  # a733-bench and a733-npu-bench. Turn it off to save space on the card.
  hardware.a733.bench.enable = true;

  documentation.enable = false;

  # The release this board was first installed with. Never change it.
  system.stateVersion = "@stateVersion@";
}
