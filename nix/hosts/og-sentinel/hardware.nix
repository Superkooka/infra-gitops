# Raspberry Pi 4 on a 64 GB SD card, installed from the image of nixpkgs: the firmware and U-Boot on
# its first partition, then an ext4 partition that U-Boot reads, holding /boot, /nix, /persist and
# the logs.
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
  imports = [ (modulesPath + "/installer/sd-card/sd-image-aarch64.nix") ];

  nixpkgs.hostPlatform = "aarch64-linux";
  boot.kernelPackages = pkgs.linuxPackages;
  # Only the HDMI console: the serial ports of the image are for other boards.
  boot.kernelParams = lib.mkForce [ "console=tty1" ];
  # Each generation is a kernel and an initrd on the card.
  boot.loader.generic-extlinux-compatible.configurationLimit = 5;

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
  };
  # Fewer writes on the card.
  services.journald.settings.Journal.SyncIntervalSec = "5min";

  sdImage = {
    # Laid out as the mounts above expect: /boot, written by the image, and /persist.
    populateRootCommands = lib.mkForce ''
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
