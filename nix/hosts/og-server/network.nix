# A fixed address: the manifests of the cluster point to it (NFS of Longhorn and of the
# provisioner, the LoadBalancer of Traefik).
{
  networking.useNetworkd = true;

  systemd.network.networks."10-lan" = {
    # Realtek RTL8111 of the motherboard.
    matchConfig.MACAddress = "74:56:3c:c5:5f:4c";
    address = [ "192.168.0.11/24" ];
    gateway = [ "192.168.0.1" ];
    dns = [ "192.168.0.1" ];
    networkConfig.IPv6AcceptRA = true;
    linkConfig.RequiredForOnline = "routable";
  };
}
