{ inputs, ... }:
{
  imports = [
    inputs.disko.nixosModules.disko
    inputs.impermanence.nixosModules.impermanence
    ./boot.nix
    ./disko.nix
    ./hardware-configuration.nix
    ./k3s.nix
    ./network.nix
    ./nvidia.nix
    ./pelican.nix
    ./storage.nix
    ../../system
    ../../users/kooka
  ];

  networking.hostName = "og-server";

  # Release of the first install. Do not bump it on upgrades.
  system.stateVersion = "26.11";
}
