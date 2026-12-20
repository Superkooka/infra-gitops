# The RAID stays out of disko, in storage.nix, so that no install can format it.
let
  btrfsOptions = [
    "compress=zstd"
    "noatime"
  ];
  subvolume = mountpoint: {
    inherit mountpoint;
    mountOptions = btrfsOptions;
  };
in
{
  disko.devices.disk.main = {
    type = "disk";
    device = "/dev/disk/by-id/nvme-Samsung_SSD_9100_PRO_with_Heatsink_1TB_S7ZSNJ0YB02631B";
    content = {
      type = "gpt";
      partitions = {
        ESP = {
          size = "1G";
          type = "EF00";
          content = {
            type = "filesystem";
            format = "vfat";
            mountpoint = "/boot";
            mountOptions = [ "umask=0077" ];
          };
        };
        luks = {
          size = "100%";
          content = {
            type = "luks";
            name = "cryptroot";
            settings = {
              allowDiscards = true;
              # The volume key, measured in PCR 15 once open, keeps the TPM, bound to an empty PCR 15,
              # from giving the key to a system booted from another volume put in place of this one.
              crypttabExtraOpts = [
                "tpm2-device=auto"
                "tpm2-measure-pcr=yes"
              ];
            };
            content = {
              type = "btrfs";
              extraArgs = [ "-f" ];
              # The large states get their own subvolume rather than a bind mount from /persist, so
              # that a snapshot of one leaves the others out.
              subvolumes = {
                "@root" = subvolume "/";
                "@nix" = subvolume "/nix";
                "@home" = subvolume "/home";
                "@persist" = subvolume "/persist";
                "@log" = subvolume "/var/log";
                "@rancher" = subvolume "/var/lib/rancher";
                "@longhorn" = subvolume "/var/lib/longhorn";
                "@docker" = subvolume "/var/lib/docker";
                "@pelican" = subvolume "/var/lib/pelican";
              };
              postCreateHook = ''
                MNTPOINT=$(mktemp -d)
                mount /dev/mapper/cryptroot "$MNTPOINT" -o subvolid=5
                trap 'umount "$MNTPOINT"; rm -rf "$MNTPOINT"' EXIT
                # Before the install writes in @root.
                if ! btrfs subvolume show "$MNTPOINT/@root-blank" > /dev/null 2>&1; then
                  btrfs subvolume snapshot -r "$MNTPOINT/@root" "$MNTPOINT/@root-blank"
                fi
                # The replicas are disk images rewritten in place: copy-on-write would fragment
                # them. Only files created afterwards inherit it, hence while still empty.
                chattr +C "$MNTPOINT/@longhorn"
              '';
            };
          };
        };
      };
    };
  };
}
