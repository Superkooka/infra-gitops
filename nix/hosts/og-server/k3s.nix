# The single node of the cluster: server and agent. What runs on it is deployed by Flux, from k3s/
# at the root of this repository; this module only covers what the cluster expects from its host.
{ pkgs, ... }:
{
  services.k3s = {
    enable = true;
    role = "server";
    # Pinned on the minor release of the cluster: Kubernetes does not support going back to an
    # older one, and the default k3s of nixpkgs can lag behind. Bump it one minor at a time.
    package = pkgs.k3s_1_37;
    # Pods stopped cleanly on shutdown, Longhorn volumes detached before the reboot.
    gracefulNodeShutdown.enable = true;
  };

  # Password with which the node registers to the server, compared to the one stored in the
  # cluster: without it, the node is refused after the reset of /.
  environment.persistence."/persist".directories = [ "/etc/rancher/node" ];

  boot.kernelModules = [
    "br_netfilter"
    "overlay"
    # Longhorn attaches its volumes through iSCSI on the node.
    "iscsi_tcp"
  ];
  boot.kernel.sysctl = {
    "fs.inotify.max_user_instances" = 1024;
    "fs.inotify.max_user_watches" = 1048576;
  };

  # Longhorn runs iscsiadm, mount.nfs (backups) and fsck in the namespace of the host, with a PATH of
  # a usual distribution.
  services.openiscsi = {
    enable = true;
    name = "iqn.2016-04.com.open-iscsi:og-server";
  };
  environment.systemPackages = [ pkgs.nfs-utils ];
  systemd.tmpfiles.rules = [
    "L+ /usr/local/bin - - - - /run/current-system/sw/bin/"
    # New files of the replicas without copy-on-write, as the subvolume is made by disko.nix.
    "h /var/lib/longhorn - - - - +C"
  ];

  networking.firewall = {
    # The pods reach the host (NFS, kubelet, API) through the bridge of flannel.
    trustedInterfaces = [
      "cni0"
      "flannel.1"
    ];
    # Answers of the pods come back through the bridge, not the interface their source routes to.
    checkReversePath = "loose";
    # The entrypoints of Traefik, published on the host by the LoadBalancer of k3s (ServiceLB):
    # web, Forgejo over SSH, DNS of Blocky, Perforce, SFTP of Wings.
    allowedTCPPorts = [
      22
      53
      80
      443
      1666
      2022
    ];
    allowedUDPPorts = [
      53
      # HTTP/3.
      443
    ];
    # The API of Kubernetes, from the local network only. Added before the final refusal of the
    # chain, which the firewall empties and fills again at each reload.
    extraCommands = ''
      iptables -A nixos-fw -p tcp -s 192.168.0.0/24 --dport 6443 -j nixos-fw-accept
    '';
  };
}
