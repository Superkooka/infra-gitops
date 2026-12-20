# Each module persists what its own service writes, next to it.
{
  fileSystems."/persist".neededForBoot = true;

  environment.persistence."/persist" = {
    hideMounts = true;
    directories = [
      # The uid and gid allocated to users and groups.
      "/var/lib/nixos"
      # Timers, random seed, coredumps.
      "/var/lib/systemd"
    ];
    files = [ "/etc/machine-id" ];
  };

  # /etc/shadow does not survive the reset.
  users.mutableUsers = false;
}
