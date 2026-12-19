# Raspberry Pi 4, on the local network: a read-only copy of the repositories of
# forge.superkooka.com and of the upstreams they depend on, browsable and clonable while og-server,
# which runs Forgejo, is down. Independent of the cluster.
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

  # Its address from the DHCP of the router, which should keep it the same.
  networking.useNetworkd = true;
  systemd.network.networks."10-lan" = {
    matchConfig.Type = "ether";
    networkConfig = {
      DHCP = "yes";
      IPv6AcceptRA = true;
    };
    linkConfig.RequiredForOnline = "routable";
  };

  # Release of the first install. Do not bump it on upgrades.
  system.stateVersion = "26.11";
}
