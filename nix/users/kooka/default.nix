{
  users.users.kooka = {
    isNormalUser = true;
    # Written at install by mkpasswd, see README.md. Asked by sudo only: SSH takes keys alone.
    # sudo is the only way to root: no docker group, no trusted user of Nix (system/nix.nix).
    hashedPasswordFile = "/persist/passwords/kooka";
    extraGroups = [
      "wheel"
    ];
    openssh.authorizedKeys.keyFiles = [ ./authorized_keys ];
  };

  # No password: nobody logs in as root, sudo from kooka instead.
  users.users.root.hashedPassword = "!";
}
