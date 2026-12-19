# Partitions of the system disk, formatted by disko at install and mounted from here. The RAID of
# the two 20 TB disks stays out of it, in storage.nix, so that no install can format it.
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
        # Unencrypted: firmware reads it. Holds the signed images of each generation.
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
            # The passphrase is asked during the format.
            settings = {
              allowDiscards = true;
              # Unlocks with the TPM once enrolled by systemd-cryptenroll, else asks the recovery
              # key, at the console or through the SSH of the initrd (boot.nix). Once open, the
              # volume key is measured in PCR 15: the TPM, bound to PCR 15 still empty, no longer
              # gives the key to what boots from the volume, such as a volume put in place of this
              # one.
              crypttabExtraOpts = [
                "tpm2-device=auto"
                "tpm2-measure-pcr=yes"
              ];
            };
            content = {
              type = "btrfs";
              extraArgs = [ "-f" ];
              # One subvolume per state that outlives the reset of /, mounted in place: the large
              # ones are not bind-mounted from /persist, and snapshots of one leave the others out.
              subvolumes = {
                # Reset at each boot from @root-blank (boot.nix).
                "@root" = subvolume "/";
                "@nix" = subvolume "/nix";
                "@home" = subvolume "/home";
                # The small state of the system kept across resets, listed in
                # system/persistence.nix and in the modules of the host.
                "@persist" = subvolume "/persist";
                "@log" = subvolume "/var/log";
                # Datastore, certificates and token of the cluster, images of containerd.
                "@rancher" = subvolume "/var/lib/rancher";
                # Replicas of the Longhorn volumes, made without copy-on-write by the hook below.
                "@longhorn" = subvolume "/var/lib/longhorn";
                # Docker of the game servers of Pelican Wings (pelican.nix).
                "@docker" = subvolume "/var/lib/docker";
                "@pelican" = subvolume "/var/lib/pelican";
              };
              postCreateHook = ''
                MNTPOINT=$(mktemp -d)
                mount /dev/mapper/cryptroot "$MNTPOINT" -o subvolid=5
                trap 'umount "$MNTPOINT"; rm -rf "$MNTPOINT"' EXIT
                # Snapshot of @root while still empty, before the install writes in it.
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
