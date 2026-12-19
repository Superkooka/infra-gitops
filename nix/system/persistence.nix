# The small state of the system kept in /persist, bind-mounted in place: with what the host keeps
# on its disk (/nix and, on og-server, its subvolumes), all that survives the reset of /. Each
# module persists what its own service writes, next to it.
{
  fileSystems."/persist".neededForBoot = true;

  environment.persistence."/persist" = {
    hideMounts = true;
    directories = [
      # uid and gid given to users and groups.
      "/var/lib/nixos"
      # Timers, random seed, coredumps.
      "/var/lib/systemd"
      "/var/lib/fwupd"
    ];
    files = [ "/etc/machine-id" ];
  };

  # /etc/shadow does not survive the reset: the passwords are files of /persist.
  users.mutableUsers = false;
}
