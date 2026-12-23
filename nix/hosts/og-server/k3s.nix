# Only what the cluster expects from its host: what runs on it is deployed by Flux, from k3s/.
{ pkgs, ... }:
{
  services.k3s = {
    enable = true;
    role = "server";
    # Kubernetes cannot go back to an older minor, and the default k3s of nixpkgs can lag behind the
    # cluster. Bump it one minor at a time, with the versions in .forgejo/workflows/k3s*.yaml.
    package = pkgs.k3s_1_37;
    gracefulNodeShutdown.enable = true;
  };

  # The password of the node, compared to the one stored in the cluster: without it, the node is
  # refused after the reset of /.
  environment.persistence."/persist".directories = [ "/etc/rancher/node" ];

  boot.kernelModules = [
    "br_netfilter"
    "overlay"
    # Longhorn.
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
    "h /var/lib/longhorn - - - - +C"
  ];

  networking.firewall = {
    # The pods reach the host (NFS, kubelet, API).
    trustedInterfaces = [
      "cni0"
      "flannel.1"
    ];
    # Answers of the pods come back through the bridge, not the interface their source routes to.
    checkReversePath = "loose";
    # The entrypoints of Traefik, published by ServiceLB: web, Forgejo over SSH, Blocky, Perforce,
    # SFTP of Wings.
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
    extraCommands = ''
      iptables -A nixos-fw -p tcp -s 192.168.0.0/24 --dport 6443 -j nixos-fw-accept
    '';
  };
}
