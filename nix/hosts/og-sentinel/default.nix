# Independent of the cluster: the repositories of the forge stay clonable while og-server is down.
{ inputs, ... }:
{
  imports = [
    inputs.impermanence.nixosModules.impermanence
    inputs.self.nixosModules.git-mirrors
    ../../hardware/pi4-hardware.nix
    ./mirrors.nix
    ./sd-card.nix
    ../../system
    ../../users/kooka
  ];

  networking.hostName = "og-sentinel";
  nixpkgs.hostPlatform = "aarch64-linux";

  networking.useNetworkd = true;
  systemd.network.networks."10-lan" = {
    matchConfig.Type = "ether";
    networkConfig = {
      DHCP = "yes";
      IPv6AcceptRA = true;
    };
    linkConfig.RequiredForOnline = "routable";
  };

  system.stateVersion = "26.11";
}
