# Resets the btrfs subvolume of / at each boot, from a snapshot taken while it was empty: only what
# lives on other subvolumes (/nix, /home, /persist...) survives. The previous roots are kept for a
# while, to recover a file that should have been persisted.
{
  config,
  lib,
  utils,
  ...
}:
let
  cfg = config.rootReset;
  inherit (lib) mkOption types;
in
{
  options.rootReset = {
    enable = lib.mkEnableOption "the reset of / at each boot";

    device = mkOption {
      type = types.str;
      example = "/dev/mapper/cryptroot";
      description = "Block device of the btrfs filesystem that holds the subvolumes.";
    };

    subvolume = mkOption {
      type = types.str;
      default = "@root";
      description = "Subvolume mounted on /, at the top of the filesystem.";
    };

    blankSnapshot = mkOption {
      type = types.str;
      default = "@root-blank";
      description = "Snapshot of the subvolume taken while empty, at the top of the filesystem.";
    };

    keepDays = mkOption {
      type = types.ints.positive;
      default = 30;
      description = "Days during which a previous root is kept, in old_roots at the top of the filesystem.";
    };
  };

  config = lib.mkIf cfg.enable {
    boot.initrd.systemd.services.root-reset =
      let
        deviceUnit = "${utils.escapeSystemdPath cfg.device}.device";
      in
      {
        description = "Reset / to its blank snapshot";
        wantedBy = [ "initrd.target" ];
        requires = [ deviceUnit ];
        after = [ deviceUnit ];
        before = [ "sysroot.mount" ];
        unitConfig.DefaultDependencies = "no";
        serviceConfig.Type = "oneshot";
        script = ''
          top=$(mktemp -d)
          mount -t btrfs -o subvolid=5 ${lib.escapeShellArg cfg.device} "$top"

          if [ -e "$top"/${lib.escapeShellArg cfg.subvolume} ]; then
            mkdir -p "$top/old_roots"
            old="$top/old_roots/$(date +%Y-%m-%d_%H-%M-%S)"
            mv "$top"/${lib.escapeShellArg cfg.subvolume} "$old"
            # Its age counts from now, when it stops being /.
            touch "$old"
          fi

          now=$(date +%s)
          for old in "$top"/old_roots/*; do
            [ -d "$old" ] || continue
            if [ $(( now - $(stat -c %Y "$old") )) -gt $(( ${toString cfg.keepDays} * 86400 )) ]; then
              btrfs subvolume delete --recursive "$old"
            fi
          done

          btrfs subvolume snapshot "$top"/${lib.escapeShellArg cfg.blankSnapshot} "$top"/${lib.escapeShellArg cfg.subvolume}
          umount "$top"
        '';
      };
  };
}
