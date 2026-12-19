# The 128 GB SD card, installed from the image of nixpkgs: the partition of the firmware of the
# board (hardware/pi4-hardware.nix), then an ext4 partition that the bootloader reads, holding
# /boot, /nix, /persist and the logs.
#
# / is in memory, empty at each boot: the same reset as og-server, without the writes of a snapshot
# on the card. What survives is /nix, /boot, /var/log, and what is bind-mounted from /persist.
{
  config,
  lib,
  modulesPath,
  pkgs,
  ...
}:
let
  sd = "/sd";
  bind = source: {
    device = "${sd}/${source}";
    fsType = "none";
    options = [ "bind" ];
    neededForBoot = true;
  };
in
{
  # The image of the card; the board adds the partition of its firmware.
  imports = [ (modulesPath + "/installer/sd-card/sd-image.nix") ];

  fileSystems = {
    "/" = lib.mkForce {
      device = "none";
      fsType = "tmpfs";
      options = [
        "defaults"
        "size=512M"
        "mode=755"
      ];
    };
    ${sd} = {
      device = "/dev/disk/by-label/${config.sdImage.rootVolumeLabel}";
      fsType = "ext4";
      # Fewer writes on the card: no access times, the journal of ext4 committed every minute.
      options = [
        "noatime"
        "commit=60"
      ];
      neededForBoot = true;
    };
    "/nix" = bind "nix";
    "/boot" = bind "boot";
    "/persist" = bind "persist";
    "/var/log" = bind "log";
    # The builds of nix-daemon (build-dir, by default on /nix, so on the card) in memory: the card
    # writes only what lands in the store. A tmpfs takes only the memory it holds, of the 8 GB.
    "/nix/var/nix/builds" = {
      device = "none";
      fsType = "tmpfs";
      options = [
        "size=4G"
        "mode=0700"
      ];
    };
  };
  # Fewer writes on the card.
  services.journald.settings.Journal.SyncIntervalSec = "5min";

  sdImage = {
    # Laid out as the mounts above expect: /boot, written by the image, and /persist.
    populateRootCommands = ''
      mkdir -p ./files/boot ./files/persist ./files/log
      ${config.boot.loader.generic-extlinux-compatible.populateCmd} \
        -c ${config.system.build.toplevel} -d ./files/boot
    '';
    nixPathRegistrationFile = "${sd}/nix-path-registration";
    # The expansion of the image looks for the partition mounted on /, a tmpfs here.
    expandOnBoot = false;
  };

  # Grows the partition and its filesystem to the whole card, at the first boot.
  systemd.services.expand-sd-partition = {
    description = "Grow the partition of the SD card to fill it";
    unitConfig = {
      DefaultDependencies = false;
      ConditionPathExists = config.sdImage.nixPathRegistrationFile;
    };
    wantedBy = [ "sysinit.target" ];
    before = [
      "sysinit.target"
      "shutdown.target"
      "register-nix-paths.service"
    ];
    after = [ "local-fs.target" ];
    conflicts = [ "shutdown.target" ];
    restartIfChanged = false;
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    path = with pkgs; [
      util-linux
      parted
      e2fsprogs
    ];
    script = ''
      part=$(findmnt -n -o SOURCE ${sd})
      disk=$(lsblk -npo PKNAME "$part")
      number=$(< "/sys/class/block/''${part##*/}/partition")
      echo ",+," | sfdisk -N"$number" --no-reread "$disk"
      partprobe
      resize2fs "$part"
    '';
  };
}
