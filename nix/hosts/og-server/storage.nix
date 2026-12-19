# The RAID 1 of the two 20 TB disks, out of disko so that no install formats it: media, backups of
# Longhorn, buckets of RustFS. Shared with the cluster over NFS.
{ pkgs, ... }:
let
  # mdadm runs it on each event of the array, to the journal. node-exporter, in the cluster, also
  # gives the state of the array to Prometheus.
  mdadmEvent = pkgs.writeShellScript "mdadm-event" ''
    ${pkgs.util-linux}/bin/logger -t mdadm -p daemon.warning "$1 on $2 $3"
  '';
in
{
  boot.swraid = {
    enable = true;
    mdadmConf = ''
      ARRAY /dev/md/0 metadata=1.2 UUID=ae1708bc:94ac69e9:be77e568:d3cfa4ee
      PROGRAM ${mdadmEvent}
    '';
  };

  fileSystems."/mnt/md0" = {
    device = "/dev/disk/by-uuid/ff643ce8-a3e9-4b0e-80fe-c59c7c41ff42";
    fsType = "ext4";
    options = [
      "nofail"
      "noatime"
      "x-systemd.device-timeout=30s"
    ];
  };

  # Without the array, k3s and NFS would write in the empty directory of the reset /, and Jellyfin
  # or Longhorn would see the media and the backups gone: they wait for it instead.
  systemd.services.k3s.unitConfig.RequiresMountsFor = [ "/mnt/md0" ];
  systemd.services.nfs-server.unitConfig.RequiresMountsFor = [ "/mnt/md0" ];

  # NFS 4 only: a single port, without rpcbind, mountd nor statd. Longhorn and the provisioner of
  # the cluster both mount in version 4.
  services.nfs = {
    server = {
      enable = true;
      exports =
        let
          options = "rw,sync,no_subtree_check,no_root_squash";
          clients = "127.0.0.1(${options}) 10.42.0.0/16(${options}) 192.168.0.0/24(${options})";
        in
        ''
          /mnt/md0/longhorn-backups ${clients}
          /mnt/md0/rustfs           ${clients}
        '';
    };
    settings.nfsd = {
      vers3 = false;
      vers4 = true;
      "vers4.0" = false;
      "vers4.1" = true;
      "vers4.2" = true;
    };
  };
  # The cluster reaches it through cni0, trusted by k3s.nix; the local network through this rule.
  networking.firewall.extraCommands = ''
    iptables -A nixos-fw -p tcp -s 192.168.0.0/24 --dport 2049 -j nixos-fw-accept
  '';
  environment.persistence."/persist".directories = [ "/var/lib/nfs" ];

  # Health of the disks, in the journal.
  services.smartd = {
    enable = true;
    autodetect = true;
  };
}
