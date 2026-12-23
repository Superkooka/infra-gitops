# Out of disko, so that no install formats the RAID.
{ pkgs, ... }:
let
  # The monitor of mdadm does not start without a PROGRAM or a MAILADDR.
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

  # NFS 4 only, on a single port, without rpcbind, mountd nor statd: Longhorn and the provisioner
  # mount in 4.2.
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
  # The pods reach it through cni0, trusted by k3s.nix.
  networking.firewall.extraCommands = ''
    iptables -A nixos-fw -p tcp -s 192.168.0.0/24 --dport 2049 -j nixos-fw-accept
  '';
  environment.persistence."/persist".directories = [ "/var/lib/nfs" ];

  services.smartd = {
    enable = true;
    autodetect = true;
  };
  # By serial number: sda and sdb swap between two boots, and the volumes of Longhorn are sd* too. To
  # change with the disk.
  services.prometheus.exporters.smartctl = {
    enable = true;
    devices = map (id: "/dev/disk/by-id/${id}") [
      "ata-ST20000NM007D-3DJ103_WVT1ALRS"
      "ata-ST20000NM007D-3DJ103_ZVTJKYFW"
      "nvme-Samsung_SSD_9100_PRO_with_Heatsink_1TB_S7ZSNJ0YB02631B"
    ];
    maxInterval = "10m";
  };
}
