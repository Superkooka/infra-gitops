# / in memory: the same reset as og-server, without the writes of a snapshot on the card.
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
      # Fewer writes on the card.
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
    # The builds, on /nix by default, so on the card: the card writes only what lands in the store.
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
    populateRootCommands = ''
      mkdir -p ./files/boot ./files/persist ./files/log
      ${config.boot.loader.generic-extlinux-compatible.populateCmd} \
        -c ${config.system.build.toplevel} -d ./files/boot
    '';
    nixPathRegistrationFile = "${sd}/nix-path-registration";
    # It looks for the partition mounted on /, a tmpfs here.
    expandOnBoot = false;
  };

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
