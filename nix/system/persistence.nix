# The small state of the system kept in /persist, bind-mounted in place: with the subvolumes of
# disko.nix (/nix, /home, /var/log and those of the services), all that survives the reset of /
# (boot.nix). Each module persists what its own service writes, next to it.
{
  fileSystems."/persist".neededForBoot = true;
  fileSystems."/var/log".neededForBoot = true;

  environment.persistence."/persist" = {
    hideMounts = true;
    directories = [
      # uid and gid given to users and groups.
      "/var/lib/nixos"
      # Timers, random seed, coredumps.
      "/var/lib/systemd"
      # Secure Boot keys of lanzaboote.
      "/var/lib/sbctl"
      "/var/lib/fwupd"
    ];
    files = [ "/etc/machine-id" ];
  };

  # /etc/shadow does not survive the reset: the passwords are files of /persist.
  users.mutableUsers = false;
}
