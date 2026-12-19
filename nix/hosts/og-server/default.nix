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

  # Swap in compressed memory only.
  zramSwap.enable = true;

  # Scrub of the btrfs of the system disk: checksums of every block checked monthly.
  # Its logs are a subvolume (disko.nix), mounted before the journal moves to it.
  fileSystems."/var/log".neededForBoot = true;

  services.btrfs.autoScrub = {
    enable = true;
    fileSystems = [ "/" ];
  };

  # Release of the first install. Do not bump it on upgrades.
  system.stateVersion = "26.11";
}
