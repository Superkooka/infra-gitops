{ inputs, lib, ... }:
{
  imports = [
    inputs.disko.nixosModules.disko
    inputs.impermanence.nixosModules.impermanence
    ./boot.nix
    ../../hardware/pittsburgh-custom-hardware.nix
    ./disko.nix
    ./k3s.nix
    ./network.nix
    ./nvidia.nix
    ./pelican.nix
    ./storage.nix
    ../../system
    ../../users/kooka
  ];

  networking.hostName = "og-server";
  nixpkgs.hostPlatform = "x86_64-linux";

  # The forge runs here: when a change breaks it and GitHub is out of reach, the fix still comes from
  # the mirror of og-sentinel, on the local network.
  services.comin.remotes = lib.mkAfter [
    {
      name = "og-sentinel";
      url = "http://og-sentinel/infra-gitops";
      branches.main.name = "main";
    }
  ];

  zramSwap.enable = true;

  # Mounted before the journal moves from /run to it.
  fileSystems."/var/log".neededForBoot = true;

  services.btrfs.autoScrub = {
    enable = true;
    fileSystems = [ "/" ];
  };

  system.stateVersion = "26.11";
}
